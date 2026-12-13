import UIKit

@MainActor
final class SidebarPresentationController: UIPresentationController {
    private let motion: SidebarPresentationMotion
    private let dimmingView = DimmingView()
    private let dismissPanGesture = UIPanGestureRecognizer()
    private var leadingSafeAreaAdjustment = SidebarLeadingSafeAreaAdjustment()

    var onDismissGesture: ((UIPanGestureRecognizer) -> Void)?

    init(
        presentedViewController: UIViewController,
        presenting presentingViewController: UIViewController?,
        sidebarWidth: CGFloat
    ) {
        motion = SidebarPresentationMotion(sidebarWidth: sidebarWidth)
        super
            .init(
                presentedViewController: presentedViewController,
                presenting: presentingViewController
            )

        dismissPanGesture.addTarget(self, action: #selector(onDismissPan))
        dimmingView.addInteraction(
            TapActionInteraction(action: { [weak presentedViewController] in
                presentedViewController?.dismiss(animated: true)
            })
        )
    }

    override var frameOfPresentedViewInContainerView: CGRect {
        guard let containerView else { return .zero }
        return motion.sidebarFrame(
            progress: 1,
            in: containerView.bounds,
            leadingSafeAreaInset: containerView.safeAreaInsets.left
        )
    }

    override func containerViewWillLayoutSubviews() {
        super.containerViewWillLayoutSubviews()
        dimmingView.frame = containerView?.bounds ?? .zero
        guard let presentedView, presentedView.transform == .identity else { return }
        presentedView.frame = frameOfPresentedViewInContainerView
        updateLeadingSafeAreaAdjustment(isAtRestingFrame: true)
    }

    override func presentationTransitionWillBegin() {
        guard let containerView else { return }

        updateLeadingSafeAreaAdjustment(isAtRestingFrame: false)

        dimmingView.frame = containerView.bounds
        dimmingView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dimmingView.alpha = 0
        containerView.insertSubview(dimmingView, at: 0)

        guard let coordinator = presentedViewController.transitionCoordinator else {
            dimmingView.alpha = 1
            return
        }

        coordinator.animate(alongsideTransition: { [weak self] _ in
            self?.dimmingView.alpha = 1
        })
    }

    override func presentationTransitionDidEnd(_ completed: Bool) {
        super.presentationTransitionDidEnd(completed)
        guard completed else {
            leadingSafeAreaAdjustment.reset(from: presentedViewController)
            dimmingView.removeFromSuperview()
            return
        }

        updateLeadingSafeAreaAdjustment(isAtRestingFrame: true)
        containerView?.addGestureRecognizer(dismissPanGesture)
    }

    override func dismissalTransitionWillBegin() {
        super.dismissalTransitionWillBegin()

        guard let coordinator = presentedViewController.transitionCoordinator else {
            dimmingView.alpha = 0
            return
        }

        coordinator.animate(alongsideTransition: { [weak self] _ in
            self?.dimmingView.alpha = 0
        })
    }

    override func dismissalTransitionDidEnd(_ completed: Bool) {
        super.dismissalTransitionDidEnd(completed)

        if completed {
            leadingSafeAreaAdjustment.reset(from: presentedViewController)
            containerView?.removeGestureRecognizer(dismissPanGesture)
            dimmingView.removeFromSuperview()
        } else {
            dimmingView.alpha = 1
            updateLeadingSafeAreaAdjustment(isAtRestingFrame: true)
        }
    }

    private func updateLeadingSafeAreaAdjustment(isAtRestingFrame: Bool) {
        guard let containerView else { return }

        let restingMinX = containerView.bounds.minX - motion.presentationOverdrag
        let isResting =
            isAtRestingFrame
            && presentedView?.transform == .identity
            && presentedView.map { abs($0.frame.minX - restingMinX) < 0.5 } == true
        leadingSafeAreaAdjustment.update(
            leadingBuffer: motion.presentationOverdrag,
            containerLeadingSafeAreaInset: containerView.safeAreaInsets.left,
            in: presentedViewController,
            isAtRestingFrame: isResting
        )
    }

    @objc
    private func onDismissPan(_ gesture: UIPanGestureRecognizer) {
        onDismissGesture?(gesture)
    }
}
