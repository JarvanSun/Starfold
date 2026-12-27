//
//  SettingsViewModel.swift
//  StarfoldShared
//
//  Created by Jiawen Sun on 2026/11/12.
//

import Foundation
import Observation
import StreamKit
import XboxKit

@Observable
public final class SettingsViewModel {
    public private(set) var touchLayoutEditorViewModel: TouchLayoutEditorViewModel?

    weak var sessionController: SessionControlling?

    private let preferences: Preferences
    private let controllerHub: ControllerHub
    private let streamPlatform: StreamPlatform
    private let networkPath: NetworkPathReading
    private let automaticBitrate = 0
    private let systemGameLanguage = ""

    public var consoleQuality: QualityChoice {
        get { preferences.consoleQuality }
        set { preferences.consoleQuality = newValue }
    }

    public var cloudQuality: QualityChoice {
        get { preferences.cloudQuality }
        set { preferences.cloudQuality = newValue }
    }

    public var cellularQuality: QualityChoice {
        get { preferences.cellularQuality }
        set { preferences.cellularQuality = newValue }
    }

    public var maxBitrateMbps: Int {
        get { preferences.maxBitrateMbps }
        set { preferences.maxBitrateMbps = newValue }
    }

    public var remoteControllerMode: RemoteControllerMode {
        get { preferences.remoteControllerMode }
        set { preferences.remoteControllerMode = newValue }
    }

    public var consoleIdleKeepAlive: ConsoleIdleKeepAlive {
        get { preferences.consoleIdleKeepAlive }
        set { preferences.consoleIdleKeepAlive = newValue }
    }

    public var gameLanguage: String {
        get { preferences.gameLanguage }
        set { preferences.gameLanguage = newValue }
    }

    public var isUpscalingEnabled: Bool {
        get { preferences.isUpscalingEnabled }
        set { preferences.isUpscalingEnabled = newValue }
    }

    public var canGenerateFrames: Bool {
        streamPlatform.pictureCapabilities.canGenerateFrames
    }

    public var isFrameGenerationEnabled: Bool {
        get { preferences.isFrameGenerationEnabled }
        set { preferences.isFrameGenerationEnabled = newValue }
    }

    public var isHighRefreshFrameGenerationEnabled: Bool {
        get { preferences.isHighRefreshFrameGenerationEnabled }
        set { preferences.isHighRefreshFrameGenerationEnabled = newValue }
    }

    public var isSharpeningEnabled: Bool {
        get { SharpeningLevel(strength: preferences.sharpening) != .off }
        set { preferences.sharpening = (newValue ? SharpeningLevel.low : .off).rawValue }
    }

    public var isDeblockingEnabled: Bool {
        get { preferences.isDeblockingEnabled }
        set { preferences.isDeblockingEnabled = newValue }
    }

    public var isDebandingEnabled: Bool {
        get { preferences.isDebandingEnabled }
        set { preferences.isDebandingEnabled = newValue }
    }

    public var isTemporalDenoisingEnabled: Bool {
        get { preferences.isTemporalDenoisingEnabled }
        set { preferences.isTemporalDenoisingEnabled = newValue }
    }

    public var sharpening: Double {
        get { preferences.sharpening }
        set { preferences.sharpening = newValue }
    }

    public var isHDRToneMappingEnabled: Bool {
        get { preferences.isHDRToneMappingEnabled }
        set { preferences.isHDRToneMappingEnabled = newValue }
    }

    public var pictureFit: PictureFit {
        get { preferences.pictureFit }
        set { preferences.pictureFit = newValue }
    }

    public var pacingMode: PacingMode {
        get { preferences.pacingMode }
        set { preferences.pacingMode = newValue }
    }

    public var shouldShowStatistics: Bool {
        get { preferences.shouldShowStatistics }
        set { preferences.shouldShowStatistics = newValue }
    }

    public var soundStage: SoundStage {
        get { preferences.soundStage }
        set { preferences.soundStage = newValue }
    }

    public var isRumbleEnabled: Bool {
        get { preferences.isRumbleEnabled }
        set { preferences.isRumbleEnabled = newValue }
    }

    public var isTouchHapticsEnabled: Bool {
        get { preferences.isTouchHapticsEnabled }
        set { preferences.isTouchHapticsEnabled = newValue }
    }

    public var isKeyboardControllerEnabled: Bool {
        get { preferences.isKeyboardControllerEnabled }
        set { preferences.isKeyboardControllerEnabled = newValue }
    }

    public var palette: PaletteID {
        get { preferences.palette }
        set { preferences.palette = newValue }
    }

    public var shouldShowInMenuBar: Bool {
        get { preferences.shouldShowInMenuBar }
        set { preferences.shouldShowInMenuBar = newValue }
    }

    public var qualityChoices: [QualityChoice] {
        [.automatic, .fixed(.standard), .fixed(.high), .fixed(.highest)]
    }

    public var cellularQualityChoices: [QualityChoice] {
        [.automatic, .fixed(.standard), .fixed(.high)]
    }

    public var bitrateChoices: [Int] {
        [automaticBitrate, 10, 20, 30, 40, 60, 80]
    }

    public var consoleIdleKeepAliveChoices: [ConsoleIdleKeepAlive] {
        ConsoleIdleKeepAlive.allCases
    }

    public var gameLanguages: [String] {
        [
            systemGameLanguage,
            "en-US",
            "en-GB",
            "zh-CN",
            "zh-TW",
            "ja-JP",
            "ko-KR",
            "de-DE",
            "fr-FR",
            "es-ES",
            "it-IT",
            "pt-BR",
            "ru-RU",
        ]
    }

    public var pictureFits: [PictureFit] {
        PictureFit.allCases
    }

    public var pacingModes: [PacingMode] {
        PacingMode.allCases
    }

    public var palettes: [PaletteID] {
        PaletteID.allCases
    }

    public var soundStages: [SoundStage] {
        SoundStage.allCases
    }

    public var canToneMapHDR: Bool {
        streamPlatform.pictureCapabilities.isHDRDisplayAvailable?() ?? false
    }

    public var connectedControllers: [ConnectedController] {
        controllerHub.connectedControllers
    }

    public var hasTouchControls: Bool {
        streamPlatform.touchPlatform != nil
    }

    public var canPlayTouchHaptics: Bool {
        streamPlatform.touchPlatform?.hasDeviceHaptics ?? false
    }

    public var canUseCellular: Bool {
        networkPath.hasCellular
    }

    public var hasAccounts: Bool {
        !accountChoices.isEmpty
    }

    public var isControllerMissing: Bool {
        controllerHub.connectedControllers.isEmpty
    }

    public var isXboxButtonTakenBySystem: Bool {
        controllerHub.xboxButtonSettings.owner == .system
    }

    public var keyBindings: [KeyBinding] {
        KeyboardGamepad().bindings
    }

    public var needsStreamRestart: Bool {
        sessionController?.needsStreamRestartForSettings ?? false
    }

    public var accountChoices: [AccountChoice] {
        guard let sessionController else { return [] }

        return sessionController.accounts.map {
            .init(
                id: $0.id,
                gamertag: $0.gamertag,
                isActive: $0.id == sessionController.activeAccountID
            )
        }
    }

    public var signOutSubject: String {
        sessionController?.signedInGamertag ?? AppInfo().displayName
    }

    var effectiveGameLanguage: String {
        preferences.effectiveGameLanguage
    }

    var canEnhancePicture: Bool {
        streamPlatform.pictureCapabilities.canEnhance
    }

    var canChoosePictureFit: Bool {
        streamPlatform.pictureCapabilities.canFit
    }

    public init(
        preferences: Preferences,
        controllerHub: ControllerHub,
        streamPlatform: StreamPlatform,
        networkPath: NetworkPathReading
    ) {
        self.preferences = preferences
        self.controllerHub = controllerHub
        self.streamPlatform = streamPlatform
        self.networkPath = networkPath
    }

    public func restartStream() async {
        await sessionController?.restartStream()
    }

    public func testRumble(on controller: ConnectedController) {
        controllerHub.testRumble(slot: controller.slot)
    }

    public func editTouchLayout() {
        touchLayoutEditorViewModel = .init(preferences: preferences)
    }

    public func finishEditingTouchLayout() {
        touchLayoutEditorViewModel = nil
    }

    public func openXboxButtonSettings() {
        controllerHub.xboxButtonSettings.openSettings()
    }

    public func switchAccount(to choice: AccountChoice) async {
        await sessionController?.switchAccount(to: choice.id)
    }

    public func signOut() {
        sessionController?.signOut()
    }

    public func title(ofBitrate bitrate: Int) -> LocalizedStringResource {
        isAutomatic(bitrate: bitrate)
            ? .init("settings.bitrate.automatic", bundle: .module)
            : .init("settings.bitrate.option \(bitrate)", bundle: .module)
    }

    public func name(ofGameLanguage code: String) -> String {
        isSystem(gameLanguage: code)
            ? String(localized: "settings.gameLanguage.system", bundle: .module)
            : Locale.current.localizedString(forIdentifier: code) ?? code
    }

    public func playerNumber(of controller: ConnectedController) -> Int {
        Int(controller.slot) + 1
    }

    public func batteryLevel(of controller: ConnectedController) -> Double? {
        guard let battery = controller.batteryLevel, battery > 0 else { return nil }

        return Double(battery)
    }

    func isAutomatic(bitrate: Int) -> Bool {
        bitrate == automaticBitrate
    }

    func isSystem(gameLanguage code: String) -> Bool {
        code == systemGameLanguage
    }
}
