//
//  FrameGenerationMenuSection.swift
//  Starfold
//
//  Created on 2026/12/10.
//

import StarfoldShared
import SwiftUI

struct FrameGenerationMenuSection: View {
    @Bindable var settingsViewModel: SettingsViewModel

    var body: some View {
        if settingsViewModel.canGenerateFrames {
            Section("stream.controlBar.picture.frameGeneration.title") {
                Toggle(
                    "stream.controlBar.picture.frameGeneration.thirtyToSixty",
                    isOn: $settingsViewModel.isFrameGenerationEnabled
                )

                Toggle(
                    "stream.controlBar.picture.frameGeneration.sixtyToOneTwenty",
                    isOn: $settingsViewModel.isHighRefreshFrameGenerationEnabled
                )
            }
        }
    }
}

#if DEBUG
#Preview {
    Menu {
        FrameGenerationMenuSection(settingsViewModel: PreviewObjectPool.settingsViewModel)
    } label: {
        Text("stream.controlBar.picture.label")
    }
    .padding()
}
#endif
