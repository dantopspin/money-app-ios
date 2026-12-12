import SwiftUI
import UIKit

/// UIKit owns auth lifecycle transitions. SwiftUI only supplies the inactive
/// privacy fallback and a post-layout root-frame acknowledgement.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func sceneWillResignActive(_ scene: UIScene) {
        if let windowScene = scene as? UIWindowScene {
            LockLifecycle.shared.cover(windowScene)
        }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        LockLifecycle.shared.activate()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        // Cover the switcher snapshot even when the user has no lock configured.
        if let windowScene = scene as? UIWindowScene {
            LockLifecycle.shared.cover(windowScene, backgrounding: true)
        }
        LockLifecycle.shared.background()
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let item = connectionOptions.shortcutItem { perform(item) }
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(perform(shortcutItem))
    }

    @discardableResult
    private func perform(_ item: UIApplicationShortcutItem) -> Bool {
        guard !MoneyStore.shared.isWriteBlocked,
              let action = QuickAction(rawValue: item.type) else { return false }
        AppRouter.shared.perform(action)
        return true
    }
}

/// A cover never leaves merely because UIKit became active. A root marker must
/// be attached, laid out and survive two display refreshes in the active scene.
@MainActor
final class LockLifecycle {
    static let shared = LockLifecycle()
    private var covers: [UIView] = []
    private var epoch = 0
    private var displayLink: CADisplayLink?
    private weak var marker: LockRootFrameProbe.Marker?
    private var markerLocked = false
    private var markerEpoch = 0
    private var layoutEpoch: Int?
    private var frames = 0

    func coverInactiveScenes() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes
            where scene.activationState != .foregroundActive {
            cover(scene)
        }
    }

    func cover(_ scene: UIWindowScene, backgrounding: Bool = false) {
        let shouldCover = AppLock.shared.isEnabled
            || AppLock.shared.isBusy
            || UserDefaults.standard.bool(forKey: "today.maskBalances")
        guard backgrounding || shouldCover else { return }
        epoch &+= 1
        layoutEpoch = nil
        stopWaiting()
        for window in scene.windows where !window.isHidden {
            if let existing = covers.first(where: { $0.superview === window }) {
                window.bringSubviewToFront(existing)
                continue
            }
            let cover = UIView(frame: window.bounds)
            cover.backgroundColor = UIColor(Palette.ground) // design-lint: ignore (bridge existing Palette token to UIKit)
            cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            cover.accessibilityViewIsModal = true
            window.addSubview(cover)
            covers.append(cover)
        }
    }

    func activate() {
        AppLock.shared.foreground()
        // A full-screen presentation may have detached the root probe. A plain
        // switcher cover can leave on activation. Authentication still waits for layout.
        if !AppLock.shared.isEnabled, !AppLock.shared.isBusy,
           !UserDefaults.standard.bool(forKey: "today.maskBalances") {
            covers.forEach { $0.removeFromSuperview() }
            covers.removeAll()
        }
        // Require a fresh layout after activation, never reuse a previous frame.
        marker?.setNeedsLayout()
    }

    func background() {
        guard AppLock.shared.isForeground else { return }
        epoch &+= 1
        layoutEpoch = nil
        stopWaiting()
        AppLock.shared.background()
        if AppLock.shared.isLocked { AppRouter.shared.clearForLock() }
    }

    func acknowledge(_ view: LockRootFrameProbe.Marker, locked: Bool) {
        marker = view
        markerLocked = locked
        layoutEpoch = epoch
        guard view.window?.windowScene?.activationState == .foregroundActive,
              locked == AppLock.shared.isLocked else { return }
        stopWaiting()
        markerEpoch = epoch
        frames = 0
        let link = CADisplayLink(target: self, selector: #selector(frameTick))
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    @objc private func frameTick() {
        guard markerEpoch == epoch, layoutEpoch == epoch, let marker,
              marker.window?.windowScene?.activationState == .foregroundActive,
              !marker.bounds.isEmpty, markerLocked == AppLock.shared.isLocked else {
            stopWaiting()
            return
        }
        frames += 1
        guard frames >= 2 else { return }
        stopWaiting()
        covers.forEach { $0.removeFromSuperview() }
        covers.removeAll()
        if !markerLocked {
            AppRouter.shared.replayDeferred(
                isReady: UserDefaults.standard.bool(forKey: "hasFinishedOnboarding") && !MoneyStore.shared.isWriteBlocked,
                locked: AppLock.shared.isLocked)
        }
    }

    private func stopWaiting() {
        displayLink?.invalidate()
        displayLink = nil
    }
}

struct LockRootFrameProbe: UIViewRepresentable {
    let locked: Bool

    final class Marker: UIView {
        var locked = false
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { setNeedsLayout() }
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            LockLifecycle.shared.acknowledge(self, locked: locked)
        }
    }

    func makeUIView(context: Context) -> Marker {
        let marker = Marker()
        marker.isUserInteractionEnabled = false
        marker.accessibilityElementsHidden = true
        return marker
    }

    func updateUIView(_ uiView: Marker, context: Context) {
        uiView.locked = locked
        uiView.setNeedsLayout()
    }
}
