//
//  TemporalHistory.swift
//  StreamKit
//
//  Created by Jiawen Sun on 2026/12/18.
//

import Metal
import QuartzCore

struct TemporalHistory {
    struct Picture {
        let texture: MTLTexture
        let recordedAt: CFTimeInterval

        func matches(_ current: MTLTexture, at time: CFTimeInterval) -> Bool {
            let maximumGap: CFTimeInterval = 0.1
            let isSameSize = texture.width == current.width && texture.height == current.height

            return isSameSize && time - recordedAt < maximumGap
        }
    }

    private var picture: Picture?
    private var isNextSlotFirst = true

    var nextRole: IntermediateTextures.Role {
        isNextSlotFirst ? .historyA : .historyB
    }

    mutating func take() -> Picture? {
        defer { picture = nil }

        return picture
    }

    mutating func record(_ texture: MTLTexture, at time: CFTimeInterval) {
        picture = Picture(texture: texture, recordedAt: time)
        isNextSlotFirst.toggle()
    }
}
