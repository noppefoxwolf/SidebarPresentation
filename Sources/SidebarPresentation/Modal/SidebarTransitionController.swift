import UIKit

@MainActor
public final class SidebarTransitionController: NSObject, UIViewControllerTransitioningDelegate {
    public static let defaultSidebarWidth: CGFloat = 320

    let sidebarWidth: CGFloat
    var animator: SidebarTransitionAnimator? = nil
    var interactiveTransition: UIPercentDrivenInteractiveTransition? = nil
    private let motion: SidebarPresentationMotion
    private var overdragAnimator: UIViewPropertyAnimator? = nil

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
        animator.onAnimationEnded = { [weak self] _ in
            self?.overdragAnimator?.stopAnimation(true)
            self?.overdragAnimator = nil
            self?.interactiveTransition = nil
        }
        animator.isInteractiveTransition = interactiveTransition != nil
        animator.isPresenting = true
        self.animator = animator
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

        let currentOverdrag = motion.overdrag(for: toView.transform, width: width)
        let settleAnimator = motion.makeOverdragSettleAnimator(
            overdrag: currentOverdrag,
            fallbackDuration: SidebarPresentationMotion.overdragSettleDuration(
                for: currentOverdrag,
                maxOverdrag: motion.presentationOverdrag
            )
        )
        settleAnimator.addAnimations {
            toView.transform = .identity
        }
        settleAnimator.addCompletion { [weak self, weak interactiveTransition, weak toView] _ in
            self?.overdragAnimator = nil
            toView?.superview?.setNeedsLayout()
            interactiveTransition?.finish()
        }
        overdragAnimator = settleAnimator
        settleAnimator.startAnimation()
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

    private func effectiveSidebarWidth(in referenceView: UIView?) -> CGFloat {
        let targetView = animator?.preparedToView?.superview ?? referenceView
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
        let translation = gesture.translation(in: gesture.view).x
        let fractionCompleted = SidebarGestureMetrics.dismissalProgress(
            translation: translation,
            width: effectiveSidebarWidth(in: gesture.view)
        )

        switch gesture.state {
        case .began:
            guard interactiveTransition == nil, let presented else { return }

            let interaction = UIPercentDrivenInteractiveTransition()
            interaction.completionCurve = .easeOut
            interactiveTransition = interaction
            presented.dismiss(animated: true)

        case .changed:
            interactiveTransition?.update(fractionCompleted)

        case .ended:
            guard let interactiveTransition else { return }
            let velocity = gesture.velocity(in: gesture.view).x
            if SidebarGestureMetrics.shouldFinishDismissal(
                velocity: velocity,
                progress: fractionCompleted
            ) {
                interactiveTransition.finish()
            } else {
                interactiveTransition.cancel()
            }

        case .cancelled, .failed:
            interactiveTransition?.cancel()

        default:
            break
        }
    }
}
