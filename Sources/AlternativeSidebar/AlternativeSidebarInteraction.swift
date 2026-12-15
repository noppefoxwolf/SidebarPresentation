import SidebarPresentation
import UIKit

@MainActor
final class AlternativeSidebarInteraction: NSObject, SidebarInteractionDelegate,
    AlternativeSidebarViewControllerDelegate
{
    private static let nativeSidebarWidth: CGFloat = 280

    private weak var containerViewController: AlternativeSidebarController?
    private weak var tabBarController: UITabBarController?
    private weak var presentedSidebarViewController: AlternativeSidebarViewController?
    private var traitChangeRegistration: (any UITraitChangeRegistration)?

    private(set) lazy var sidebarInteraction = SidebarInteraction(
        delegate: self,
        presentationStyle: .embedded
    )

    var isEnabled: Bool = true {
        didSet {
            syncInteractionEnabled()
        }
    }

    private(set) var isAvailable: Bool = false

    private var isEffectivelyEnabled: Bool {
        isEnabled && isAvailable
    }

    private var keepsPresentPanGestureEnabled: Bool {
        if #available(iOS 27.0, *) {
            return isEnabled
        }
        return isEffectivelyEnabled
    }

    var headerContentConfiguration: UIContentConfiguration? {
        didSet {
            presentedSidebarViewController?.headerContentConfiguration = headerContentConfiguration
        }
    }

    var footerContentConfiguration: UIContentConfiguration? {
        didSet {
            presentedSidebarViewController?.footerContentConfiguration = footerContentConfiguration
        }
    }

    var bottomBarView: UIView? {
        didSet {
            presentedSidebarViewController?.bottomBarView = bottomBarView
        }
    }

    var isHidden: Bool {
        get {
            !sidebarInteraction.isVisible
        }
        set {
            if newValue {
                sidebarInteraction.dismiss()
            } else {
                updateAvailability()
                sidebarInteraction.present()
            }
        }
    }

    init(containerViewController: AlternativeSidebarController) {
        self.containerViewController = containerViewController
        tabBarController = containerViewController.contentTabBarController
        super.init()

        sidebarInteraction.keepsPresentPanGestureEnabledHandler = { [weak self] in
            self?.keepsPresentPanGestureEnabled ?? false
        }
        sidebarInteraction.shouldBeginPresentPanGestureHandler = { [weak self] in
            self?.shouldBeginPresentPanGesture() ?? false
        }

        traitChangeRegistration = containerViewController.registerForTraitChanges(
            [UITraitHorizontalSizeClass.self],
            target: self,
            action: #selector(updateAvailability)
        )
        updateAvailability()
    }

    isolated deinit {
        if let traitChangeRegistration, let containerViewController {
            containerViewController.unregisterForTraitChanges(traitChangeRegistration)
        }
    }

    private func shouldBeginPresentPanGesture() -> Bool {
        updateAvailability()
        return isEffectivelyEnabled
    }

    private func syncInteractionEnabled() {
        sidebarInteraction.isEnabled = isEffectivelyEnabled
    }

    @objc
    func updateAvailability() {
        guard let tabBarController else {
            isAvailable = false
            syncInteractionEnabled()
            return
        }

        let isNativeSidebarAvailable: Bool
        let isNativeSidebarVisible: Bool
        if #available(iOS 27.0, *) {
            isNativeSidebarAvailable = tabBarController.sidebar.isAvailable
            isNativeSidebarVisible =
                isNativeSidebarAvailable && !tabBarController.sidebar.isHidden
        } else {
            isNativeSidebarAvailable =
                tabBarController.traitCollection.horizontalSizeClass != .compact
            isNativeSidebarVisible = isNativeSidebarAvailable
        }

        isAvailable = !isNativeSidebarAvailable
        syncInteractionEnabled()
        if isNativeSidebarVisible, !isHidden {
            sidebarInteraction.dismiss(animated: false)
        }
    }

    // MARK: - SidebarInteractionDelegate

    func sidebarInteraction(
        _ interaction: SidebarInteraction,
        widthForSidebar sidebarViewController: UIViewController
    ) -> CGFloat {
        Self.nativeSidebarWidth
    }

    func sidebarInteraction(
        _ interaction: SidebarInteraction,
        sidebarViewControllerFor viewController: UIViewController
    ) -> UIViewController? {
        makeSidebarViewController()
    }

    func viewController(for interaction: SidebarInteraction) -> UIViewController? {
        containerViewController
    }

    // MARK: - AlternativeSidebarViewControllerDelegate

    func alternativeSidebarViewController(
        _ viewController: AlternativeSidebarViewController,
        didSelect tab: UITab
    ) {
        didSelect(tab: tab)
    }

    private func makeSidebarViewController() -> UIViewController? {
        guard let tabBarController else { return nil }

        let viewController = AlternativeSidebarViewController(
            tabs: tabBarController.tabs,
            selectedTab: tabBarController.selectedTab,
            headerContentConfiguration: headerContentConfiguration,
            footerContentConfiguration: footerContentConfiguration,
            bottomBarView: bottomBarView
        )
        viewController.delegate = self
        viewController.onDismissRequested = { [weak self] in
            self?.sidebarInteraction.dismiss()
        }
        let navigationController = UINavigationController(rootViewController: viewController)
        presentedSidebarViewController = viewController
        return navigationController
    }

    private func didSelect(tab: UITab) {
        // Workaround: Thread 1: "Attempting to select a view controller that isn't a child! (null)"
        if let viewController = tab.viewController, viewController.parent == nil {
            tabBarController?.addChild(viewController)
        }

        tabBarController?.selectedTab = tab
        sidebarInteraction.dismiss()
    }
}
