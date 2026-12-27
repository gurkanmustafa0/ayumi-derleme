import SwiftUI
import UIKit





@MainActor
struct MainPageSwipeCapture: UIViewRepresentable {
    let enabled: Bool
    let onSwipe: (Int) -> Void

    func makeUIView(context: Context) -> MainPageSwipeHost {
        let view = MainPageSwipeHost()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.backgroundColor = .clear
        let coordinator = context.coordinator
        coordinator.host = view
        coordinator.enabled = enabled
        coordinator.onSwipe = onSwipe
        view.windowChanged = { [weak coordinator] window in
            coordinator?.install(in: window)
        }
        return view
    }

    func updateUIView(_ uiView: MainPageSwipeHost, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSwipe = onSwipe
        coordinator.enabled = enabled
        coordinator.install(in: uiView.window)
    }

    static func dismantleUIView(_ uiView: MainPageSwipeHost, coordinator: Coordinator) {
        uiView.windowChanged = nil
        coordinator.install(in: nil)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var host: MainPageSwipeHost?
        private weak var mountedWindow: UIWindow?
        private var startPoint: CGPoint?
        var onSwipe: ((Int) -> Void)?
        var enabled = false {
            didSet { if oldValue != enabled { pan.isEnabled = enabled; startPoint = nil } }
        }

        private lazy var pan: UIPanGestureRecognizer = {
            let gesture = UIPanGestureRecognizer(target: self, action: #selector(received(_:)))
            gesture.delegate = self
            gesture.maximumNumberOfTouches = 1
            gesture.cancelsTouchesInView = false
            gesture.delaysTouchesBegan = false
            gesture.delaysTouchesEnded = false
            return gesture
        }()

        func install(in window: UIWindow?) {
            guard mountedWindow !== window else { return }
            mountedWindow?.removeGestureRecognizer(pan)
            mountedWindow = window
            startPoint = nil
            if let window {
                pan.isEnabled = enabled
                window.addGestureRecognizer(pan)
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            startPoint = nil
            guard enabled, !UIAccessibility.isVoiceOverRunning,
                  let host, let window = mountedWindow, host.window === window,
                  let touched = touch.view, touched.window === window,
                  let frame = Self.visibleFrame(of: host, in: window) else { return false }
            let point = touch.location(in: window)


            guard frame.insetBy(dx: 24, dy: 0).contains(point),
                  !Self.hasProtectedContent(from: touched),
                  !Self.hasEditingInput(window),
                  !Self.hasPresentedController(window.rootViewController),
                  !Self.hasMarker(at: point, in: window, window: window)
            else { return false }
            startPoint = point
            return true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard enabled, startPoint != nil, let window = mountedWindow else { return false }
            let velocity = pan.velocity(in: window)

            return Self.isHorizontal(velocity, ratio: 1.75)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {


            Self.isVerticalScrollPan(otherGestureRecognizer)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer) -> Bool {



            !Self.isVerticalScrollPan(otherGestureRecognizer)
        }

        @objc private func received(_ gesture: UIPanGestureRecognizer) {
            guard gesture.state == .ended || gesture.state == .cancelled || gesture.state == .failed
            else { return }
            defer { startPoint = nil }
            guard gesture.state == .ended, enabled, startPoint != nil,
                  let window = mountedWindow, host?.window === window,
                  !Self.hasPresentedController(window.rootViewController),
                  !Self.hasEditingInput(window) else { return }
            let movement = gesture.translation(in: window)
            guard abs(movement.x) >= 70, Self.isHorizontal(movement, ratio: 1.5) else { return }
            onSwipe?(movement.x < 0 ? 1 : -1)
        }

        private static func isHorizontal(_ point: CGPoint, ratio: CGFloat) -> Bool {
            point.x.isFinite && point.y.isFinite && abs(point.x) > 0 &&
                abs(point.x) > abs(point.y) * ratio
        }

        private static func isHorizontalScroll(_ scroll: UIScrollView) -> Bool {
            let width = scroll.contentSize.width + scroll.adjustedContentInset.left + scroll.adjustedContentInset.right
            return scroll.alwaysBounceHorizontal || width > scroll.bounds.width + 1
        }

        private static func isVerticalScrollPan(_ other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView, other === scroll.panGestureRecognizer else { return false }
            return !isHorizontalScroll(scroll)
        }



        private static func hasProtectedContent(from view: UIView) -> Bool {
            var current: UIView? = view
            while let candidate = current {
                if candidate is UIControl || candidate is UITextInput ||
                    candidate is UINavigationBar || candidate is UITabBar ||
                    candidate.accessibilityTraits.contains(.adjustable) { return true }
                if let scroll = candidate as? UIScrollView, isHorizontalScroll(scroll) { return true }
                current = candidate.superview
            }
            var responder: UIResponder? = view
            while let candidate = responder {
                if let navigation = candidate as? UINavigationController,
                   navigation.viewControllers.count > 1 { return true }
                if let controller = candidate as? UIViewController {
                    if controller.presentingViewController != nil { return true }
                    if let navigation = controller.navigationController,
                       navigation.viewControllers.count > 1 { return true }
                }
                responder = candidate.next
            }
            return false
        }

        private static func hasEditingInput(_ view: UIView) -> Bool {
            if view.isFirstResponder && view is UITextInput { return true }
            return view.subviews.contains { hasEditingInput($0) }
        }

        private static func hasPresentedController(_ root: UIViewController?) -> Bool {
            guard let root else { return false }
            if root.presentedViewController != nil { return true }
            return root.children.contains { hasPresentedController($0) }
        }



        private static func visibleFrame(of view: UIView, in window: UIWindow) -> CGRect? {
            guard view.window === window else { return nil }
            var frame = view.convert(view.bounds, to: window)
            var current: UIView? = view
            while let candidate = current {
                guard !candidate.isHidden, candidate.alpha > 0.01 else { return nil }
                if candidate.clipsToBounds {
                    frame = frame.intersection(candidate.convert(candidate.bounds, to: window))
                }
                current = candidate.superview
            }
            frame = frame.intersection(window.bounds)
            return frame.isEmpty || frame.isNull ? nil : frame
        }

        private static func hasMarker(at point: CGPoint, in view: UIView, window: UIWindow) -> Bool {
            guard !view.isHidden, view.alpha > 0.01 else { return false }
            if view is MainPageSwipeExclusionView,
               visibleFrame(of: view, in: window)?.contains(point) == true { return true }
            return view.subviews.contains { hasMarker(at: point, in: $0, window: window) }
        }
    }
}

@MainActor
final class MainPageSwipeHost: UIView {
    var windowChanged: ((UIWindow?) -> Void)?
    override func didMoveToWindow() {
        super.didMoveToWindow()
        windowChanged?(window)
    }
}



@MainActor
private final class MainPageSwipeExclusionView: UIView {}

@MainActor
struct MainPageSwipeExclusion: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = MainPageSwipeExclusionView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

extension View {
    @MainActor
    func mainPageSwipeExcluded() -> some View {
        background(MainPageSwipeExclusion().accessibilityHidden(true))
    }
}
