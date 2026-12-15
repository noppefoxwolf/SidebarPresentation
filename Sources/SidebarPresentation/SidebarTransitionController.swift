import UIKit

@MainActor
public final class SidebarTransitionController: NSObject, UIViewControllerTransitioningDelegate {
    public static let defaultSidebarWidth: CGFloat = SidebarPresentationMotion.defaultSidebarWidth

    private enum PanState {
        case none
        case presenting(SidebarPanSession)
        case dismissing(SidebarPanSession)
    }

    let sidebarWidth: CGFloat
    var animator: SidebarTransitionAnimator?
    var interactiveTransition: UIPercentDrivenInteractiveTransition?
    var onTransitionStateChanged: (() -> Void)?
    var onDismissed: (() -> Void)?
    var canPresent: (() -> Bool)?

    private let motion: SidebarPresentationMotion
    private let overdragController: SidebarOverdragController
    private var panState: PanState = .none

    var isTrackingPresentPan: Bool {
        if case .presenting = panState {
            return true
        }
        return false
    }

    var isTransitioning: Bool {
        if case .none = panState {
            return animator?.activeAnimator != nil || overdragController.isAnimating
        }
        return true
    }

    var isTargetingVisible: Bool {
        guard let animator, let activeAnimator = animator.activeAnimator else { return false }
        return animator.isPresenting ? !activeAnimator.isReversed : activeAnimator.isReversed
    }

    public init(sidebarWidth: CGFloat = SidebarTransitionController.defaultSidebarWidth) {
        self.sidebarWidth = sidebarWidth
        let motion = SidebarPresentationMotion(sidebarWidth: sidebarWidth)
        self.motion = motion
        overdragController = SidebarOverdragController(motion: motion)
    }

    public func animationController(
        forPresented presented: UIViewController,
        presenting: UIViewController,
        source: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        let animator = SidebarTransitionAnimator(sidebarWidth: sidebarWidth)
        animator.onAnimationEnded = { [weak self] _ in
            guard let self else { return }
            self.panState = .none
            self.overdragController.stop()
            self.interactiveTransition = nil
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

    func beginInteractivePresentation() {
        let interaction = UIPercentDrivenInteractiveTransition()
        interaction.completionCurve = .easeOut
        interactiveTransition = interaction
        panState = .presenting(
            SidebarPanSession(
                startProgress: 0,
                startOverdrag: 0,
                maxOverdrag: motion.presentationOverdrag
            )
        )
    }

    func updateInteractivePresentation(translation: CGFloat, in referenceView: UIView?) {
        guard !overdragController.isAnimating,
            case .presenting(let session) = panState,
            let interactiveTransition
        else {
            return
        }

        let width = effectiveSidebarWidth(in: referenceView)
        let evaluated = session.evaluate(translation: translation, width: width)
        interactiveTransition.update(evaluated.progress)
        animator?.preparedToView?.transform = motion.overdragTransform(
            overdrag: evaluated.overdrag,
            width: width
        )
    }

    func finishInteractivePresentation(
        velocity: CGFloat,
        translation: CGFloat,
        in referenceView: UIView?
    ) {
        guard !overdragController.isAnimating,
            case .presenting(let session) = panState,
            let animator
        else {
            panState = .none
            return
        }
        panState = .none

        let width = effectiveSidebarWidth(in: referenceView)
        let evaluated = session.evaluate(translation: translation, width: width)
        let shouldPresent = SidebarGestureMetrics.shouldPresent(
            velocity: velocity,
            progress: evaluated.progress
        )
        finishTrackedTransition(
            animator: animator,
            shouldPresent: shouldPresent,
            presentationProgress: evaluated.progress,
            velocity: velocity,
            width: width
        )
    }

    func cancelInteractivePresentation() {
        guard !overdragController.isAnimating, case .presenting = panState else {
            panState = .none
            return
        }
        panState = .none

        if let toView = animator?.preparedToView {
            overdragController.reset(on: toView, width: toView.bounds.width, animated: true)
        }
        interactiveTransition?.timingCurve = nil
        interactiveTransition?.cancel()
        onTransitionStateChanged?()
    }

    func interruptToPresent() -> Bool {
        guard let animator, let activeAnimator = animator.activeAnimator else { return false }

        let shouldReverse = !animator.isPresenting
        if interactiveTransition == nil,
            !overdragController.isAnimating,
            activeAnimator.isRunning,
            activeAnimator.isReversed == shouldReverse
        {
            return true
        }

        panState = .none
        overdragController.stop()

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
            !overdragController.isAnimating,
            activeAnimator.isRunning,
            activeAnimator.isReversed == shouldReverse
        {
            return true
        }

        panState = .none
        if let sidebarView = animator.activeSidebarView {
            overdragController.reset(
                on: sidebarView,
                width: sidebarView.bounds.width,
                animated: animated
            )
        } else {
            overdragController.stop()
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
            guard !isTrackingPresentPan else { return }
            if let animator, let activeAnimator = animator.activeAnimator {
                let capturedOverdrag = overdragController.stopAndCaptureOverdrag(
                    on: animator.activeSidebarView,
                    width: width
                )
                let startProgress: CGFloat
                if let interactiveTransition {
                    interactiveTransition.pause()
                    let fraction = interactiveTransition.percentComplete
                    startProgress = animator.isPresenting ? fraction : (1 - fraction)
                } else {
                    activeAnimator.pauseAnimation()
                    if activeAnimator.isReversed {
                        activeAnimator.isReversed = false
                    }
                    let fraction = activeAnimator.fractionComplete
                    startProgress = animator.isPresenting ? fraction : (1 - fraction)
                }
                panState = .dismissing(
                    SidebarPanSession(
                        startProgress: startProgress,
                        startOverdrag: capturedOverdrag,
                        maxOverdrag: motion.presentationOverdrag
                    )
                )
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
            panState = .dismissing(
                SidebarPanSession(
                    startProgress: 1,
                    startOverdrag: 0,
                    maxOverdrag: motion.presentationOverdrag
                )
            )
            presented.dismiss(animated: true)

        case .changed:
            guard case .dismissing(let session) = panState, let animator else { return }
            let evaluated = session.evaluate(
                translation: gesture.translation(in: gesture.view).x,
                width: width
            )
            let fraction =
                animator.isPresenting ? evaluated.progress : (1 - evaluated.progress)
            if let interactiveTransition {
                interactiveTransition.update(fraction)
            } else {
                animator.activeAnimator?.fractionComplete = fraction
            }
            animator.activeSidebarView?.transform = motion.overdragTransform(
                overdrag: evaluated.overdrag,
                width: width
            )

        case .ended:
            guard case .dismissing(let session) = panState, let animator else { return }
            panState = .none
            let evaluated = session.evaluate(
                translation: gesture.translation(in: gesture.view).x,
                width: width
            )
            let velocity = gesture.velocity(in: gesture.view).x
            let shouldPresent =
                (canPresent?() ?? true)
                && SidebarGestureMetrics.shouldPresent(
                    velocity: velocity,
                    progress: evaluated.progress
                )
            finishTrackedTransition(
                animator: animator,
                shouldPresent: shouldPresent,
                presentationProgress: evaluated.progress,
                velocity: velocity,
                width: width
            )

        case .cancelled, .failed:
            guard case .dismissing = panState, let animator else { return }
            panState = .none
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
                overdragController.settle(on: sidebarView, width: width) {
                    [weak self, weak animator] in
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
                overdragController.reset(on: sidebarView, width: width, animated: true)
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
