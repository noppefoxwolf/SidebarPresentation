import UIKit

@MainActor
struct SidebarPresentationMotion {
    static let animationDuration: TimeInterval = 0.3
    static let animationCurve: UIView.AnimationCurve = .easeOut
    static let completionThreshold: CGFloat = 0.5
    static let maxPresentationOverdrag: CGFloat = 20

    let sidebarWidth: CGFloat
    let presentationOverdrag: CGFloat

    init(
        sidebarWidth: CGFloat,
        presentationOverdrag: CGFloat = SidebarPresentationMotion.maxPresentationOverdrag
    ) {
        self.sidebarWidth = sidebarWidth
        self.presentationOverdrag = max(presentationOverdrag, 0)
    }

    static func overdragSettleDuration(
        for overdrag: CGFloat,
        maxOverdrag: CGFloat = SidebarPresentationMotion.maxPresentationOverdrag
    ) -> TimeInterval {
        let magnitude = abs(overdrag)
        guard magnitude > 0, maxOverdrag > 0 else { return 0 }

        let ratio = min(magnitude / maxOverdrag, 1)
        return 0.12 + 0.13 * TimeInterval(ratio)
    }

    func sidebarWidth(in bounds: CGRect) -> CGFloat {
        min(max(sidebarWidth, 0), bounds.width)
    }

    func sidebarFrame(
        progress: CGFloat,
        overdrag: CGFloat = 0,
        in bounds: CGRect
    ) -> CGRect {
        let progress = min(max(progress, 0), 1)
        let width = sidebarWidth(in: bounds)
        let leadingBuffer = presentationOverdrag
        let clampedOverdrag = min(max(overdrag, 0), leadingBuffer)
        return CGRect(
            x: bounds.minX - leadingBuffer - width + width * progress + clampedOverdrag,
            y: bounds.minY,
            width: width + leadingBuffer,
            height: bounds.height
        )
    }

    func apply(
        progress: CGFloat,
        overdrag: CGFloat = 0,
        sidebarView: UIView,
        dimmingView: UIView,
        in bounds: CGRect
    ) {
        sidebarView.frame = sidebarFrame(progress: progress, overdrag: overdrag, in: bounds)
        dimmingView.frame = bounds
        dimmingView.alpha = min(max(progress, 0), 1)
    }
}

@MainActor
struct SidebarLeadingSafeAreaAdjustment {
    private(set) var appliedInset: CGFloat = 0

    mutating func apply(_ inset: CGFloat, to viewController: UIViewController) {
        let targetInset = max(inset, 0)
        let delta = targetInset - appliedInset
        guard delta != 0 else { return }

        var insets = viewController.additionalSafeAreaInsets
        insets.left += delta
        viewController.additionalSafeAreaInsets = insets
        appliedInset = targetInset
    }

    mutating func reset(from viewController: UIViewController) {
        apply(0, to: viewController)
    }
}

@MainActor
enum SidebarGestureMetrics {
    static func presentationProgress(translation: CGFloat, width: CGFloat) -> CGFloat {
        min(max(translation / max(width, 1), 0), 1)
    }

    static func presentationOverdrag(
        translation: CGFloat,
        width: CGFloat,
        maxOverdrag: CGFloat = SidebarPresentationMotion.maxPresentationOverdrag
    ) -> CGFloat {
        let clampedMaxOverdrag = max(maxOverdrag, 0)
        guard clampedMaxOverdrag > 0 else { return 0 }

        let excess = translation - max(width, 0)
        guard excess > 0 else { return 0 }

        return clampedMaxOverdrag * excess / (excess + clampedMaxOverdrag)
    }

    static func dismissalProgress(translation: CGFloat, width: CGFloat) -> CGFloat {
        min(max(-translation / max(width, 1), 0), 1)
    }

    static func shouldFinishPresentation(velocity: CGFloat, progress: CGFloat) -> Bool {
        velocity > 0 || progress >= SidebarPresentationMotion.completionThreshold
    }

    static func shouldFinishDismissal(velocity: CGFloat, progress: CGFloat) -> Bool {
        velocity < 0 || progress >= SidebarPresentationMotion.completionThreshold
    }
}
