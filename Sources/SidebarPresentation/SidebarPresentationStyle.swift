import UIKit

public enum SidebarPresentationStyle: Sendable, Hashable {
    case modal
    case embedded
}

@MainActor
protocol SidebarPresentationDriver: AnyObject {
    var isVisible: Bool { get }
    var isTransitioning: Bool { get }
    var isTrackingPresentPan: Bool { get }
    func present(from interaction: SidebarInteraction, animated: Bool, isInteractive: Bool)
    func dismiss(from interaction: SidebarInteraction, animated: Bool)
    func handlePan(_ gesture: UIPanGestureRecognizer, in interaction: SidebarInteraction)
    func detach()
}

extension SidebarPresentationDriver {
    func sidebarWidth(
        for viewController: UIViewController,
        interaction: SidebarInteraction
    ) -> CGFloat {
        interaction.delegate?.sidebarInteraction(interaction, widthForSidebar: viewController)
            ?? SidebarPresentationMotion.defaultSidebarWidth
    }
}
