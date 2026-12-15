import UIKit

@MainActor
struct SidebarPresentationMotion {
    static let animationDuration: TimeInterval = 0.3
    static let animationCurve: UIView.AnimationCurve = .easeOut
    static let completionThreshold: CGFloat = 0.5
    static let maxPresentationOverdrag: CGFloat = 20

    static let springMass: CGFloat = 1
    static let springStiffness: CGFloat = 320
    static let springDamping: CGFloat = 26

    static var criticalSpringDamping: CGFloat {
        2 * sqrt(springStiffness * springMass)
    }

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

    static func slideSpringTimingParameters(
        remainingDistance: CGFloat,
        velocity: CGFloat
    ) -> UISpringTimingParameters? {
        guard remainingDistance >= 1, velocity.isFinite else { return nil }

        let naturalFrequency = sqrt(springStiffness / springMass)
        let maxNonOvershootingVelocity = naturalFrequency * remainingDistance
        let clampedVelocity = min(max(velocity, 0), maxNonOvershootingVelocity)
        let relativeVelocity = clampedVelocity / remainingDistance
        return UISpringTimingParameters(
            mass: springMass,
            stiffness: springStiffness,
            damping: criticalSpringDamping,
            initialVelocity: CGVector(dx: relativeVelocity, dy: 0)
        )
    }

    static func overdragSettleSpringTimingParameters(
        overdrag: CGFloat
    ) -> UISpringTimingParameters? {
        guard overdrag >= 1, overdrag.isFinite else { return nil }

        return UISpringTimingParameters(
            mass: springMass,
            stiffness: springStiffness,
            damping: springDamping,
            initialVelocity: .zero
        )
    }

    func makeSlideSettleAnimator(
        remainingDistance: CGFloat,
        velocity: CGFloat,
        fallbackDuration: TimeInterval
    ) -> UIViewPropertyAnimator {
        if let springTiming = SidebarPresentationMotion.slideSpringTimingParameters(
            remainingDistance: remainingDistance,
            velocity: velocity
        ) {
            return UIViewPropertyAnimator(duration: 0, timingParameters: springTiming)
        }
        return UIViewPropertyAnimator(
            duration: fallbackDuration,
            curve: SidebarPresentationMotion.animationCurve
        )
    }

    func makeOverdragSettleAnimator(
        overdrag: CGFloat,
        fallbackDuration: TimeInterval
    ) -> UIViewPropertyAnimator {
        if let springTiming = SidebarPresentationMotion.overdragSettleSpringTimingParameters(
            overdrag: overdrag
        ) {
            return UIViewPropertyAnimator(duration: 0, timingParameters: springTiming)
        }
        return UIViewPropertyAnimator(
            duration: fallbackDuration,
            curve: SidebarPresentationMotion.animationCurve
        )
    }

    func sidebarWidth(
        in bounds: CGRect,
        leadingSafeAreaInset: CGFloat = 0
    ) -> CGFloat {
        let adjustedWidth = max(sidebarWidth, 0) + max(leadingSafeAreaInset, 0)
        return max(min(adjustedWidth, bounds.width), 0)
    }

    func sidebarFrame(
        progress: CGFloat,
        in bounds: CGRect,
        leadingSafeAreaInset: CGFloat = 0
    ) -> CGRect {
        let progress = min(max(progress, 0), 1)
        let width = sidebarWidth(in: bounds, leadingSafeAreaInset: leadingSafeAreaInset)
        return CGRect(
            x: bounds.minX - width + width * progress,
            y: bounds.minY,
            width: width,
            height: bounds.height
        )
    }

    func overdragTransform(
        overdrag: CGFloat,
        width: CGFloat
    ) -> CGAffineTransform {
        let clampedOverdrag = min(max(overdrag, 0), presentationOverdrag)
        guard clampedOverdrag > 0, width > 0 else { return .identity }

        let scaleX = (width + clampedOverdrag) / width
        return CGAffineTransform(translationX: clampedOverdrag * 0.5, y: 0)
            .scaledBy(x: scaleX, y: 1)
    }

    func overdrag(
        for transform: CGAffineTransform,
        width: CGFloat
    ) -> CGFloat {
        guard width > 0, transform.a > 1 else { return 0 }
        return min(max((transform.a - 1) * width, 0), presentationOverdrag)
    }

    func progressAndOverdrag(
        for sidebarFrame: CGRect,
        in bounds: CGRect,
        leadingSafeAreaInset: CGFloat = 0
    ) -> (progress: CGFloat, overdrag: CGFloat) {
        let width = sidebarWidth(in: bounds, leadingSafeAreaInset: leadingSafeAreaInset)
        let visibleTrailing = sidebarFrame.maxX - bounds.minX
        if visibleTrailing <= width {
            return (
                progress: min(max(visibleTrailing / max(width, 1), 0), 1),
                overdrag: 0
            )
        }
        return (
            progress: 1,
            overdrag: min(max(visibleTrailing - width, 0), presentationOverdrag)
        )
    }

    func apply(
        progress: CGFloat,
        overdrag: CGFloat = 0,
        sidebarView: UIView,
        dimmingView: UIView,
        in bounds: CGRect,
        leadingSafeAreaInset: CGFloat = 0
    ) {
        let frame = sidebarFrame(
            progress: progress,
            in: bounds,
            leadingSafeAreaInset: leadingSafeAreaInset
        )
        let targetBounds = CGRect(origin: sidebarView.bounds.origin, size: frame.size)
        if sidebarView.bounds != targetBounds {
            sidebarView.bounds = targetBounds
        }
        sidebarView.center = CGPoint(x: frame.midX, y: frame.midY)
        sidebarView.transform = overdragTransform(overdrag: overdrag, width: frame.width)
        dimmingView.frame = bounds
        dimmingView.alpha = min(max(progress, 0), 1)
    }
}

@MainActor
enum SidebarGestureMetrics {
    static let flickVelocityThreshold: CGFloat = 100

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

    static func presentationExcess(
        forOverdrag overdrag: CGFloat,
        maxOverdrag: CGFloat = SidebarPresentationMotion.maxPresentationOverdrag
    ) -> CGFloat {
        let clampedMaxOverdrag = max(maxOverdrag, 0)
        let clampedOverdrag = max(overdrag, 0)
        guard clampedMaxOverdrag > 0, clampedOverdrag > 0 else { return 0 }

        let maxExcess = clampedMaxOverdrag * 10
        guard clampedOverdrag < clampedMaxOverdrag else { return maxExcess }

        let excess = clampedOverdrag * clampedMaxOverdrag / (clampedMaxOverdrag - clampedOverdrag)
        return min(excess, maxExcess)
    }

    static func dismissalProgress(translation: CGFloat, width: CGFloat) -> CGFloat {
        min(max(-translation / max(width, 1), 0), 1)
    }

    static func shouldPresent(velocity: CGFloat, progress: CGFloat) -> Bool {
        if velocity > flickVelocityThreshold {
            return true
        }
        if velocity < -flickVelocityThreshold {
            return false
        }
        return progress >= SidebarPresentationMotion.completionThreshold
    }

    static func shouldFinishPresentation(velocity: CGFloat, progress: CGFloat) -> Bool {
        shouldPresent(velocity: velocity, progress: progress)
    }

    static func shouldFinishDismissal(velocity: CGFloat, progress: CGFloat) -> Bool {
        !shouldPresent(velocity: velocity, progress: 1 - progress)
    }

    static func shouldBeginDismissPan(velocity: CGPoint) -> Bool {
        abs(velocity.x) > abs(velocity.y)
    }

    static func isActiveNavigationPopGesture(
        _ gestureRecognizer: UIGestureRecognizer,
        within containerView: UIView
    ) -> Bool {
        guard gestureRecognizer.isEnabled,
            let gestureView = gestureRecognizer.view,
            gestureView.isDescendant(of: containerView)
        else {
            return false
        }
        var responder: UIResponder? = gestureView
        while let current = responder {
            if let navigationController = current as? UINavigationController {
                return gestureRecognizer === navigationController.interactivePopGestureRecognizer
                    && navigationController.viewControllers.count > 1
            }
            responder = current.next
        }
        return false
    }
}
