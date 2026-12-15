import UIKit

@MainActor
final class SidebarPresentationController: UIPresentationController, UIGestureRecognizerDelegate {
    private let motion: SidebarPresentationMotion
    private let dimmingView = DimmingView()
    private let dismissPanGesture = UIPanGestureRecognizer()

    var onDismissGesture: ((UIPanGestureRecognizer) -> Void)?
    var onDimmingViewTap: (() -> Void)?
    var onDismissed: (() -> Void)?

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

        dismissPanGesture.maximumNumberOfTouches = 1
        dismissPanGesture.delegate = self
        dismissPanGesture.addTarget(self, action: #selector(onDismissPan))
        dimmingView.addInteraction(
            TapActionInteraction(action: { [weak self, weak presentedViewController] in
                if let onDimmingViewTap = self?.onDimmingViewTap {
                    onDimmingViewTap()
                } else {
                    presentedViewController?.dismiss(animated: true)
                }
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
        guard presentedViewController.transitionCoordinator == nil,
            let presentedView,
            presentedView.transform == .identity
        else {
            return
        }
        presentedView.frame = frameOfPresentedViewInContainerView
    }

    override func presentationTransitionWillBegin() {
        guard let containerView else { return }

        dimmingView.frame = containerView.bounds
        dimmingView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dimmingView.alpha = 0
        containerView.insertSubview(dimmingView, at: 0)
        containerView.addGestureRecognizer(dismissPanGesture)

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
            containerView?.removeGestureRecognizer(dismissPanGesture)
            dimmingView.removeFromSuperview()
            onDismissed?()
            return
        }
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
            containerView?.removeGestureRecognizer(dismissPanGesture)
            dimmingView.removeFromSuperview()
            onDismissed?()
        } else {
            dimmingView.alpha = 1
        }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === dismissPanGesture, let gestureView = dismissPanGesture.view else {
            return true
        }
        return SidebarGestureMetrics.shouldBeginDismissPan(
            velocity: dismissPanGesture.velocity(in: gestureView)
        )
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === dismissPanGesture else { return false }
        return SidebarGestureMetrics.isActiveNavigationPopGesture(
            otherGestureRecognizer,
            within: presentedViewController.view
        )
    }

    @objc
    private func onDismissPan(_ gesture: UIPanGestureRecognizer) {
        onDismissGesture?(gesture)
    }
}
