import InteractiveContainerPanGestureRecognizer
import UIKit

@MainActor
public final class SidebarInteraction: NSObject, UIInteraction {
    public weak var delegate: (any SidebarInteractionDelegate)?

    public let presentationStyle: SidebarPresentationStyle

    public var isEnabled: Bool = true {
        didSet {
            updatePresentGestureState()
        }
    }

    public var isVisible: Bool {
        driver.isVisible
    }

    public var isTransitioning: Bool {
        driver.isTransitioning
    }

    public weak var view: UIView?

    package var keepsPresentPanGestureEnabledHandler: (() -> Bool)?
    package var shouldBeginPresentPanGestureHandler: (() -> Bool)?

    let presentPanGesture = InteractiveContainerPanGestureRecognizer()
    private let driver: any SidebarPresentationDriver

    public init(
        delegate: any SidebarInteractionDelegate,
        presentationStyle: SidebarPresentationStyle = .modal
    ) {
        self.delegate = delegate
        self.presentationStyle = presentationStyle
        switch presentationStyle {
        case .modal:
            driver = SidebarModalPresentation()
        case .embedded:
            driver = SidebarEmbeddedPresentation()
        }
        super.init()
        configure()
    }

    private func configure() {
        presentPanGesture.addTarget(self, action: #selector(onPan))
        presentPanGesture.shouldBeginHandler = { [weak self] in
            self?.shouldBeginPresentPanGesture() ?? false
        }
    }

    func shouldBeginPresentPanGesture() -> Bool {
        shouldBeginPresentPanGestureHandler?() ?? isEnabled
    }

    public func willMove(to view: UIView?) {
        self.view?.removeGestureRecognizer(presentPanGesture)
        if self.view != nil, self.view !== view {
            driver.detach()
            updatePresentGestureState()
        }
    }

    public func didMove(to view: UIView?) {
        self.view = view
        presentPanGesture.maximumNumberOfTouches = 1
        updatePresentGestureState()
        view?.addGestureRecognizer(presentPanGesture)
    }

    public func present(animated: Bool = true) {
        guard isEnabled else { return }
        driver.present(from: self, animated: animated, isInteractive: false)
    }

    public func dismiss(animated: Bool = true) {
        driver.dismiss(from: self, animated: animated)
    }

    @objc
    private func onPan(_ gesture: UIPanGestureRecognizer) {
        driver.handlePan(gesture, in: self)
    }

    package func updatePresentGestureState() {
        let keepsEnabled = keepsPresentPanGestureEnabledHandler?() ?? isEnabled
        presentPanGesture.isEnabled =
            keepsEnabled
            && (driver.isTrackingPresentPan
                || (!driver.isVisible && !driver.isTransitioning))
    }
}
