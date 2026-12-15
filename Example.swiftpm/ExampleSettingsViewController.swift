import UIKit

@MainActor
enum ExamplePresentationMode: Int, CaseIterable {
    case embedded
    case modal

    var title: String {
        switch self {
        case .embedded:
            return "Embedded"
        case .modal:
            return "Modal"
        }
    }
}

@MainActor
final class ExampleSettings {
    static let shared = ExampleSettings()
    static let didChangeNotification = Notification.Name("ExampleSettingsDidChange")

    var isSidebarEnabled = true {
        didSet {
            guard oldValue != isSidebarEnabled else { return }
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    var presentationMode: ExamplePresentationMode = .embedded {
        didSet {
            guard oldValue != presentationMode else { return }
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    private init() {}
}

@MainActor
final class ExampleSettingsViewController: UIViewController {
    private let settings = ExampleSettings.shared
    private let sidebarEnabledSwitch = UISwitch()
    private let presentationModeControl = UISegmentedControl(
        items: ExamplePresentationMode.allCases.map(\.title)
    )
    private var settingsObserver: (any NSObjectProtocol)?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings"
        view.backgroundColor = .systemGroupedBackground

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "sidebar.left"),
            primaryAction: UIAction { [weak self] _ in
                (self?.tabBarController as? ExampleTabBarController)?.presentSidebar()
            }
        )

        sidebarEnabledSwitch.isOn = settings.isSidebarEnabled
        sidebarEnabledSwitch.accessibilityLabel = "Enable Sidebar"
        sidebarEnabledSwitch.addTarget(
            self,
            action: #selector(sidebarEnabledSwitchChanged),
            for: .valueChanged
        )

        presentationModeControl.selectedSegmentIndex = settings.presentationMode.rawValue
        presentationModeControl.accessibilityLabel = "Presentation Mode"
        presentationModeControl.addTarget(
            self,
            action: #selector(presentationModeChanged),
            for: .valueChanged
        )

        let sidebarEnabledRow = makeRow(
            title: "Enable Sidebar",
            detail: "Allow swiping from the edge to open the sidebar.",
            control: sidebarEnabledSwitch
        )
        let presentationModeRow = makeRow(
            title: "Presentation Mode",
            detail: "Switch between .embedded and .modal sidebar presentations.",
            control: presentationModeControl
        )

        let rows = UIStackView(arrangedSubviews: [sidebarEnabledRow, presentationModeRow])
        rows.axis = .vertical
        rows.spacing = 12

        view.addSubview(rows)
        rows.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            rows.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            rows.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            view.trailingAnchor.constraint(equalTo: rows.trailingAnchor, constant: 16),
        ])

        settingsObserver = NotificationCenter.default.addObserver(
            forName: ExampleSettings.didChangeNotification,
            object: settings,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncControls()
            }
        }
    }

    isolated deinit {
        if let settingsObserver {
            NotificationCenter.default.removeObserver(settingsObserver)
        }
    }

    private func syncControls() {
        sidebarEnabledSwitch.isOn = settings.isSidebarEnabled
        presentationModeControl.selectedSegmentIndex = settings.presentationMode.rawValue
    }

    private func makeRow(
        title: String,
        detail: String,
        control: UIView
    ) -> UIView {
        let titleLabel = UILabel()
        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.text = title

        let detailLabel = UILabel()
        detailLabel.font = .preferredFont(forTextStyle: .footnote)
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 0
        detailLabel.text = detail

        let labels = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
        labels.axis = .vertical
        labels.spacing = 4

        let row = UIStackView(arrangedSubviews: [labels, control])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 16
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 16,
            leading: 16,
            bottom: 16,
            trailing: 16
        )
        row.backgroundColor = .secondarySystemGroupedBackground
        row.layer.cornerRadius = 12
        return row
    }

    @objc
    private func sidebarEnabledSwitchChanged(_ sender: UISwitch) {
        settings.isSidebarEnabled = sender.isOn
        (tabBarController as? ExampleTabBarController)?.updateSidebarSettings()
    }

    @objc
    private func presentationModeChanged(_ sender: UISegmentedControl) {
        guard let mode = ExamplePresentationMode(rawValue: sender.selectedSegmentIndex) else {
            return
        }
        settings.presentationMode = mode
        (tabBarController as? ExampleTabBarController)?.updateSidebarSettings()
    }
}
