import UIKit

@MainActor
final class SidebarModalPresentation: SidebarPresentationDriver {
    private var transitionController: SidebarTransitionController?
    private weak var presentedViewController: UIViewController?

    var isTrackingPresentPan: Bool {
        transitionController?.isTrackingPresentPan == true
    }

    var isVisible: Bool {
        guard !isTrackingPresentPan else { return false }
        guard let presentedViewController,
            presentedViewController.presentingViewController != nil
        else {
            return false
        }
        if let transitionController, transitionController.isTransitioning {
            return transitionController.isTargetingVisible
        }
        return !presentedViewController.isBeingDismissed
    }

    var isTransitioning: Bool {
        transitionController?.isTransitioning == true
            || presentedViewController?.isBeingPresented == true
            || presentedViewController?.isBeingDismissed == true
    }

    func present(from interaction: SidebarInteraction, animated: Bool, isInteractive: Bool) {
        if !isInteractive, transitionController?.interruptToPresent() == true {
            interaction.updatePresentGestureState()
            return
        }

        if !isInteractive {
            guard !isVisible, !isTransitioning else { return }
        }
        guard let parent = interaction.delegate?.viewController(for: interaction) else { return }
        guard let viewController = interaction.delegate?.sidebarInteraction(
            interaction,
            sidebarViewControllerFor: parent
        ) else {
            return
        }

        let controller = SidebarTransitionController(
            sidebarWidth: sidebarWidth(for: viewController, interaction: interaction)
        )
        controller.onTransitionStateChanged = { [weak interaction] in
            interaction?.updatePresentGestureState()
        }
        controller.onDismissed = { [weak self, weak controller] in
            guard let self, self.transitionController === controller else { return }
            self.transitionController = nil
            self.presentedViewController = nil
        }
        controller.canPresent = { [weak interaction] in
            interaction?.shouldBeginPresentPanGesture() ?? false
        }
        if isInteractive {
            controller.beginInteractivePresentation()
        }
        viewController.modalPresentationStyle = .custom
        viewController.transitioningDelegate = controller
        viewController.traitOverrides.userInterfaceLevel = .elevated
        transitionController = controller
        presentedViewController = viewController
        parent.present(viewController, animated: animated)
        interaction.updatePresentGestureState()
    }

    func dismiss(from interaction: SidebarInteraction, animated: Bool) {
        if transitionController?.interruptToDismiss(animated: animated) == true {
            interaction.updatePresentGestureState()
            return
        }
        presentedViewController?.dismiss(animated: animated)
        interaction.updatePresentGestureState()
    }

    func detach() {
        if transitionController?.interruptToDismiss(animated: false) == true {
            return
        }
        guard let presentedViewController else {
            transitionController = nil
            return
        }
        let controller = transitionController
        presentedViewController.dismiss(animated: false) { [weak self, weak controller] in
            guard let self, self.transitionController === controller else { return }
            self.transitionController = nil
            self.presentedViewController = nil
        }
    }

    func handlePan(_ gesture: UIPanGestureRecognizer, in interaction: SidebarInteraction) {
        switch gesture.state {
        case .began:
            guard !isVisible, !isTransitioning, transitionController?.interactiveTransition == nil
            else {
                return
            }
            present(from: interaction, animated: true, isInteractive: true)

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
            interaction.updatePresentGestureState()

        case .cancelled, .failed:
            transitionController?.cancelInteractivePresentation()
            interaction.updatePresentGestureState()

        default:
            break
        }
    }
}
