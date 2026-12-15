import Testing
import UIKit

@testable import AlternativeSidebar
@testable import SidebarPresentation

@MainActor
struct AlternativeSidebarTests {
    @Test("AlternativeSidebarController installs composed SidebarInteraction and keeps isEnabled separate from isAvailable")
    func composedInteractionAndAvailability() {
        let tabBarController = UITabBarController()
        let container = AlternativeSidebarController(tabBarController: tabBarController)
        container.traitOverrides.horizontalSizeClass = .compact
        container.loadViewIfNeeded()

        #expect(container.view.interactions.contains { $0 is SidebarInteraction })
        #expect(container.alternativeSidebar.isEnabled == true)
        #expect(container.alternativeSidebar.isHidden == true)

        container.alternativeSidebar.isEnabled = false
        #expect(container.alternativeSidebar.isEnabled == false)
        #expect(container.alternativeSidebar.interaction.sidebarInteraction.isEnabled == false)

        container.alternativeSidebar.isEnabled = true
        #expect(container.alternativeSidebar.isEnabled == true)
    }

    @Test("PreferredSidebar supports nonmutating isHidden updates on get-only property")
    func preferredSidebarNonmutatingSetter() {
        let tabBarController = UITabBarController()
        let container = AlternativeSidebarController(tabBarController: tabBarController)
        container.loadViewIfNeeded()

        #expect(container.preferredSidebar.isHidden == true)
        container.preferredSidebar.isHidden = true
        #expect(tabBarController.preferredSidebar.isHidden == true)
    }
}
