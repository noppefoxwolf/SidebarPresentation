import UIKit

@MainActor
public final class ModalSidebarInteractionPresentation: SidebarInteractionPresentation {
    private var transitionController: SidebarTransitionController?
    private weak var presentedViewController: UIViewController?

    public var isVisible: Bool {
        guard let presentedViewController else { return false }
        return presentedViewController.presentingViewController != nil
            && !presentedViewController.isBeingDismissed
    }

    public func present(from interaction: SidebarInteraction, isInteractive: Bool) {
        if let presented = presentedViewController, presented.isBeingDismissed {
            guard !isInteractive, let coordinator = presented.transitionCoordinator else {
                return
            }
            coordinator.animate(alongsideTransition: nil) { [weak self, weak interaction] context in
                guard !context.isCancelled, let self, let interaction else { return }
                self.present(from: interaction, isInteractive: false)
            }
            return
        }

        guard !isVisible else { return }
        guard let parent = interaction.delegate?.viewController(for: interaction) else { return }
        guard let viewController = interaction.delegate?.sidebarInteraction(
            interaction,
            presentingViewControllerFor: parent
        ) else {
            return
        }

        let controller = SidebarTransitionController(
            sidebarWidth: sidebarWidth(for: viewController, interaction: interaction)
        )
        if isInteractive {
            controller.interactiveTransition = UIPercentDrivenInteractiveTransition()
        }
        viewController.modalPresentationStyle = .custom
        viewController.transitioningDelegate = controller
        viewController.traitOverrides.userInterfaceLevel = .elevated
        transitionController = controller
        presentedViewController = viewController
        parent.present(viewController, animated: true)
    }

    public func dismiss(from _: SidebarInteraction, animated: Bool) {
        guard let presented = presentedViewController else { return }
        if presented.isBeingPresented, let coordinator = presented.transitionCoordinator {
            coordinator.animate(alongsideTransition: nil) { context in
                guard !context.isCancelled else { return }
                presented.dismiss(animated: animated)
            }
        } else {
            presented.dismiss(animated: animated)
        }
    }

    public func handlePan(_ gesture: UIPanGestureRecognizer, in interaction: SidebarInteraction) {
        switch gesture.state {
        case .began:
            if transitionController?.interactiveTransition == nil {
                present(from: interaction, isInteractive: true)
                transitionController?.interactiveTransition?.completionCurve = .easeOut
            }

        case .changed:
            transitionController?.updateInteractivePresentation(
                translation: gesture.translation(in: gesture.view).x,
                in: gesture.view
            )

        case .ended:
            transitionController?.finishInteractivePresentation(
                velocity: gesture.velocity(in: gesture.view).x,
                translation: gesture.translation(in: gesture.view).x,
                in: gesture.view
            )

        case .cancelled, .failed:
            transitionController?.cancelInteractivePresentation()

        default:
            break
        }
    }
}
