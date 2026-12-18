//
//  QualitySettingsSection.swift
//  Starfold
//
//  Created by Jiawen Sun on 2026/11/12.
//

import StarfoldShared
import StreamKit
import SwiftUI

struct QualitySettingsSection: View {
    @Bindable var settingsViewModel: SettingsViewModel

    var body: some View {
        Section {
            ChoiceLink(
                "settings.quality.console.title",
                selection: $settingsViewModel.consoleQuality,
                choices: settingsViewModel.qualityChoices
            ) { Text($0.consoleTitle) }

            ChoiceLink(
                "settings.quality.cloud.title",
                selection: $settingsViewModel.cloudQuality,
                choices: settingsViewModel.qualityChoices
            ) { Text($0.cloudTitle) }

            ChoiceLink(
                "settings.quality.bitrate.title",
                selection: $settingsViewModel.maxBitrateMbps,
                choices: settingsViewModel.bitrateChoices
            ) { Text(settingsViewModel.title(ofBitrate: $0)) }
        } header: {
            Text("settings.quality.header")
        } footer: {
            Text("settings.quality.footer")
        }

        Section {
            ChoiceLink(
                "settings.consoleIdleKeepAlive.title",
                selection: $settingsViewModel.consoleIdleKeepAlive,
                choices: ConsoleIdleKeepAlive.allCases
            ) { option in
                if option == .system {
                    Text("settings.consoleIdleKeepAlive.system")
                } else {
                    Text("settings.consoleIdleKeepAlive.minutes \(option.rawValue)")
                }
            }
        } footer: {
            Text("settings.consoleIdleKeepAlive.footer")
        }
    }
}

#if DEBUG
#Preview {
    Form {
        QualitySettingsSection(settingsViewModel: PreviewObjectPool.settingsViewModel)
    }
}
#endif
