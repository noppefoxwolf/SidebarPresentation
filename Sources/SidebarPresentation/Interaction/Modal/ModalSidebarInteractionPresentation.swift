import UIKit

@MainActor
public final class ModalSidebarInteractionPresentation: SidebarInteractionPresentation {
    private var transitionController: SidebarTransitionController?
    private weak var presentedViewController: UIViewController?

    public func present(from interaction: SidebarInteraction, isInteractive: Bool) {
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
        presentedViewController?.dismiss(animated: animated)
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
