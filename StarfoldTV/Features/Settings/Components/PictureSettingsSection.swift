//
//  PictureSettingsSection.swift
//  Starfold
//
//  Created by Jiawen Sun on 2026/11/12.
//

import StarfoldShared
import SwiftUI

struct PictureSettingsSection: View {
    @Bindable var settingsViewModel: SettingsViewModel

    var body: some View {
        Section {
            Toggle(
                "settings.enhancement.deblocking",
                isOn: $settingsViewModel.isDeblockingEnabled
            )
            Toggle("settings.enhancement.debanding", isOn: $settingsViewModel.isDebandingEnabled)
            Toggle(
                "settings.enhancement.denoising",
                isOn: $settingsViewModel.isTemporalDenoisingEnabled
            )
            Toggle("settings.enhancement.sharpening", isOn: $settingsViewModel.isSharpeningEnabled)
            Toggle("settings.enhancement.upscaling", isOn: $settingsViewModel.isUpscalingEnabled)
        } header: {
            Text("settings.enhancement.header")
        } footer: {
            Text("settings.enhancement.footer")
        }

        Section {
            ChoiceLink(
                "settings.picture.buffer.title",
                selection: $settingsViewModel.pacingMode,
                choices: settingsViewModel.pacingModes
            ) { Text($0.title) }

            Toggle("settings.picture.statistics", isOn: $settingsViewModel.shouldShowStatistics)
        } header: {
            Text("settings.picture.header")
        } footer: {
            Text("settings.picture.footer")
        }
    }
}

#if DEBUG
#Preview {
    Form {
        PictureSettingsSection(settingsViewModel: PreviewObjectPool.settingsViewModel)
    }
}
#endif
