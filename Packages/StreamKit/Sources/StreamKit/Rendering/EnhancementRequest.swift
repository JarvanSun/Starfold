//
//  EnhancementRequest.swift
//  StreamKit
//
//  Created by Jiawen Sun on 2026/09/28.
//

import CoreGraphics

struct EnhancementRequest {
    let isUpscaling: Bool
    let sharpening: Float
    let fit: PictureFit
    let isToneMappingHDR: Bool
    let drawableSize: CGSize
    var cleanBlocks = false
    var deband = false
    var temporal = false

    func tvSize(source: CGSize) -> CGSize {
        guard isUpscaling, source.width > 0, source.height > 0 else { return source }
        let size = PictureGeometry(content: source, container: drawableSize).upscaledSize(for: fit)
        let scale = min(1, 3840 / size.width, 2160 / size.height)
        guard size.width * scale > source.width, size.height * scale > source.height else {
            return source
        }
        return CGSize(
            width: (size.width * scale).rounded(),
            height: (size.height * scale).rounded()
        )
    }
}
