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
    var isDeblocking = false
    var isDebanding = false
    var isDenoising = false

    var isFiltering: Bool {
        isDeblocking || isDebanding || isDenoising || sharpening > 0
    }

    func filteredSize(source: CGSize) -> CGSize {
        guard isUpscaling, source.width > 0, source.height > 0 else { return source }

        let maximumSize = CGSize(width: 3840, height: 2160)
        let size = PictureGeometry(content: source, container: drawableSize).upscaledSize(for: fit)
        let scale = min(1, maximumSize.width / size.width, maximumSize.height / size.height)
        let isLarger = size.width * scale > source.width && size.height * scale > source.height
        guard isLarger else { return source }

        return CGSize(
            width: (size.width * scale).rounded(),
            height: (size.height * scale).rounded()
        )
    }
}
