import UIKit

@MainActor
final class SidebarTransitionAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    let motion: SidebarPresentationMotion
    var isPresenting: Bool = true
    var isInteractiveTransition = false
    var onAnimationEnded: ((Bool) -> Void)?

    private var transitionAnimator: UIViewPropertyAnimator?
    private var preparedTransitionID: ObjectIdentifier?
    private(set) weak var preparedFromView: UIView?
    private(set) weak var preparedToView: UIView?

    var activeAnimator: UIViewPropertyAnimator? {
        transitionAnimator
    }

    var activeSidebarView: UIView? {
        isPresenting ? preparedToView : preparedFromView
    }

    init(sidebarWidth: CGFloat) {
        motion = SidebarPresentationMotion(sidebarWidth: sidebarWidth)
        super.init()
    }

    func transitionDuration(
        using transitionContext: (any UIViewControllerContextTransitioning)?
    ) -> TimeInterval {
        SidebarPresentationMotion.animationDuration
    }

    func animateTransition(
        using transitionContext: any UIViewControllerContextTransitioning
    ) {
        interruptibleAnimator(using: transitionContext).startAnimation()
    }

    func interruptibleAnimator(
        using transitionContext: any UIViewControllerContextTransitioning
    ) -> any UIViewImplicitlyAnimating {
        let transitionID = ObjectIdentifier(transitionContext as AnyObject)
        if preparedTransitionID == transitionID, let transitionAnimator {
            return transitionAnimator
        }

        guard let views = prepareViews(using: transitionContext) else {
            let animator = UIViewPropertyAnimator(duration: 0, curve: .linear)
            animator.addCompletion { [weak self] _ in
                transitionContext.completeTransition(false)
                self?.transitionAnimator = nil
            }
            transitionAnimator = animator
            return animator
        }

        let duration =
            transitionContext.isAnimated
            ? transitionDuration(using: transitionContext)
            : 0
        let curve: UIView.AnimationCurve = isInteractiveTransition
            ? .linear
            : SidebarPresentationMotion.animationCurve
        let isPresenting = self.isPresenting
        let motion = self.motion
        let containerView = transitionContext.containerView

        let animator = UIViewPropertyAnimator(
            duration: duration,
            curve: curve
        ) { [weak self] in
            let containerBounds = containerView.bounds
            let leadingSafeAreaInset = containerView.safeAreaInsets.left
            if isPresenting {
                let targetFrame = motion.sidebarFrame(
                    progress: 1,
                    in: containerBounds,
                    leadingSafeAreaInset: leadingSafeAreaInset
                )
                self?.applyLayout(targetFrame, to: views.toView)
            } else {
                let targetFrame = motion.sidebarFrame(
                    progress: 0,
                    in: containerBounds,
                    leadingSafeAreaInset: leadingSafeAreaInset
                )
                self?.applyLayout(targetFrame, to: views.fromView)
            }
        }
        animator.addCompletion { [weak self] (position: UIViewAnimatingPosition) in
            self?
                .completeTransition(
                    transitionContext,
                    fromView: views.fromView,
                    toView: views.toView,
                    isPresenting: isPresenting,
                    position: position
                )
        }
        transitionAnimator = animator
        return animator
    }

    func animationEnded(_ transitionCompleted: Bool) {
        transitionAnimator = nil
        preparedTransitionID = nil
        preparedFromView = nil
        preparedToView = nil
        onAnimationEnded?(transitionCompleted)
    }

    private func prepareViews(
        using transitionContext: any UIViewControllerContextTransitioning
    ) -> (fromView: UIView, toView: UIView)? {
        let transitionID = ObjectIdentifier(transitionContext as AnyObject)
        if preparedTransitionID == transitionID,
            let fromView = preparedFromView,
            let toView = preparedToView
        {
            return (fromView, toView)
        }

        preparedTransitionID = transitionID
        preparedFromView = nil
        preparedToView = nil

        guard let fromViewController = transitionContext.viewController(forKey: .from),
            let toViewController = transitionContext.viewController(forKey: .to),
            let fromView = fromViewController.view,
            let toView = toViewController.view
        else {
            return nil
        }

        let containerView = transitionContext.containerView
        if isPresenting {
            if toView.superview !== containerView {
                containerView.addSubview(toView)
            }
            toView.transform = .identity
            let initialFrame = motion.sidebarFrame(
                progress: 0,
                in: containerView.bounds,
                leadingSafeAreaInset: containerView.safeAreaInsets.left
            )
            applyLayout(initialFrame, to: toView)
        } else {
            fromView.transform = .identity
            applyLayout(transitionContext.initialFrame(for: fromViewController), to: fromView)
        }

        preparedFromView = fromView
        preparedToView = toView
        return (fromView, toView)
    }

    private func applyLayout(_ frame: CGRect, to view: UIView) {
        let targetBounds = CGRect(origin: view.bounds.origin, size: frame.size)
        if view.bounds != targetBounds {
            view.bounds = targetBounds
        }
        view.center = CGPoint(x: frame.midX, y: frame.midY)
    }

    private func completeTransition(
        _ transitionContext: any UIViewControllerContextTransitioning,
        fromView: UIView,
        toView: UIView,
        isPresenting: Bool,
        position: UIViewAnimatingPosition
    ) {
        if isPresenting {
            toView.transform = .identity
        } else {
            fromView.transform = .identity
        }
        let cancelled = transitionContext.transitionWasCancelled || position == .start
        if cancelled {
            if isPresenting {
                toView.removeFromSuperview()
            } else {
                let containerView = transitionContext.containerView
                let restoredFrame = motion.sidebarFrame(
                    progress: 1,
                    in: containerView.bounds,
                    leadingSafeAreaInset: containerView.safeAreaInsets.left
                )
                applyLayout(restoredFrame, to: fromView)
            }
        } else if !isPresenting {
            fromView.removeFromSuperview()
        }
        transitionContext.completeTransition(!cancelled)
    }
}
