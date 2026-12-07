import SwiftUI
import UIKit

/// Preserves UIKit's interactive edge-swipe pop gesture even when a pushed screen
/// hides the navigation bar or uses a custom back button, while forwarding all
/// delegate callbacks to UIKit's own delegate whenever the native bar is visible.
@MainActor
final class InteractivePopCoordinator: NSObject, UIGestureRecognizerDelegate {
    private weak var navigationController: UINavigationController?
    private weak var originalDelegate: (any UIGestureRecognizerDelegate)?

    func attach(to navigationController: UINavigationController) {
        self.navigationController = navigationController
        guard let recognizer = navigationController.interactivePopGestureRecognizer else { return }
        if isBarOrBackHidden {
            recognizer.isEnabled = true
            if recognizer.delegate !== self {
                originalDelegate = recognizer.delegate
                recognizer.delegate = self
            }
        } else if recognizer.delegate === self, let originalDelegate {
            recognizer.delegate = originalDelegate
        }
    }

    private var isBarOrBackHidden: Bool {
        guard let nav = navigationController else { return false }
        return nav.isNavigationBarHidden || (nav.topViewController?.navigationItem.hidesBackButton ?? false)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let nav = navigationController else { return false }
        guard nav.viewControllers.count > 1, nav.transitionCoordinator == nil else { return false }
        if isBarOrBackHidden {
            return true
        }
        return originalDelegate?.gestureRecognizerShouldBegin?(gestureRecognizer) ?? true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if !isBarOrBackHidden,
           let allowed = originalDelegate?.gestureRecognizer?(gestureRecognizer, shouldReceive: touch) {
            return allowed
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if !isBarOrBackHidden,
           let allowed = originalDelegate?.gestureRecognizer?(gestureRecognizer, shouldRecognizeSimultaneouslyWith: otherGestureRecognizer) {
            return allowed
        }
        return false
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if !isBarOrBackHidden,
           let required = originalDelegate?.gestureRecognizer?(gestureRecognizer, shouldRequireFailureOf: otherGestureRecognizer) {
            return required
        }
        return false
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if !isBarOrBackHidden,
           let required = originalDelegate?.gestureRecognizer?(gestureRecognizer, shouldBeRequiredToFailBy: otherGestureRecognizer) {
            return required
        }
        return isBarOrBackHidden && otherGestureRecognizer is UIPanGestureRecognizer
    }
}

/// Lightweight UIView probe that locates the enclosing `UINavigationController`
/// via the responder chain without injecting any child `UIViewController` into
/// SwiftUI's `NavigationStack` hierarchy.
private struct InteractivePopBridge: UIViewRepresentable {
    func makeCoordinator() -> InteractivePopCoordinator { InteractivePopCoordinator() }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onAttach = { [weak coordinator = context.coordinator] navigationController in
            coordinator?.attach(to: navigationController)
        }
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        if let nav = uiView.enclosingNavigationController {
            context.coordinator.attach(to: nav)
        }
    }

    final class ProbeView: UIView {
        var onAttach: ((UINavigationController) -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isHidden = true
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let nav = enclosingNavigationController {
                onAttach?(nav)
            }
        }

        var enclosingNavigationController: UINavigationController? {
            var responder: UIResponder? = next
            while let current = responder {
                if let nav = current as? UINavigationController {
                    return nav
                }
                if let vc = current as? UIViewController, let nav = vc.navigationController {
                    return nav
                }
                responder = current.next
            }
            return nil
        }
    }
}

extension View {
    /// Ensures native interactive edge-swipe pop stays active for pushed destinations
    /// in this `NavigationStack`, even when a destination hides the navigation bar.
    func nativeInteractivePop() -> some View {
        background(InteractivePopBridge().frame(width: 0, height: 0).accessibilityHidden(true))
    }
}
