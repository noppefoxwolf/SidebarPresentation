import UIKit

@MainActor
public final class EmbeddedSidebarInteractionPresentation: SidebarInteractionPresentation {
    private var embeddedViewController: SidebarEmbeddedViewController?

    public var isVisible: Bool {
        embeddedViewController?.isVisible == true
    }

    public var isTransitioning: Bool {
        embeddedViewController?.isTransitioning == true
    }

    public var isTrackingPresentPan: Bool {
        embeddedViewController?.isTrackingPresentPan == true
    }

    public func present(from interaction: SidebarInteraction, animated: Bool, isInteractive: Bool) {
        guard let parent = interaction.delegate?.viewController(for: interaction) else { return }

        if let embeddedViewController,
            embeddedViewController.parent === parent
        {
            if isInteractive {
                embeddedViewController.beginInteractivePresentation()
            } else {
                embeddedViewController.show(animated: animated)
            }
            interaction.updatePresentGestureState()
            return
        }

        detach()

        guard let viewController = interaction.delegate?.sidebarInteraction(
            interaction,
            presentingViewControllerFor: parent
        ) else {
            return
        }

        let embedded = SidebarEmbeddedViewController(
            sidebarViewController: viewController,
            sidebarWidth: sidebarWidth(for: viewController, interaction: interaction)
        )
        embedded.onStateChanged = { [weak interaction] in
            interaction?.updatePresentGestureState()
        }
        embedded.canPresent = { [weak interaction] in
            interaction?.shouldBeginPresentPanGesture() ?? false
        }

        parent.addChild(embedded)
        embedded.view.frame = parent.view.bounds
        embedded.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        parent.view.addSubview(embedded.view)
        embedded.didMove(toParent: parent)
        embeddedViewController = embedded

        if isInteractive {
            embedded.beginInteractivePresentation()
        } else {
            embedded.show(animated: animated)
        }
        interaction.updatePresentGestureState()
    }

    public func dismiss(from _: SidebarInteraction, animated: Bool) {
        embeddedViewController?.hide(animated: animated)
    }

    public func handlePan(_ gesture: UIPanGestureRecognizer, in interaction: SidebarInteraction) {
        switch gesture.state {
        case .began:
            guard !isVisible, !isTransitioning else { return }
            present(from: interaction, animated: true, isInteractive: true)

        case .changed:
            guard let embeddedViewController else { return }
            embeddedViewController.updateInteractivePresentation(
                translation: gesture.translation(in: gesture.view).x
            )

        case .ended:
            guard let embeddedViewController else { return }
            let velocity = gesture.velocity(in: gesture.view).x
            embeddedViewController.updateInteractivePresentation(
                translation: gesture.translation(in: gesture.view).x
            )
            if SidebarGestureMetrics.shouldFinishPresentation(
                velocity: velocity,
                progress: embeddedViewController.currentPresentationProgress
            ) {
                embeddedViewController.finishInteractivePresentation(velocity: velocity)
            } else {
                embeddedViewController.cancelInteractivePresentation()
            }

        case .cancelled, .failed:
            embeddedViewController?.cancelInteractivePresentation()

        default:
            break
        }
    }

    public func detach() {
        embeddedViewController?.detachFromParent()
        embeddedViewController = nil
    }
}
