import AlternativeSidebar
import SidebarPresentation
import UIKit

@MainActor
final class ExampleTabBarController: UITabBarController, SidebarInteractionDelegate {
    private lazy var modalSidebarInteraction = SidebarInteraction(
        delegate: self,
        presentationStyle: .modal
    )

    override func viewDidLoad() {
        super.viewDidLoad()

        mode = .tabSidebar
        view.addInteraction(modalSidebarInteraction)

        let plainViewController = UINavigationController(
            rootViewController: PlainViewController()
        )

        let scrollViewController = UINavigationController(
            rootViewController: ScrollViewController()
        )

        let pageViewController = UINavigationController(
            rootViewController: PageViewController()
        )

        let splitViewController = ExampleSplitViewController()

        let nestedCollectionViewController = UINavigationController(
            rootViewController: NestedCollectionViewController()
        )

        let settingsViewController = UINavigationController(
            rootViewController: ExampleSettingsViewController()
        )

        tabs = [
            makeTab(
                title: "View",
                imageName: "rectangle",
                identifier: "view",
                viewController: plainViewController
            ),
            makeTab(
                title: "Scroll",
                imageName: "rectangle.split.3x1",
                identifier: "scroll",
                viewController: scrollViewController
            ),
            makeTab(
                title: "Pages",
                imageName: "square.stack.3d.forward.dottedline",
                identifier: "pages",
                viewController: pageViewController
            ),
            makeTab(
                title: "Split",
                imageName: "rectangle.split.2x1",
                identifier: "split",
                viewController: splitViewController
            ),
            makeTab(
                title: "Nested",
                imageName: "rectangle.stack",
                identifier: "nested",
                viewController: nestedCollectionViewController
            ),
        ] + makeDummyTabs() + [
            makeTab(
                title: "Settings",
                imageName: "gearshape",
                identifier: "settings",
                viewController: settingsViewController
            ),
        ]
    }

    private func makeDummyTabs() -> [UITab] {
        let symbols = [
            "tray",
            "star",
            "bookmark",
            "clock",
            "bell",
            "person",
            "folder",
            "tag",
            "paperplane",
            "ellipsis",
        ]

        return symbols.enumerated().map { index, symbol in
            let number = index + 1
            let title = "Sample \(number)"
            let viewController = UINavigationController(
                rootViewController: DummyTabViewController(title: title)
            )

            return makeTab(
                title: title,
                imageName: symbol,
                identifier: "sample-\(number)",
                viewController: viewController
            )
        }
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        configureSidebar()
    }

    private func makeTab(
        title: String,
        imageName: String,
        identifier: String,
        viewController: UIViewController
    ) -> UITab {
        UITab(
            title: title,
            image: UIImage(systemName: imageName),
            identifier: identifier
        ) { _ in
            viewController
        }
    }

    func presentSidebar() {
        updateSidebarSettings()
        switch ExampleSettings.shared.presentationMode {
        case .embedded:
            preferredSidebar.isHidden.toggle()
        case .modal:
            if modalSidebarInteraction.isVisible {
                modalSidebarInteraction.dismiss()
            } else {
                modalSidebarInteraction.present()
            }
        }
    }

    func updateSidebarSettings() {
        let isEnabled = ExampleSettings.shared.isSidebarEnabled
        let mode = ExampleSettings.shared.presentationMode

        alternativeSidebar?.isEnabled = isEnabled && mode == .embedded
        modalSidebarInteraction.isEnabled = isEnabled && mode == .modal

        if mode == .embedded {
            modalSidebarInteraction.dismiss(animated: false)
        } else if let alternativeSidebar, !alternativeSidebar.isHidden {
            alternativeSidebar.isHidden = true
        }
    }

    var sidebarHeaderConfiguration: UIContentConfiguration {
        var configuration = UIListContentConfiguration.header()
        configuration.text = "SidebarSample"
        configuration.secondaryText = "SidebarPresentation"
        configuration.image = UIImage(systemName: "sidebar.left")
        configuration.imageProperties.tintColor = UIColor.systemBlue
        return configuration
    }

    var sidebarFooterConfiguration: UIContentConfiguration {
        var configuration = UIListContentConfiguration.footer()
        configuration.text = "Swipe left to close"
        return configuration
    }

    // workaround: UITabBarControllerはinitの時点でviewDidLoadを行うので、parentが不在になるためviewIsAppearingで呼ぶこと
    private func configureSidebar() {
        sidebar.headerContentConfiguration = sidebarHeaderConfiguration
        sidebar.footerContentConfiguration = sidebarFooterConfiguration
        sidebar.bottomBarView = ExampleSidebarBottomView()

        alternativeSidebar?.headerContentConfiguration = sidebarHeaderConfiguration
        alternativeSidebar?.footerContentConfiguration = sidebarFooterConfiguration
        alternativeSidebar?.bottomBarView = ExampleSidebarBottomView()
        updateSidebarSettings()
    }

    func viewController(for interaction: SidebarInteraction) -> UIViewController? {
        self
    }

    func sidebarInteraction(
        _ interaction: SidebarInteraction,
        widthForSidebar sidebarViewController: UIViewController
    ) -> CGFloat {
        280
    }

    func sidebarInteraction(
        _ interaction: SidebarInteraction,
        sidebarViewControllerFor viewController: UIViewController
    ) -> UIViewController? {
        let sidebar = ExampleModalSidebarViewController(
            tabs: tabs,
            selectedTab: selectedTab,
            onSelectTab: { [weak self] tab in
                self?.selectedTab = tab
                self?.modalSidebarInteraction.dismiss()
            },
            onDismiss: { [weak self] in
                self?.modalSidebarInteraction.dismiss()
            }
        )
        return UINavigationController(rootViewController: sidebar)
    }
}

@MainActor
private final class ExampleModalSidebarViewController: UITableViewController {
    private let tabs: [UITab]
    private let selectedTabIdentifier: String?
    private let onSelectTab: @MainActor (UITab) -> Void
    private let onDismiss: @MainActor () -> Void

    init(
        tabs: [UITab],
        selectedTab: UITab?,
        onSelectTab: @escaping @MainActor (UITab) -> Void,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self.tabs = tabs
        selectedTabIdentifier = selectedTab?.identifier
        self.onSelectTab = onSelectTab
        self.onDismiss = onDismiss
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    #if canImport(UIKit, _version: 9127.0.85)
    @available(iOS 27.1, *)
    override var preferredVerticalBarBehavior: UIVerticalBarBehavior {
        .disabled
    }
    #endif

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Modal Sidebar"
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .close,
            primaryAction: UIAction { [weak self] _ in
                self?.onDismiss()
            }
        )
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "TabCell")
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        tabs.count
    }

    override func tableView(
        _ tableView: UITableView,
        cellForRowAt indexPath: IndexPath
    ) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "TabCell", for: indexPath)
        let tab = tabs[indexPath.row]
        var content = cell.defaultContentConfiguration()
        content.text = tab.title
        content.image = tab.image
        cell.contentConfiguration = content
        cell.accessoryType = tab.identifier == selectedTabIdentifier ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        onSelectTab(tabs[indexPath.row])
    }
}
