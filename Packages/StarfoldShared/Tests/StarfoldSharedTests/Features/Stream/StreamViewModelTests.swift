//
//  StreamViewModelTests.swift
//  StarfoldSharedTests
//
//  Created by Jiawen Sun on 2026/11/12.
//

import Foundation
import StreamKit
import Testing
import XboxKit

@testable import StarfoldShared

struct StreamViewModelTests {
    let livingRoom: StreamTarget = .console(id: "X", name: "Living room")
    let dialog = SystemDialogRequest(
        id: "save",
        kind: .message(
            title: "Save?",
            text: "",
            buttons: ["Yes", "No"],
            defaultIndex: 0,
            cancelIndex: 1
        )
    )

    #if os(macOS)
    @Test
    func releaseKeepsStreamOpenAndDisablesGamepadsOnReconnect() async {
        let preferences = Preferences(defaults: .dummyEmpty)
        let service = StreamServiceStub()
        service.updates = [.phase(.streaming)]
        let stream = makeStream(service: service, preferences: preferences)
        stream.start()
        #expect(await Eventually().holds { stream.isStreaming })

        stream.releaseRemoteController()
        stream.releaseRemoteController()

        #expect(await Eventually().holds { service.connection?.releaseCount == 1 })
        #expect(service.connection?.stopReasons.isEmpty == true)
        #expect(stream.isStreaming)
        #expect(!stream.needsRestartForSettings)
        let next = await makeStreamingStream(preferences: preferences)
        #expect(next.startedSettings?.controllerMode == .displayOnly)
    }
    #endif

    @Test
    func startThenShowsThePhasesTheConnectionReports() async {
        // Given
        let service = StreamServiceStub()
        service.updates = [.phase(.connecting), .phase(.streaming)]
        let stream = makeStream(service: service)

        // When
        stream.start()

        // Then
        #expect(await Eventually().holds { stream.isStreaming })
        #expect(service.connectedTargets == [livingRoom])
    }

    @Test
    func startBeforeTheServiceAnswersThenIsProvisioning() {
        // Given
        let stream = makeStream(service: StreamServiceStub())

        // When
        stream.start()

        // Then
        #expect(stream.phase == .provisioning)
    }

    @Test
    func startWhenTheServiceFailsThenEndsWithItsMessage() async {
        // Given
        let service = StreamServiceStub()
        service.failure = URLError(.notConnectedToInternet)
        let stream = makeStream(service: service)

        // When
        stream.start()

        // Then
        #expect(await Eventually().holds { stream.hasEnded })
        #expect(
            stream.phase == .ended(.failed(URLError(.notConnectedToInternet).localizedDescription))
        )
    }

    @Test
    func startWhenSignInIsRequiredThenAsksForIt() async {
        // Given
        let service = StreamServiceStub()
        service.failure = XboxAccountError.signInRequired
        let stream = makeStream(service: service)
        var isSignInRequested = false
        stream.onSignInRequired = { isSignInRequested = true }

        // When
        stream.start()

        // Then
        #expect(await Eventually().holds { isSignInRequested })
        #expect(stream.hasEnded)
    }

    @Test
    func startWhenHostOpensADialogThenListsIt() async {
        // Given
        let service = StreamServiceStub()
        service.updates = [.phase(.streaming), .dialog(dialog)]
        let stream = makeStream(service: service)

        // When
        stream.start()

        // Then
        #expect(
            await Eventually().holds {
                stream.systemDialogsViewModel.dialogQueue.map(\.id) == ["save"]
            }
        )
    }

    @Test
    func startWhenHostDismissesADialogThenRemovesIt() async {
        // Given
        let notice = SystemDialogRequest(
            id: "notice",
            kind: .message(title: "Saved", text: "", buttons: [], defaultIndex: 0, cancelIndex: nil)
        )
        let service = StreamServiceStub()
        service.updates = [
            .phase(.streaming), .dialog(dialog), .dialog(notice), .dialogDismissed(id: "save"),
        ]
        let stream = makeStream(service: service)

        // When
        stream.start()

        // Then
        #expect(
            await Eventually().holds {
                stream.systemDialogsViewModel.dialogQueue.map(\.id) == ["notice"]
            }
        )
    }

    @Test(arguments: [SoundStage.direct, .window])
    func initThenSetsDirectStereoForTheChosenSoundStage(stage: SoundStage) {
        // Given
        let service = StreamServiceStub()
        let preferences = Preferences(defaults: .dummyEmpty)
        preferences.soundStage = stage

        // When
        makeStream(service: service, preferences: preferences)

        // Then
        #expect(service.directStereoChanges == [stage == .direct])
    }

    @Test
    func soundStageChangedDuringTheStreamThenIsApplied() async {
        // Given
        let service = StreamServiceStub()
        let preferences = Preferences(defaults: .dummyEmpty)
        let stream = makeStream(service: service, preferences: preferences)

        // When
        preferences.soundStage = .direct

        // Then
        #expect(await Eventually().holds { service.directStereoChanges == [false, true] })
        #expect(!stream.hasEnded)
    }

    @Test
    func settingChangedTwiceThenEachChangeIsApplied() async {
        // Given
        let service = StreamServiceStub()
        let preferences = Preferences(defaults: .dummyEmpty)
        let stream = makeStream(service: service, preferences: preferences)
        preferences.soundStage = .direct
        await Eventually().holds { service.directStereoChanges.count == 2 }

        // When
        preferences.soundStage = .window

        // Then
        #expect(await Eventually().holds { service.directStereoChanges == [false, true, false] })
        #expect(!stream.hasEnded)
    }

    @Test
    func statusWhileProvisioningThenIsConnecting() {
        #expect(makeStream(service: StreamServiceStub()).status == .connecting)
    }

    @Test
    func statusWhenQueuedBrieflyThenEstimatesAtLeastAMinute() async {
        // Given
        let service = StreamServiceStub()
        service.updates = [.phase(.queued(estimatedWait: .seconds(5)))]
        let stream = makeStream(service: service)
        let oneMinute = Duration.seconds(60).formatted(.units(allowed: [.minutes], width: .wide))

        // When
        stream.start()

        // Then
        #expect(await Eventually().holds { stream.status == .queued(estimatedWait: oneMinute) })
    }

    @Test
    func statusWhenQueuedWithoutEstimateThenHasNoWait() async {
        // Given
        let service = StreamServiceStub()
        service.updates = [.phase(.queued(estimatedWait: nil))]
        let stream = makeStream(service: service)

        // When
        stream.start()

        // Then
        #expect(await Eventually().holds { stream.status == .queued(estimatedWait: nil) })
    }

    @Test
    func statusWhenTheHostFailsThenCarriesItsAdvice() async {
        // Given
        let service = StreamServiceStub()
        service.updates = [.phase(.ended(.failed("WaitingForServerToRegister")))]
        let stream = makeStream(service: service)

        // When
        stream.start()

        // Then
        let failed = StreamStatus.ended(
            .failed("WaitingForServerToRegister"),
            advice: .consoleOffline
        )
        #expect(await Eventually().holds { stream.status == failed })
    }

    @Test
    func statusWhenACloudGameTimesOutThenAdvisesForTheCloud() async {
        // Given
        let service = StreamServiceStub()
        service.updates = [.phase(.ended(.failed("Timed out waiting for state")))]
        let stream = makeCloudStream(service: service)

        // When
        stream.start()

        // Then
        let failed = StreamStatus.ended(
            .failed("Timed out waiting for state"),
            advice: .cloudNotReady
        )
        #expect(await Eventually().holds { stream.status == failed })
    }

    @Test
    func statusAfterThePlayerStopsThenHasNoAdvice() async {
        // Given
        let stream = makeStream(service: StreamServiceStub())

        // When
        await stream.stop(.userStopped)

        // Then
        #expect(stream.status == .ended(.userStopped, advice: nil))
    }

    @Test
    func streamingBeforeTheFirstFrameThenIsStillWaitingForPicture() async {
        // Given
        let stream = await makeStreamingStream()

        // Then
        #expect(stream.isWaitingForPicture)
    }

    @Test
    func streamingThenShowsControlsAndHidesThemAfterTheDelay() async {
        // Given
        let stream = await makeStreamingStream()
        let wereControlsShown = stream.isShowingControls

        // Then
        #expect(wereControlsShown)
        #expect(await Eventually().holds { !stream.isShowingControls })
    }

    @Test
    func revealControlsAfterTheyHidThenShowsThemAgain() async {
        // Given
        let stream = await makeStreamingStream()
        await Eventually().holds { !stream.isShowingControls }

        // When
        stream.revealControls()

        // Then
        #expect(stream.isShowingControls)
    }

    @Test
    func revealControlsBeforeStreamingThenShowsNoControls() {
        // Given
        let stream = makeStream(service: StreamServiceStub())

        // When
        stream.revealControls()

        // Then
        #expect(!stream.isShowingControls)
    }

    @Test(arguments: [true, false])
    func isShowingStatisticsWhileStreamingThenFollowsThePreference(isChosen: Bool) async {
        // Given
        let preferences = Preferences(defaults: .dummyEmpty)
        preferences.shouldShowStatistics = isChosen

        // When
        let stream = await makeStreamingStream(preferences: preferences)

        // Then
        #expect(stream.isShowingStatistics == isChosen)
    }

    @Test(arguments: [(ConsoleIdleKeepAlive.off, false), (.thirtyMinutes, true)])
    func keepsDisplayAwakeWhileStreamingThenFollowsIdleKeepAlive(
        keepAlive: ConsoleIdleKeepAlive,
        isAwake: Bool
    ) async {
        // Given
        let preferences = Preferences(defaults: .dummyEmpty)
        preferences.consoleIdleKeepAlive = keepAlive

        // When
        let stream = await makeStreamingStream(preferences: preferences)

        // Then
        #expect(stream.keepsDisplayAwake == isAwake)
    }

    @Test
    func keepsDisplayAwakeBeforeStreamingThenIsFalse() {
        // Given
        let preferences = Preferences(defaults: .dummyEmpty)
        preferences.consoleIdleKeepAlive = .thirtyMinutes

        // When
        let stream = makeStream(service: StreamServiceStub(), preferences: preferences)

        // Then
        #expect(!stream.keepsDisplayAwake)
    }

    @Test
    func isShowingStatisticsBeforeStreamingThenIsFalse() {
        // Given
        let preferences = Preferences(defaults: .dummyEmpty)
        preferences.shouldShowStatistics = true

        // When
        let stream = makeStream(service: StreamServiceStub(), preferences: preferences)

        // Then
        #expect(!stream.isShowingStatistics)
    }

    @Test
    func statisticsReadoutThenShowsThePlatformsRowsThatHaveValues() async {
        // Given
        var statistics = StreamStatistics()
        statistics.resolution = CGSize(width: 1920, height: 1080)
        statistics.framesPerSecond = 60
        statistics.bitrateMbps = 18
        let service = StreamServiceStub()
        service.updates = [.phase(.streaming), .statistics(statistics)]
        let stream = makeStream(service: service)

        // When
        stream.start()

        // Then
        #expect(
            await Eventually().holds {
                stream.statisticsReadout.rows.map(\.kind) == [.resolution, .frameRate]
            }
        )
    }

    @Test
    func canOpenMenuWhileADialogIsOpenThenIsFalse() async {
        // Given
        let service = StreamServiceStub()
        service.updates = [.phase(.streaming), .dialog(dialog)]
        let stream = makeStream(service: service)
        stream.start()
        await Eventually().holds { stream.systemDialogsViewModel.presentedDialog != nil }

        // Then
        #expect(!stream.canOpenMenu)
    }

    @Test
    func canOpenMenuWhileStreamingThenIsTrue() async {
        // Given
        let stream = await makeStreamingStream()

        // Then
        #expect(stream.canOpenMenu)
    }

    @Test
    func tryAgainTwiceThenAsksForOneRestart() async {
        // Given
        let stream = makeStream(service: StreamServiceStub())
        var restartCount = 0
        stream.onRestart = { restartCount += 1 }

        // When
        stream.tryAgain()
        stream.tryAgain()

        // Then
        #expect(await Eventually().holds { restartCount == 1 })
        try? await Task.sleep(for: .milliseconds(30))
        #expect(restartCount == 1)
    }

    @Test
    func showNextPictureFitThenCyclesThroughEveryFit() {
        // Given
        let preferences = Preferences(defaults: .dummyEmpty)
        let stream = makeStream(service: StreamServiceStub(), preferences: preferences)

        // When
        var shownFits: [PictureFit] = []
        for _ in PictureFit.allCases {
            stream.showNextPictureFit()

            shownFits.append(preferences.pictureFit)
        }

        // Then
        #expect(shownFits == [.fill, .scale, .fit])
    }

    @Test(arguments: [(0.0, SharpeningLevel.off), (0.3, .low), (0.5, .medium), (0.95, .high)])
    func sharpeningLevelThenIsTheLevelNearestTheSavedStrength(
        strength: Double,
        level: SharpeningLevel
    ) {
        // Given
        let preferences = Preferences(defaults: .dummyEmpty)
        preferences.sharpening = strength

        // When
        let stream = makeStream(service: StreamServiceStub(), preferences: preferences)

        // Then
        #expect(stream.sharpeningLevel == level)
    }

    @Test
    func sharpeningLevelWhenChosenThenSavesItsStrength() {
        // Given
        let preferences = Preferences(defaults: .dummyEmpty)
        let stream = makeStream(service: StreamServiceStub(), preferences: preferences)

        // When
        stream.sharpeningLevel = .high

        // Then
        #expect(preferences.sharpening == 1)
    }

    @Test(arguments: [(true, StreamQuality.standard), (false, .high)])
    func startWhenCellularIsKnownThenCapsQualityOnlyOnCellular(
        isOnCellular: Bool,
        expected: StreamQuality
    ) {
        // Given
        let network = NetworkPathStub()
        network.isOnCellular = isOnCellular
        let stream = makeStream(service: StreamServiceStub(), network: network)

        // When
        stream.start()

        // Then
        #expect(stream.quality == expected)
    }

    @Test
    func needsControllerWhenTouchControlsExistThenIsFalse() async {
        // Given / When
        let stream = await makeStreamingStream(touch: .dummy)

        // Then
        #expect(!stream.needsController)
    }

    @Test(
        .disabled(
            if: ControllerAvailability().hasConnectedController,
            "needs no connected controller"
        )
    )
    func needsControllerWhenNoControllerAndNoTouchThenIsTrue() async {
        // Given / When
        let stream = await makeStreamingStream()

        // Then
        #expect(stream.needsController)
    }

    @Test
    func runningTitleWhenTheTouchLayoutsFailedToLoadThenTriesAgain() async throws {
        // Given
        let service = StreamServiceStub()
        let title = RunningTitle(titleID: "1717", isFocused: true)
        service.updates = [.phase(.streaming), .runningTitle(title)]
        service.touchBundleFailures = [URLError(.timedOut)]
        let stream = makeStream(service: service, touch: .dummy)
        stream.start()
        await Eventually().holds { service.touchBundleRequests.count == 1 }

        // When
        try #require(service.connection).send(.runningTitle(title))

        // Then
        #expect(await Eventually().holds { service.touchBundleRequests.count == 2 })
    }

    @Test
    func runningTitleWhenATitleRegainsFocusThenKeepsItsTouchLayout() async throws {
        // Given
        let service = StreamServiceStub()
        service.touchBundle = try .dummy()
        let game = RunningTitle(titleID: "1717", isFocused: true)
        service.updates = [.phase(.streaming), .runningTitle(game)]
        let stream = makeStream(service: service, touch: .dummy)
        stream.start()
        let touch = try #require(stream.touchControlsViewModel)
        await Eventually().holds { service.touchBundleRequests == ["1717"] }
        let connection = try #require(service.connection)
        connection.send(.touchControls(.showLayout(.titleDefault, statePatch: .hidingTheWheel)))
        await Eventually().holds { touch.isShowingTitleLayout }
        connection.send(.runningTitle(RunningTitle(titleID: "750c", isFocused: true)))
        await Eventually().holds { !touch.isShowingTitleLayout }

        // When
        connection.send(.runningTitle(game))

        // Then
        #expect(await Eventually().holds { touch.isShowingTitleLayout })
        #expect(service.touchBundleRequests == ["1717", "750c"])
    }

    @Test
    func runningTitleWhenTheTouchLayoutsKeepFailingThenStopsTryingAfterThreeTries() async throws {
        // Given
        let service = StreamServiceStub()
        let title = RunningTitle(titleID: "1717", isFocused: true)
        service.updates = [.phase(.streaming), .runningTitle(title)]
        service.touchBundleFailures = Array(repeating: URLError(.timedOut), count: 5)
        let stream = makeStream(service: service, touch: .dummy)
        stream.start()
        await Eventually().holds { service.connection != nil }
        let connection = try #require(service.connection)

        // When
        for attempt in 1...5 {
            await Eventually().holds { service.touchBundleRequests.count >= min(attempt, 3) }
            connection.send(.runningTitle(title))
        }
        connection.send(.runningTitle(RunningTitle(titleID: "750c", isFocused: true)))

        // Then
        #expect(await Eventually().holds { service.touchBundleRequests.last == "750c" })
        #expect(service.touchBundleRequests.filter { $0 == "1717" }.count == 3)
    }

    @Test
    func handleKeyWhenTheMenuIsOpenThenLeavesTheKeyToTheMenu() async {
        // Given
        let stream = await makeStreamingStream(touch: .dummy)
        stream.openMenu()

        // When
        let isHandled = stream.handleKey(KeyboardKey.a.rawValue, isDown: true)

        // Then
        #expect(!isHandled)
    }

    @Test
    func handleKeyWhenStreamingThenPlaysTheKeyAsAGamepad() async {
        // Given
        let stream = await makeStreamingStream(touch: .dummy)

        // When
        let isHandled = stream.handleKey(KeyboardKey.a.rawValue, isDown: true)

        // Then
        #expect(isHandled)
    }

    @Test
    func openMenuThenOpensItAndStopsRoutingInputToTheGame() async {
        // Given
        let stream = await makeStreamingStream(touch: .dummy)

        // When
        stream.openMenu()

        // Then
        #expect(stream.isMenuOpen)
        #expect(!stream.isRoutingInputToGame)
    }

    @Test
    func closeMenuThenClosesIt() async {
        // Given
        let stream = await makeStreamingStream(touch: .dummy)
        stream.openMenu()

        // When
        stream.closeMenu()

        // Then
        #expect(!stream.isMenuOpen)
    }

    @Test
    func openMenuWhenNotStreamingThenStaysClosed() {
        // Given
        let stream = makeStream(service: StreamServiceStub())

        // When
        stream.openMenu()

        // Then
        #expect(!stream.isMenuOpen)
    }

    @Test(arguments: [StreamEndReason.userStopped, .leftApp])
    func stopThenEndsTheConnectionForTheGivenReason(reason: StreamEndReason) async {
        // Given
        let service = StreamServiceStub()
        service.updates = [.phase(.streaming)]
        let stream = makeStream(service: service)
        stream.start()
        await Eventually().holds { stream.isStreaming }

        // When
        await stream.stop(reason)

        // Then
        #expect(stream.phase == .ended(reason))
        #expect(service.connection?.stopReasons == [reason])
    }

    @Test
    func enterForegroundWhenStreamingThenAsksForAKeyframe() async {
        // Given
        let service = StreamServiceStub()
        service.updates = [.phase(.streaming)]
        let stream = makeStream(service: service)
        stream.start()
        await Eventually().holds { stream.isStreaming }
        stream.enterBackground()

        // When
        stream.enterForeground()

        // Then
        #expect(await Eventually().holds { service.connection?.keyframeRequestCount == 1 })
    }
}

private extension StreamViewModelTests {
    func makeStreamingStream(
        preferences: Preferences = .init(defaults: .dummyEmpty),
        touch: TouchPlatform? = nil
    ) async -> StreamViewModel {
        let service = StreamServiceStub()
        service.updates = [.phase(.streaming)]
        let stream = makeStream(service: service, preferences: preferences, touch: touch)

        stream.start()
        await Eventually().holds { stream.isStreaming }

        return stream
    }

    @discardableResult
    func makeStream(
        service: StreamServiceStub,
        preferences: Preferences = .init(defaults: .dummyEmpty),
        touch: TouchPlatform? = nil,
        network: NetworkPathStub = .init()
    ) -> StreamViewModel {
        .init(
            target: livingRoom,
            backdrop: .console(type: "XboxSeriesX"),
            qualityOverride: nil,
            streamService: service,
            streamDependencies: .dummy(preferences: preferences, touch: touch, network: network)
        )
    }

    func makeCloudStream(service: StreamServiceStub) -> StreamViewModel {
        .init(
            target: .cloud(titleID: "STARFALL", name: "Starfall"),
            backdrop: .game(heroImage: nil),
            qualityOverride: nil,
            streamService: service,
            streamDependencies: .dummy(preferences: .init(defaults: .dummyEmpty))
        )
    }
}
