//
//  FrameEnhancerPictureFilters.swift
//  StreamKit
//
//  Created by Jiawen Sun on 2026/12/19.
//

#if os(tvOS)
import CoreGraphics
import CoreVideo
import Metal
import QuartzCore

extension FrameEnhancer {
    private struct FilterPass {
        let frame: CVPixelBuffer
        let luma: MTLTexture
        let chroma: MTLTexture
        let request: EnhancementRequest
        let commands: MTLCommandBuffer
    }

    func filter(_ frame: CVPixelBuffer, request: EnhancementRequest) -> CVPixelBuffer? {
        activeEngine = nil
        let previous = temporalHistory.take()
        guard let planes = makePlaneTextures(from: frame),
            let commands = commandQueue.makeCommandBuffer(),
            let displayPipeline = renderPipelines.filterToDisplay
        else { return nil }

        let sourceSize = CGSize(width: planes.luma.width, height: planes.luma.height)
        let outputSize = request.filteredSize(source: sourceSize)
        let isScaling = Int(outputSize.width) > planes.luma.width
        guard isScaling || request.isFiltering,
            let target = outputPool.target(
                width: Int(outputSize.width),
                height: Int(outputSize.height),
                isHDR: false
            )
        else { return nil }

        target.tagColor(from: frame, isToneMappingHDR: false)

        let now = CACurrentMediaTime()
        let denoised =
            request.isDenoising
            ? denoise(planes.luma, against: previous, at: now, commands: commands) : nil
        let pass = FilterPass(
            frame: frame,
            luma: denoised ?? planes.luma,
            chroma: planes.chroma,
            request: request,
            commands: commands
        )

        let usesMetalFX = isScaling && upscaleWithMetalFX(pass, to: target.texture)
        let isEncoded =
            usesMetalFX
            || encode(pass, to: target.texture, pipeline: displayPipeline, isScaling: isScaling)
        guard isEncoded else { return nil }

        commands.commit()
        commands.waitUntilCompleted()

        withExtendedLifetime((planes, target.metalTexture)) {}

        guard commands.status == .completed else {
            if usesMetalFX { hasMetalFXFailed = true }

            return nil
        }

        if let denoised {
            temporalHistory.record(denoised, at: now)
        }

        activeEngine = usesMetalFX ? .metalFX : .metal

        return target.pixelBuffer
    }

    private func denoise(
        _ luma: MTLTexture,
        against previous: TemporalHistory.Picture?,
        at time: CFTimeInterval,
        commands: MTLCommandBuffer
    ) -> MTLTexture? {
        guard let pipeline = renderPipelines.denoise,
            let destination = intermediateTextures.texture(
                temporalHistory.nextRole,
                width: luma.width,
                height: luma.height,
                format: .r16Float,
                usage: [.renderTarget, .shaderRead]
            )
        else { return nil }

        let history = previous.flatMap { $0.matches(destination, at: time) ? $0.texture : nil }
        let isEncoded = encodeFullScreen(
            commands,
            target: destination,
            pipeline: pipeline,
            viewport: CGRect(x: 0, y: 0, width: luma.width, height: luma.height)
        ) { encoder in
            encoder.setFragmentTexture(luma, index: 0)
            encoder.setFragmentTexture(history ?? luma, index: 1)
        }

        return isEncoded ? destination : nil
    }

    private func upscaleWithMetalFX(_ pass: FilterPass, to target: MTLTexture) -> Bool {
        guard !hasMetalFXFailed, supportsUpscaling,
            let pipeline = renderPipelines.filterToUpscaler
        else { return false }

        let isEncoded = encodeMetalFX(pass, to: target, pipeline: pipeline)
        hasMetalFXFailed = !isEncoded

        return isEncoded
    }

    private func encodeMetalFX(
        _ pass: FilterPass,
        to target: MTLTexture,
        pipeline: MTLRenderPipelineState
    ) -> Bool {
        guard
            let input = intermediateTextures.texture(
                .converted,
                width: pass.luma.width,
                height: pass.luma.height,
                format: .rgba16Float,
                usage: [.renderTarget, .shaderRead]
            ), encode(pass, to: input, pipeline: pipeline, isScaling: false),
            let output = upscale(
                input,
                commands: pass.commands,
                width: target.width,
                height: target.height
            )
        else { return false }

        return encodeFullScreen(
            pass.commands,
            target: target,
            pipeline: renderPipelines.rgb,
            viewport: CGRect(x: 0, y: 0, width: target.width, height: target.height)
        ) { $0.setFragmentTexture(output, index: 0) }
    }

    private func encode(
        _ pass: FilterPass,
        to target: MTLTexture,
        pipeline: MTLRenderPipelineState,
        isScaling: Bool
    ) -> Bool {
        var conversion = VideoColorConversion(pixelBuffer: pass.frame)
        var controls = SIMD4<Float>(
            pass.request.isDeblocking ? 1 : 0,
            pass.request.sharpening,
            isScaling ? 1 : 0,
            pass.request.isDebanding ? 1 : 0
        )

        return encodeFullScreen(
            pass.commands,
            target: target,
            pipeline: pipeline,
            viewport: CGRect(x: 0, y: 0, width: target.width, height: target.height)
        ) { encoder in
            encoder.setFragmentTexture(pass.luma, index: 0)
            encoder.setFragmentTexture(pass.chroma, index: 1)
            encoder.setFragmentBytes(
                &conversion,
                length: MemoryLayout<VideoColorConversion>.stride,
                index: 0
            )
            encoder.setFragmentBytes(
                &controls,
                length: MemoryLayout<SIMD4<Float>>.stride,
                index: 1
            )
        }
    }
}
#endif
