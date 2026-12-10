//
//  StreamVideoHostView.swift
//  Starfold
//
//  Created by Jiawen Sun on 2026/11/12.
//

import AppKit
import StreamKit

final class StreamVideoHostView: NSView {
    private let renderer: StreamRenderer

    private var refreshLink: CADisplayLink?

    init(renderer: StreamRenderer) {
        self.renderer = renderer

        super.init(frame: .zero)

        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor

        layer?.addSublayer(renderer.systemVideoPresenter.layer)

        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()

        refreshLink?.invalidate()
        refreshLink = nil

        let notifications = NotificationCenter.default
        notifications.removeObserver(self, name: NSWindow.didChangeScreenNotification, object: nil)
        notifications.removeObserver(
            self,
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        updateDisplayRefreshRate()

        guard let window else { return }

        notifications.addObserver(
            self,
            selector: #selector(updateDisplayRefreshRate(_:)),
            name: NSWindow.didChangeScreenNotification,
            object: window
        )
        notifications.addObserver(
            self,
            selector: #selector(updateDisplayRefreshRate(_:)),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        holdHighRefreshRate()
    }

    private func holdHighRefreshRate() {
        let link = displayLink(target: self, selector: #selector(compositeFrame(_:)))
        let compositingRates: CAFrameRateRange = .init(minimum: 60, maximum: 120, preferred: 120)

        link.preferredFrameRateRange = compositingRates

        link.add(to: .main, forMode: .common)

        refreshLink = link
    }

    override func layout() {
        super.layout()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        renderer.systemVideoPresenter.layer.frame = bounds
        CATransaction.commit()

        updateDrawableSize()
    }

    private func updateDrawableSize() {
        let fallbackBackingScale: CGFloat = 2
        let scale = window?.backingScaleFactor ?? fallbackBackingScale
        renderer.setDrawableSize(CGSize(width: bounds.width * scale, height: bounds.height * scale))
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()

        updateDrawableSize()
    }

    func reattachVideo() {
        layer?.addSublayer(renderer.systemVideoPresenter.layer)

        updateDisplayRefreshRate()

        needsLayout = true
        layoutSubtreeIfNeeded()

        updateDrawableSize()
    }
}

private extension StreamVideoHostView {
    @objc func updateDisplayRefreshRate(_ notification: Notification? = nil) {
        let refreshRate = window?.screen?.maximumFramesPerSecond ?? 0
        let showsVideo = renderer.systemVideoPresenter.layer.superlayer === layer
        let minimumHighRefreshRate = 119
        renderer.setDisplaySupportsHighRefresh(showsVideo && refreshRate >= minimumHighRefreshRate)
    }

    @objc func compositeFrame(_ link: CADisplayLink) {}
}
