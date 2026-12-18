//
//  PictureSettingsSection.swift
//  Starfold
//
//  Created by Jiawen Sun on 2026/11/12.
//

import StarfoldShared
import StreamKit
import SwiftUI

struct PictureSettingsSection: View {
    @Bindable var settingsViewModel: SettingsViewModel

    var body: some View {
        Section {
            Toggle("settings.tvClean", isOn: $settingsViewModel.tvClean)
            Toggle("settings.tvDeband", isOn: $settingsViewModel.tvDeband)
            Toggle("settings.tvTemporal", isOn: $settingsViewModel.tvTemporal)
            Toggle("settings.tvDetail", isOn: $settingsViewModel.tvDetail)
            Toggle("settings.tvScale", isOn: $settingsViewModel.tvScale)
        } header: {
            Text("settings.tvMetal")
        } footer: {
            if StreamRenderer.supportsTVMetalFX {
                Text("settings.tvFX.help")
            } else {
                Text("settings.tvMetal.help")
            }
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
