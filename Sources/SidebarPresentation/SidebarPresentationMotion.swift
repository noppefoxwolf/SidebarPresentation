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
    static let springOvershootSafetyMargin: CGFloat = 0.5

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

    static func springDamping(
        forRemainingDistance remainingDistance: CGFloat,
        maxOvershoot: CGFloat
    ) -> CGFloat {
        let baseDamping = springDamping
        guard remainingDistance > 0, maxOvershoot > 0 else { return baseDamping }

        if springOvershoot(
            damping: baseDamping,
            initialOffset: -remainingDistance,
            velocity: 0
        ) <= maxOvershoot {
            return baseDamping
        }

        let ratio = remainingDistance / maxOvershoot
        guard ratio > 1 else { return baseDamping }

        let logRatio = log(Double(ratio))
        let requiredZeta = logRatio / sqrt(Double.pi * Double.pi + logRatio * logRatio)
        let criticalDamping = 2 * sqrt(Double(springStiffness * springMass))
        return max(baseDamping, CGFloat(requiredZeta * criticalDamping))
    }

    static func springOvershoot(
        damping: CGFloat = springDamping,
        initialOffset: CGFloat,
        velocity: CGFloat
    ) -> CGFloat {
        guard damping > 0, initialOffset.isFinite, velocity.isFinite else {
            return .infinity
        }

        let mass = Double(springMass)
        let stiffness = Double(springStiffness)
        let damping = Double(damping)
        let wn = sqrt(stiffness / mass)
        let zeta = damping / (2 * sqrt(stiffness * mass))
        let a = Double(initialOffset)
        let v = Double(velocity)
        var maxValue = max(0.0, a)

        if abs(zeta - 1) < 1e-6 {
            let denominator = wn * (v + wn * a)
            if denominator != 0 {
                let t = v / denominator
                if t > 0 {
                    let value = exp(-wn * t) * (a + (v + wn * a) * t)
                    maxValue = max(maxValue, value)
                }
            }
            return CGFloat(maxValue)
        }

        if zeta > 1 {
            let s = sqrt(zeta * zeta - 1)
            let r1 = -wn * (zeta - s)
            let r2 = -wn * (zeta + s)
            let c1 = (v - r2 * a) / (r1 - r2)
            let c2 = (r1 * a - v) / (r1 - r2)
            if c1 * r1 != 0 {
                let ratio = -(c2 * r2) / (c1 * r1)
                if ratio > 0 {
                    let t = log(ratio) / (r1 - r2)
                    if t > 0 {
                        let value = c1 * exp(r1 * t) + c2 * exp(r2 * t)
                        maxValue = max(maxValue, value)
                    }
                }
            }
            return CGFloat(maxValue)
        }

        let wd = wn * sqrt(1 - zeta * zeta)
        let b = (v + zeta * wn * a) / wd
        let numerator = wd * b - zeta * wn * a
        let denominator = wd * a + zeta * wn * b
        let theta = atan2(numerator, denominator)

        for k in -1...3 {
            let t = (theta + Double(k) * Double.pi) / wd
            guard t > 0 else { continue }
            let value = exp(-zeta * wn * t) * (a * cos(wd * t) + b * sin(wd * t))
            if value > maxValue {
                maxValue = value
            }
        }
        return CGFloat(maxValue)
    }

    static func clampedSpringVelocity(
        damping: CGFloat,
        initialOffset: CGFloat,
        velocity: CGFloat,
        maxOvershoot: CGFloat
    ) -> CGFloat {
        guard velocity.isFinite, velocity > 0 else { return 0 }
        guard springOvershoot(
            damping: damping,
            initialOffset: initialOffset,
            velocity: velocity
        ) > maxOvershoot else {
            return velocity
        }

        var low: CGFloat = 0
        var high = velocity
        for _ in 0..<20 {
            let mid = (low + high) * 0.5
            if springOvershoot(
                damping: damping,
                initialOffset: initialOffset,
                velocity: mid
            ) <= maxOvershoot {
                low = mid
            } else {
                high = mid
            }
        }
        return low
    }

    static func presentationSpringTimingParameters(
        remainingDistance: CGFloat,
        velocity: CGFloat,
        maxOverdrag: CGFloat = SidebarPresentationMotion.maxPresentationOverdrag
    ) -> UISpringTimingParameters? {
        guard abs(remainingDistance) >= 1, velocity.isFinite, maxOverdrag > 0 else { return nil }

        let maxOvershoot = max(maxOverdrag - springOvershootSafetyMargin, 0)
        guard maxOvershoot > 0 else { return nil }

        let damping = springDamping(
            forRemainingDistance: remainingDistance,
            maxOvershoot: maxOvershoot
        )
        let initialOffset = -remainingDistance
        let clampedVelocity = clampedSpringVelocity(
            damping: damping,
            initialOffset: initialOffset,
            velocity: velocity,
            maxOvershoot: maxOvershoot
        )
        let relativeVelocity = clampedVelocity / remainingDistance
        return UISpringTimingParameters(
            mass: springMass,
            stiffness: springStiffness,
            damping: damping,
            initialVelocity: CGVector(dx: relativeVelocity, dy: 0)
        )
    }

    func makePresentationSettleAnimator(
        remainingDistance: CGFloat,
        velocity: CGFloat,
        fallbackDuration: TimeInterval
    ) -> UIViewPropertyAnimator {
        if let springTiming = SidebarPresentationMotion.presentationSpringTimingParameters(
            remainingDistance: remainingDistance,
            velocity: velocity,
            maxOverdrag: presentationOverdrag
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
        overdrag: CGFloat = 0,
        in bounds: CGRect,
        leadingSafeAreaInset: CGFloat = 0
    ) -> CGRect {
        let progress = min(max(progress, 0), 1)
        let width = sidebarWidth(in: bounds, leadingSafeAreaInset: leadingSafeAreaInset)
        let leadingBuffer = presentationOverdrag
        let clampedOverdrag = min(max(overdrag, 0), leadingBuffer)
        return CGRect(
            x: bounds.minX - leadingBuffer - width + width * progress + clampedOverdrag,
            y: bounds.minY,
            width: width + leadingBuffer,
            height: bounds.height
        )
    }

    func progressAndOverdrag(
        for sidebarFrame: CGRect,
        in bounds: CGRect,
        leadingSafeAreaInset: CGFloat = 0
    ) -> (progress: CGFloat, overdrag: CGFloat) {
        let width = sidebarWidth(in: bounds, leadingSafeAreaInset: leadingSafeAreaInset)
        let closedX = bounds.minX - presentationOverdrag - width
        let offsetFromClosed = sidebarFrame.minX - closedX
        if offsetFromClosed <= width {
            return (
                progress: min(max(offsetFromClosed / max(width, 1), 0), 1),
                overdrag: 0
            )
        }
        return (
            progress: 1,
            overdrag: min(max(offsetFromClosed - width, 0), presentationOverdrag)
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
        sidebarView.frame = sidebarFrame(
            progress: progress,
            overdrag: overdrag,
            in: bounds,
            leadingSafeAreaInset: leadingSafeAreaInset
        )
        dimmingView.frame = bounds
        dimmingView.alpha = min(max(progress, 0), 1)
    }
}

@MainActor
struct SidebarLeadingSafeAreaAdjustment {
    private(set) var appliedInset: CGFloat = 0

    static func requiredAdditionalInset(
        leadingBuffer: CGFloat,
        containerLeadingSafeAreaInset: CGFloat,
        inheritedLeadingSafeAreaInset: CGFloat?
    ) -> CGFloat {
        let targetBuffer = max(leadingBuffer, 0)
        let containerLeading = max(containerLeadingSafeAreaInset, 0)
        if let inheritedLeadingSafeAreaInset {
            let desiredTotal = containerLeading + targetBuffer
            return max(desiredTotal - max(inheritedLeadingSafeAreaInset, 0), 0)
        }
        return containerLeading > 0 ? 0 : targetBuffer
    }

    mutating func apply(_ inset: CGFloat, to viewController: UIViewController) {
        let targetInset = max(inset, 0)
        let delta = targetInset - appliedInset
        guard delta != 0 else { return }

        var insets = viewController.additionalSafeAreaInsets
        insets.left += delta
        viewController.additionalSafeAreaInsets = insets
        appliedInset = targetInset
    }

    mutating func update(
        leadingBuffer: CGFloat,
        containerLeadingSafeAreaInset: CGFloat,
        in viewController: UIViewController,
        isAtRestingFrame: Bool
    ) {
        let inheritedLeadingSafeAreaInset: CGFloat?
        if isAtRestingFrame,
            viewController.isViewLoaded,
            viewController.view.window != nil
        {
            inheritedLeadingSafeAreaInset = max(
                viewController.view.safeAreaInsets.left
                    - viewController.additionalSafeAreaInsets.left,
                0
            )
        } else {
            inheritedLeadingSafeAreaInset = nil
        }

        let targetInset = Self.requiredAdditionalInset(
            leadingBuffer: leadingBuffer,
            containerLeadingSafeAreaInset: containerLeadingSafeAreaInset,
            inheritedLeadingSafeAreaInset: inheritedLeadingSafeAreaInset
        )
        apply(targetInset, to: viewController)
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
