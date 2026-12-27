//
//  ControlsSettings.swift
//  Starfold
//
//  Created by Jiawen Sun on 2026/11/12.
//

import StarfoldShared
import StreamKit
import SwiftUI

struct ControlsSettings: View {
    @Environment(\.dimensions) private var dimensions

    @Bindable var settingsViewModel: SettingsViewModel

    var body: some View {
        Form {
            Section("Remote Play") {
                Picker("Controller mode", selection: $settingsViewModel.remoteControllerMode) {
                    Text("Standard").tag(RemoteControllerMode.standard)
                    Text("Display Only").tag(RemoteControllerMode.displayOnly)
                }
            }

            ControllerSettingsSection(settingsViewModel: settingsViewModel)

            KeyboardSettingsSection(settingsViewModel: settingsViewModel)
        }
        .formStyle(.grouped)
        .frame(minHeight: dimensions.controlsSettingsMinimumHeight)
    }
}

#if DEBUG
#Preview {
    ControlsSettings(settingsViewModel: PreviewObjectPool.settingsViewModel)
}
#endif
