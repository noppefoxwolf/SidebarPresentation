import UIKit

@MainActor
public final class SidebarTransitionController: NSObject, UIViewControllerTransitioningDelegate {
    public static let defaultSidebarWidth: CGFloat = 320

    let sidebarWidth: CGFloat
    var animator: SidebarTransitionAnimator? = nil
    var interactiveTransition: UIPercentDrivenInteractiveTransition? = nil
    var onTransitionStateChanged: (() -> Void)?
    var onDismissed: (() -> Void)?
    var canPresent: (() -> Bool)?
    var isTrackingInteractivePresentation = false
    private let motion: SidebarPresentationMotion
    private var overdragAnimator: UIViewPropertyAnimator? = nil
    private var isTrackingDismissGesture = false
    private var dismissPanStartProgress: CGFloat = 1
    private var dismissPanStartOverdrag: CGFloat = 0

    var isTransitioning: Bool {
        animator?.activeAnimator != nil || overdragAnimator != nil || isTrackingDismissGesture
    }

    var isTargetingVisible: Bool {
        guard let animator, let activeAnimator = animator.activeAnimator else { return false }
        return animator.isPresenting ? !activeAnimator.isReversed : activeAnimator.isReversed
    }

    public init(sidebarWidth: CGFloat = SidebarTransitionController.defaultSidebarWidth) {
        self.sidebarWidth = sidebarWidth
        motion = SidebarPresentationMotion(sidebarWidth: sidebarWidth)
    }

    public func animationController(
        forPresented presented: UIViewController,
        presenting: UIViewController,
        source: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        let animator = SidebarTransitionAnimator(sidebarWidth: sidebarWidth)
        animator.onAnimationEnded = { [weak self, weak animator] completed in
            guard let self else { return }
            let didDismiss =
                (animator?.isPresenting == true && !completed)
                || (animator?.isPresenting == false && completed)
            self.isTrackingDismissGesture = false
            self.isTrackingInteractivePresentation = false
            self.overdragAnimator?.stopAnimation(true)
            self.overdragAnimator = nil
            self.interactiveTransition = nil
            if didDismiss {
                self.onDismissed?()
            }
            self.onTransitionStateChanged?()
        }
        animator.isInteractiveTransition = interactiveTransition != nil
        animator.isPresenting = true
        self.animator = animator
        onTransitionStateChanged?()
        return animator
    }

    public func presentationController(
        forPresented presented: UIViewController,
        presenting: UIViewController?,
        source: UIViewController
    ) -> UIPresentationController? {
        let presentationController = SidebarPresentationController(
            presentedViewController: presented,
            presenting: presenting,
            sidebarWidth: sidebarWidth
        )
        presentationController.onDismissGesture = { [weak self, weak presented] gesture in
            self?.handleDismissGesture(gesture, presented: presented)
        }
        presentationController.onDimmingViewTap = { [weak self, weak presented] in
            if self?.interruptToDismiss() == true {
                return
            }
            presented?.dismiss(animated: true)
        }
        presentationController.onDismissed = { [weak self] in
            self?.onDismissed?()
            self?.onTransitionStateChanged?()
        }
        return presentationController
    }

    public func interactionControllerForPresentation(
        using animator: any UIViewControllerAnimatedTransitioning
    ) -> (any UIViewControllerInteractiveTransitioning)? {
        guard let animator = animator as? SidebarTransitionAnimator,
            animator === self.animator
        else {
            return nil
        }
        return interactiveTransition
    }

    public func animationController(forDismissed dismissed: UIViewController) -> (
        any UIViewControllerAnimatedTransitioning
    )? {
        animator?.isPresenting = false
        animator?.isInteractiveTransition = interactiveTransition != nil
        onTransitionStateChanged?()
        return animator
    }

    public func interactionControllerForDismissal(
        using animator: any UIViewControllerAnimatedTransitioning
    ) -> (any UIViewControllerInteractiveTransitioning)? {
        guard let animator = animator as? SidebarTransitionAnimator,
            animator === self.animator
        else {
            return nil
        }
        return interactiveTransition
    }

    func interruptToPresent() -> Bool {
        guard let animator, let activeAnimator = animator.activeAnimator else { return false }

        let shouldReverse = !animator.isPresenting
        if interactiveTransition == nil,
            overdragAnimator == nil,
            activeAnimator.isRunning,
            activeAnimator.isReversed == shouldReverse
        {
            return true
        }

        isTrackingDismissGesture = false
        stopOverdragAnimator()

        if let interactiveTransition {
            interactiveTransition.timingCurve = nil
            interactiveTransition.pause()
            if animator.isPresenting {
                interactiveTransition.finish()
            } else {
                interactiveTransition.cancel()
            }
        } else {
            activeAnimator.pauseAnimation()
            if activeAnimator.isReversed != shouldReverse {
                activeAnimator.isReversed = shouldReverse
            }
            activeAnimator.continueAnimation(withTimingParameters: nil, durationFactor: 0)
        }
        onTransitionStateChanged?()
        return true
    }

    func interruptToDismiss(animated: Bool = true) -> Bool {
        guard let animator, let activeAnimator = animator.activeAnimator else { return false }

        let shouldReverse = animator.isPresenting
        if animated,
            interactiveTransition == nil,
            overdragAnimator == nil,
            activeAnimator.isRunning,
            activeAnimator.isReversed == shouldReverse
        {
            return true
        }

        isTrackingDismissGesture = false
        isTrackingInteractivePresentation = false
        stopOverdragAnimator()
        if let sidebarView = animator.activeSidebarView, sidebarView.transform != .identity {
            if animated {
                let cancelAnimator = UIViewPropertyAnimator(
                    duration: SidebarPresentationMotion.overdragSettleDuration(
                        for: motion.overdrag(
                            for: sidebarView.transform,
                            width: sidebarView.bounds.width
                        ),
                        maxOverdrag: motion.presentationOverdrag
                    ),
                    curve: SidebarPresentationMotion.animationCurve
                ) {
                    sidebarView.transform = .identity
                }
                cancelAnimator.addCompletion { [weak self, weak cancelAnimator] _ in
                    if self?.overdragAnimator === cancelAnimator {
                        self?.overdragAnimator = nil
                    }
                }
                overdragAnimator = cancelAnimator
                cancelAnimator.startAnimation()
            } else {
                sidebarView.transform = .identity
            }
        }

        if let interactiveTransition {
            interactiveTransition.timingCurve = nil
            interactiveTransition.pause()
            if !animated {
                interactiveTransition.update(animator.isPresenting ? 0 : 1)
                interactiveTransition.completionSpeed = 100
            }
            if animator.isPresenting {
                interactiveTransition.cancel()
            } else {
                interactiveTransition.finish()
            }
        } else {
            activeAnimator.pauseAnimation()
            if activeAnimator.isReversed != shouldReverse {
                activeAnimator.isReversed = shouldReverse
            }
            if !animated {
                activeAnimator.fractionComplete = 1
            }
            activeAnimator.continueAnimation(withTimingParameters: nil, durationFactor: 0)
        }
        onTransitionStateChanged?()
        return true
    }

    func updateInteractivePresentation(translation: CGFloat, in referenceView: UIView?) {
        guard overdragAnimator == nil, let interactiveTransition else { return }

        let width = effectiveSidebarWidth(in: referenceView)
        let progress = SidebarGestureMetrics.presentationProgress(
            translation: translation,
            width: width
        )
        let overdrag = SidebarGestureMetrics.presentationOverdrag(
            translation: translation,
            width: width
        )
        interactiveTransition.update(progress)
        animator?.preparedToView?.transform = motion.overdragTransform(
            overdrag: overdrag,
            width: width
        )
    }

    func finishInteractivePresentation(
        velocity: CGFloat,
        translation: CGFloat,
        in referenceView: UIView?
    ) {
        guard overdragAnimator == nil, let interactiveTransition else { return }

        let width = effectiveSidebarWidth(in: referenceView)
        let progress = SidebarGestureMetrics.presentationProgress(
            translation: translation,
            width: width
        )
        guard SidebarGestureMetrics.shouldFinishPresentation(
            velocity: velocity,
            progress: progress
        ) else {
            cancelInteractivePresentation()
            return
        }

        guard let toView = animator?.preparedToView, toView.transform != .identity else {
            let remainingDistance = (1 - progress) * width
            interactiveTransition.timingCurve =
                SidebarPresentationMotion.slideSpringTimingParameters(
                    remainingDistance: remainingDistance,
                    velocity: velocity
                )
            interactiveTransition.finish()
            return
        }

        settleOverdrag(on: toView, width: width) { [weak interactiveTransition] in
            interactiveTransition?.finish()
        }
    }

    func cancelInteractivePresentation() {
        guard overdragAnimator == nil else { return }

        if let toView = animator?.preparedToView, toView.transform != .identity {
            let currentOverdrag = motion.overdrag(
                for: toView.transform,
                width: toView.bounds.width
            )
            let settleDuration = SidebarPresentationMotion.overdragSettleDuration(
                for: currentOverdrag,
                maxOverdrag: motion.presentationOverdrag
            )
            let cancelAnimator = UIViewPropertyAnimator(
                duration: settleDuration,
                curve: SidebarPresentationMotion.animationCurve
            ) {
                toView.transform = .identity
            }
            cancelAnimator.addCompletion { [weak self, weak cancelAnimator] _ in
                if self?.overdragAnimator === cancelAnimator {
                    self?.overdragAnimator = nil
                }
            }
            overdragAnimator = cancelAnimator
            cancelAnimator.startAnimation()
        }
        interactiveTransition?.cancel()
    }

    private func settleOverdrag(
        on sidebarView: UIView,
        width: CGFloat,
        completion: @escaping @MainActor () -> Void
    ) {
        let currentOverdrag = motion.overdrag(for: sidebarView.transform, width: width)
        let settleAnimator = motion.makeOverdragSettleAnimator(
            overdrag: currentOverdrag,
            fallbackDuration: SidebarPresentationMotion.overdragSettleDuration(
                for: currentOverdrag,
                maxOverdrag: motion.presentationOverdrag
            )
        )
        settleAnimator.addAnimations {
            sidebarView.transform = .identity
        }
        settleAnimator.addCompletion { [weak self, weak settleAnimator, weak sidebarView] _ in
            guard let self, self.overdragAnimator === settleAnimator else { return }
            self.overdragAnimator = nil
            sidebarView?.superview?.setNeedsLayout()
            completion()
        }
        overdragAnimator = settleAnimator
        settleAnimator.startAnimation()
    }

    private func stopOverdragAnimator() {
        guard let overdragAnimator else { return }
        overdragAnimator.stopAnimation(true)
        self.overdragAnimator = nil
    }

    private func stopOverdragAnimatorAndCaptureOverdrag(width: CGFloat) -> CGFloat {
        let sidebarView = animator?.activeSidebarView
        let capturedOverdrag: CGFloat
        if let sidebarView {
            if overdragAnimator?.isRunning == true,
                let presentationTransform = sidebarView.layer.presentation()?.affineTransform()
            {
                capturedOverdrag = motion.overdrag(for: presentationTransform, width: width)
            } else {
                capturedOverdrag = motion.overdrag(for: sidebarView.transform, width: width)
            }
        } else {
            capturedOverdrag = 0
        }

        stopOverdragAnimator()
        sidebarView?.transform = motion.overdragTransform(overdrag: capturedOverdrag, width: width)
        return capturedOverdrag
    }

    private func currentPresentationProgress(for animator: SidebarTransitionAnimator) -> CGFloat {
        let fraction: CGFloat
        if let interactiveTransition {
            fraction = interactiveTransition.percentComplete
        } else if let activeAnimator = animator.activeAnimator {
            let raw = activeAnimator.fractionComplete
            fraction = activeAnimator.isReversed ? (1 - raw) : raw
        } else {
            return animator.isPresenting ? 0 : 1
        }
        return animator.isPresenting ? fraction : (1 - fraction)
    }

    private func effectiveSidebarWidth(in referenceView: UIView?) -> CGFloat {
        let targetView = animator?.activeSidebarView?.superview ?? referenceView
        let bounds = targetView?.bounds ?? .zero
        guard bounds.width > 0 else { return sidebarWidth }
        let leadingSafeAreaInset = targetView?.safeAreaInsets.left ?? 0
        return motion.sidebarWidth(
            in: bounds,
            leadingSafeAreaInset: leadingSafeAreaInset
        )
    }

    private func handleDismissGesture(
        _ gesture: UIPanGestureRecognizer,
        presented: UIViewController?
    ) {
        let width = effectiveSidebarWidth(in: gesture.view)

        switch gesture.state {
        case .began:
            guard !isTrackingInteractivePresentation else { return }
            if let animator, let activeAnimator = animator.activeAnimator {
                let capturedOverdrag = stopOverdragAnimatorAndCaptureOverdrag(width: width)
                if let interactiveTransition {
                    interactiveTransition.pause()
                    let fraction = interactiveTransition.percentComplete
                    dismissPanStartProgress = animator.isPresenting ? fraction : (1 - fraction)
                } else {
                    activeAnimator.pauseAnimation()
                    if activeAnimator.isReversed {
                        activeAnimator.isReversed = false
                    }
                    let fraction = activeAnimator.fractionComplete
                    dismissPanStartProgress = animator.isPresenting ? fraction : (1 - fraction)
                }
                dismissPanStartOverdrag = capturedOverdrag
                isTrackingDismissGesture = true
                onTransitionStateChanged?()
                return
            }

            guard interactiveTransition == nil,
                let presented,
                presented.presentedViewController == nil,
                !presented.isBeingPresented,
                !presented.isBeingDismissed
            else {
                return
            }

            let interaction = UIPercentDrivenInteractiveTransition()
            interaction.completionCurve = .easeOut
            interactiveTransition = interaction
            dismissPanStartProgress = 1
            dismissPanStartOverdrag = 0
            isTrackingDismissGesture = true
            presented.dismiss(animated: true)

        case .changed:
            guard isTrackingDismissGesture, let animator else { return }
            let startTranslation =
                dismissPanStartProgress * width
                + SidebarGestureMetrics.presentationExcess(
                    forOverdrag: dismissPanStartOverdrag,
                    maxOverdrag: motion.presentationOverdrag
                )
            let effectiveTranslation = startTranslation + gesture.translation(in: gesture.view).x
            let presentationProgress = SidebarGestureMetrics.presentationProgress(
                translation: effectiveTranslation,
                width: width
            )
            let overdrag = SidebarGestureMetrics.presentationOverdrag(
                translation: effectiveTranslation,
                width: width
            )
            let fraction = animator.isPresenting ? presentationProgress : (1 - presentationProgress)

            if let interactiveTransition {
                interactiveTransition.update(fraction)
            } else {
                animator.activeAnimator?.fractionComplete = fraction
            }
            animator.activeSidebarView?.transform = motion.overdragTransform(
                overdrag: overdrag,
                width: width
            )

        case .ended:
            guard isTrackingDismissGesture, let animator else { return }
            isTrackingDismissGesture = false
            let startTranslation =
                dismissPanStartProgress * width
                + SidebarGestureMetrics.presentationExcess(
                    forOverdrag: dismissPanStartOverdrag,
                    maxOverdrag: motion.presentationOverdrag
                )
            let effectiveTranslation = startTranslation + gesture.translation(in: gesture.view).x
            let presentationProgress = SidebarGestureMetrics.presentationProgress(
                translation: effectiveTranslation,
                width: width
            )
            let velocity = gesture.velocity(in: gesture.view).x
            let shouldPresent =
                (canPresent?() ?? true)
                && SidebarGestureMetrics.shouldPresent(
                    velocity: velocity,
                    progress: presentationProgress
                )
            finishTrackedTransition(
                animator: animator,
                shouldPresent: shouldPresent,
                presentationProgress: presentationProgress,
                velocity: velocity,
                width: width
            )

        case .cancelled, .failed:
            guard isTrackingDismissGesture, let animator else { return }
            isTrackingDismissGesture = false
            let presentationProgress = currentPresentationProgress(for: animator)
            let shouldPresent =
                (canPresent?() ?? true)
                && presentationProgress >= SidebarPresentationMotion.completionThreshold
            finishTrackedTransition(
                animator: animator,
                shouldPresent: shouldPresent,
                presentationProgress: presentationProgress,
                velocity: 0,
                width: width
            )

        default:
            break
        }
    }

    private func finishTrackedTransition(
        animator: SidebarTransitionAnimator,
        shouldPresent: Bool,
        presentationProgress: CGFloat,
        velocity: CGFloat,
        width: CGFloat
    ) {
        let shouldComplete = shouldPresent == animator.isPresenting

        if let sidebarView = animator.activeSidebarView, sidebarView.transform != .identity {
            if shouldPresent {
                settleOverdrag(on: sidebarView, width: width) { [weak self, weak animator] in
                    guard let self, let animator else { return }
                    self.resumeTransition(
                        animator: animator,
                        shouldComplete: shouldComplete,
                        shouldPresent: true,
                        presentationProgress: presentationProgress,
                        velocity: velocity,
                        width: width
                    )
                }
                onTransitionStateChanged?()
                return
            } else {
                let currentOverdrag = motion.overdrag(for: sidebarView.transform, width: width)
                let cancelAnimator = UIViewPropertyAnimator(
                    duration: SidebarPresentationMotion.overdragSettleDuration(
                        for: currentOverdrag,
                        maxOverdrag: motion.presentationOverdrag
                    ),
                    curve: SidebarPresentationMotion.animationCurve
                ) {
                    sidebarView.transform = .identity
                }
                cancelAnimator.addCompletion { [weak self, weak cancelAnimator] _ in
                    if self?.overdragAnimator === cancelAnimator {
                        self?.overdragAnimator = nil
                    }
                }
                overdragAnimator = cancelAnimator
                cancelAnimator.startAnimation()
            }
        }

        resumeTransition(
            animator: animator,
            shouldComplete: shouldComplete,
            shouldPresent: shouldPresent,
            presentationProgress: presentationProgress,
            velocity: velocity,
            width: width
        )
    }

    private func resumeTransition(
        animator: SidebarTransitionAnimator,
        shouldComplete: Bool,
        shouldPresent: Bool,
        presentationProgress: CGFloat,
        velocity: CGFloat,
        width: CGFloat
    ) {
        if let interactiveTransition {
            if shouldPresent {
                let remainingDistance = (1 - presentationProgress) * width
                interactiveTransition.timingCurve =
                    SidebarPresentationMotion.slideSpringTimingParameters(
                        remainingDistance: remainingDistance,
                        velocity: velocity
                    )
            } else {
                interactiveTransition.timingCurve = nil
            }
            if shouldComplete {
                interactiveTransition.finish()
            } else {
                interactiveTransition.cancel()
            }
        } else if let activeAnimator = animator.activeAnimator {
            activeAnimator.isReversed = !shouldComplete
            let timingParameters: (any UITimingCurveProvider)? =
                shouldPresent
                ? SidebarPresentationMotion.slideSpringTimingParameters(
                    remainingDistance: (1 - presentationProgress) * width,
                    velocity: velocity
                )
                : nil
            activeAnimator.continueAnimation(
                withTimingParameters: timingParameters,
                durationFactor: 0
            )
        }
        onTransitionStateChanged?()
    }
}
