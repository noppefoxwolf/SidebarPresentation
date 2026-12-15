import UIKit

@MainActor
final class SidebarEmbeddedViewController: UIViewController, UIGestureRecognizerDelegate {
    private enum PanTrackMode {
        case none
        case present
        case dismiss
    }

    let sidebarViewController: UIViewController
    let sidebarWidth: CGFloat

    var onStateChanged: (() -> Void)?
    var canPresent: (() -> Bool)?

    private let dimmingView = DimmingView()
    private let dismissPanGesture = UIPanGestureRecognizer()
    private let motion: SidebarPresentationMotion
    private var presentationAnimator: UIViewPropertyAnimator?
    private var animationStartProgress: CGFloat = 0
    private var animationStartOverdrag: CGFloat = 0
    private var animationTargetProgress: CGFloat = 0
    private var panStartProgress: CGFloat = 0
    private var panStartOverdrag: CGFloat = 0
    private var presentationProgress: CGFloat = 0
    private var presentationOverdrag: CGFloat = 0
    private var panTrackMode: PanTrackMode = .none
    private var lastLayoutBounds: CGRect = .zero
    private var lastLeadingSafeAreaInset: CGFloat = 0

    private(set) var isVisible = false

    var isAnimating: Bool {
        presentationAnimator != nil
    }

    var isTransitioning: Bool {
        presentationAnimator != nil || panTrackMode != .none
    }

    var isTrackingPresentPan: Bool {
        panTrackMode == .present
    }

    var isDismissPanGestureEnabled: Bool {
        dismissPanGesture.isEnabled
    }

    var currentPresentationProgress: CGFloat {
        presentationProgress
    }

    init(sidebarViewController: UIViewController, sidebarWidth: CGFloat) {
        self.sidebarViewController = sidebarViewController
        self.sidebarWidth = sidebarWidth
        motion = SidebarPresentationMotion(sidebarWidth: sidebarWidth)
        super.init(nibName: nil, bundle: nil)

        dismissPanGesture.maximumNumberOfTouches = 1
        dismissPanGesture.delegate = self
        dismissPanGesture.addTarget(self, action: #selector(onDismissPan))
        traitOverrides.userInterfaceLevel = .elevated
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        dimmingView.alpha = 0
        dimmingView.addInteraction(
            TapActionInteraction { [weak self] in
                self?.hide(animated: true)
            }
        )

        addChild(sidebarViewController)
        view.addSubview(dimmingView)
        view.addSubview(sidebarViewController.view)
        view.addGestureRecognizer(dismissPanGesture)
        sidebarViewController.didMove(toParent: self)

        lastLayoutBounds = view.bounds
        lastLeadingSafeAreaInset = view.safeAreaInsets.left
        updateViewForProgress()
        updateInteractionState()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        handleLayoutGeometryChange()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        handleLayoutGeometryChange()
    }

    func show(animated: Bool) {
        view.isHidden = false
        view.isUserInteractionEnabled = true
        animate(to: 1, animated: animated)
    }

    func beginInteractivePresentation() {
        let wasTransitioning = isTransitioning
        stopPresentationAnimator()
        panTrackMode = .present
        panStartProgress = presentationProgress
        panStartOverdrag = presentationOverdrag
        view.isHidden = false
        view.isUserInteractionEnabled = true
        dismissPanGesture.isEnabled = false
        updateViewForProgress()
        if wasTransitioning != isTransitioning {
            onStateChanged?()
        }
    }

    func updateInteractivePresentation(translation: CGFloat) {
        guard panTrackMode != .none else { return }
        let width = effectiveSidebarWidth
        let effectiveTranslation = panStartTranslation(for: width) + translation
        let progress = SidebarGestureMetrics.presentationProgress(
            translation: effectiveTranslation,
            width: width
        )
        let overdrag = SidebarGestureMetrics.presentationOverdrag(
            translation: effectiveTranslation,
            width: width
        )
        updateInteractivePresentation(progress, overdrag: overdrag)
    }

    func updateInteractivePresentation(_ progress: CGFloat, overdrag: CGFloat = 0) {
        presentationProgress = min(max(progress, 0), 1)
        presentationOverdrag = min(max(overdrag, 0), motion.presentationOverdrag)
        updateViewForProgress()
    }

    func finishInteractivePresentation(velocity: CGFloat = 0) {
        guard panTrackMode == .present else { return }
        panTrackMode = .none
        animate(to: 1, animated: true, interactiveVelocity: velocity)
    }

    func cancelInteractivePresentation() {
        guard panTrackMode == .present else { return }
        panTrackMode = .none
        animate(to: 0, animated: true)
    }

    func hide(animated: Bool) {
        animate(to: 0, animated: animated)
    }

    func detachFromParent() {
        panTrackMode = .none
        stopPresentationAnimator()
        sidebarViewController.view.transform = .identity

        sidebarViewController.willMove(toParent: nil)
        sidebarViewController.view.removeFromSuperview()
        sidebarViewController.removeFromParent()

        willMove(toParent: nil)
        view.removeFromSuperview()
        removeFromParent()
    }

    var effectiveSidebarWidth: CGFloat {
        guard isViewLoaded, view.bounds.width > 0 else { return sidebarWidth }
        return motion.sidebarWidth(
            in: view.bounds,
            leadingSafeAreaInset: view.safeAreaInsets.left
        )
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === dismissPanGesture, let gestureView = dismissPanGesture.view else {
            return true
        }
        return SidebarGestureMetrics.shouldBeginDismissPan(
            velocity: dismissPanGesture.velocity(in: gestureView)
        )
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === dismissPanGesture else { return false }
        return SidebarGestureMetrics.isActiveNavigationPopGesture(
            otherGestureRecognizer,
            within: sidebarViewController.view
        )
    }

    private func handleLayoutGeometryChange() {
        guard isViewLoaded else { return }
        let previousBounds = lastLayoutBounds
        let previousLeadingInset = lastLeadingSafeAreaInset
        let currentBounds = view.bounds
        let currentLeadingInset = view.safeAreaInsets.left
        let geometryChanged =
            currentBounds != previousBounds || currentLeadingInset != previousLeadingInset
        lastLayoutBounds = currentBounds
        lastLeadingSafeAreaInset = currentLeadingInset

        if presentationAnimator?.isRunning == true {
            guard geometryChanged else { return }
            let target = animationTargetProgress
            stopPresentationAnimator(
                in: previousBounds,
                leadingSafeAreaInset: previousLeadingInset
            )
            animate(to: target, animated: true, forceRestart: true)
            return
        }

        updateViewForProgress()
    }

    private func panStartTranslation(for width: CGFloat) -> CGFloat {
        panStartProgress * width
            + SidebarGestureMetrics.presentationExcess(
                forOverdrag: panStartOverdrag,
                maxOverdrag: motion.presentationOverdrag
            )
    }

    private func animate(
        to targetProgress: CGFloat,
        animated: Bool,
        interactiveVelocity: CGFloat? = nil,
        forceRestart: Bool = false
    ) {
        let targetProgress = min(max(targetProgress, 0), 1)
        if !forceRestart,
            animated,
            interactiveVelocity == nil,
            presentationAnimator?.isRunning == true,
            abs(animationTargetProgress - targetProgress) < 0.001
        {
            return
        }

        let previousVisible = isVisible
        let previousTransitioning = isTransitioning
        panTrackMode = .none
        stopPresentationAnimator()
        updateViewForProgress()

        let startProgress = presentationProgress
        let startOverdrag = presentationOverdrag
        let targetIsVisible = targetProgress > 0.5
        let progressDelta = abs(startProgress - targetProgress)
        if !animated || (progressDelta < 0.001 && abs(startOverdrag) < 0.001) {
            presentationProgress = targetProgress
            presentationOverdrag = 0
            isVisible = targetIsVisible
            updateViewForProgress()
            updateInteractionState()
            if previousVisible != isVisible || previousTransitioning != isTransitioning {
                onStateChanged?()
            }
            return
        }

        animationStartProgress = startProgress
        animationStartOverdrag = startOverdrag
        animationTargetProgress = targetProgress
        isVisible = targetIsVisible

        let animator = makeAnimator(
            startProgress: startProgress,
            targetProgress: targetProgress,
            startOverdrag: startOverdrag,
            interactiveVelocity: interactiveVelocity
        )
        animator.addAnimations { [weak self] in
            guard let self else { return }
            self.presentationProgress = targetProgress
            self.presentationOverdrag = 0
            self.updateViewForProgress()
        }
        animator.addCompletion { [weak self, weak animator] _ in
            guard let self, self.presentationAnimator === animator else { return }
            self.presentationProgress = targetProgress
            self.presentationOverdrag = 0
            self.isVisible = targetIsVisible
            self.presentationAnimator = nil
            self.updateViewForProgress()
            self.updateInteractionState()
            self.onStateChanged?()
        }

        presentationAnimator = animator
        updateInteractionState()
        if previousVisible != isVisible || previousTransitioning != isTransitioning {
            onStateChanged?()
        }
        animator.startAnimation()
    }

    private func makeAnimator(
        startProgress: CGFloat,
        targetProgress: CGFloat,
        startOverdrag: CGFloat,
        interactiveVelocity: CGFloat?
    ) -> UIViewPropertyAnimator {
        let progressDelta = abs(startProgress - targetProgress)
        let fallbackDuration: TimeInterval
        if progressDelta < 0.001 {
            fallbackDuration = SidebarPresentationMotion.overdragSettleDuration(
                for: startOverdrag,
                maxOverdrag: motion.presentationOverdrag
            )
        } else {
            let scaledDuration = SidebarPresentationMotion.animationDuration * TimeInterval(progressDelta)
            fallbackDuration = max(scaledDuration, 0.12)
        }

        if targetProgress == 1 {
            if startOverdrag > 0 {
                return motion.makeOverdragSettleAnimator(
                    overdrag: startOverdrag,
                    fallbackDuration: fallbackDuration
                )
            }
            if let interactiveVelocity {
                let remainingDistance = (1 - startProgress) * effectiveSidebarWidth
                return motion.makeSlideSettleAnimator(
                    remainingDistance: remainingDistance,
                    velocity: interactiveVelocity,
                    fallbackDuration: fallbackDuration
                )
            }
        }

        return UIViewPropertyAnimator(
            duration: fallbackDuration,
            curve: SidebarPresentationMotion.animationCurve
        )
    }

    private func stopPresentationAnimator(
        in referenceBounds: CGRect? = nil,
        leadingSafeAreaInset referenceLeadingInset: CGFloat? = nil
    ) {
        guard let presentationAnimator else { return }

        if presentationAnimator.isRunning {
            let bounds = referenceBounds ?? view.bounds
            let leadingInset = referenceLeadingInset ?? view.safeAreaInsets.left
            let referenceWidth =
                bounds.width > 0
                ? motion.sidebarWidth(in: bounds, leadingSafeAreaInset: leadingInset)
                : sidebarWidth
            let isOverdragOnlySettle =
                abs(animationStartProgress - 1) < 0.001
                && abs(animationTargetProgress - 1) < 0.001
            if isOverdragOnlySettle {
                presentationProgress = 1
                if let presentationTransform = sidebarViewController.view.layer.presentation()?
                    .affineTransform()
                {
                    presentationOverdrag = motion.overdrag(
                        for: presentationTransform,
                        width: referenceWidth
                    )
                } else {
                    let fractionComplete = CGFloat(presentationAnimator.fractionComplete)
                    presentationOverdrag = animationStartOverdrag * (1 - fractionComplete)
                }
            } else if let presentationFrame = sidebarViewController.view.layer.presentation()?.frame
            {
                let state = motion.progressAndOverdrag(
                    for: presentationFrame,
                    in: bounds,
                    leadingSafeAreaInset: leadingInset
                )
                presentationProgress = state.progress
                presentationOverdrag = state.overdrag
            } else {
                let fractionComplete = CGFloat(presentationAnimator.fractionComplete)
                presentationProgress = animationStartProgress
                    + (animationTargetProgress - animationStartProgress) * fractionComplete
                presentationOverdrag = animationStartOverdrag * (1 - fractionComplete)
            }
            presentationAnimator.stopAnimation(true)
            updateViewForProgress()
        }

        self.presentationAnimator = nil
    }

    private func updateViewForProgress() {
        guard isViewLoaded else { return }

        motion.apply(
            progress: presentationProgress,
            overdrag: presentationOverdrag,
            sidebarView: sidebarViewController.view,
            dimmingView: dimmingView,
            in: view.bounds,
            leadingSafeAreaInset: view.safeAreaInsets.left
        )
    }

    private func updateInteractionState() {
        let isInteractive = presentationProgress > 0.001 || presentationAnimator != nil
        view.isHidden = !isInteractive
        view.isUserInteractionEnabled = isInteractive
        dismissPanGesture.isEnabled = isInteractive
        view.accessibilityViewIsModal = isVisible
    }

    @objc
    private func onDismissPan(_ gesture: UIPanGestureRecognizer) {
        let translation = gesture.translation(in: view).x

        switch gesture.state {
        case .began:
            let wasTransitioning = isTransitioning
            stopPresentationAnimator()
            panTrackMode = .dismiss
            panStartProgress = presentationProgress
            panStartOverdrag = presentationOverdrag
            updateViewForProgress()
            if wasTransitioning != isTransitioning {
                onStateChanged?()
            }

        case .changed:
            guard panTrackMode == .dismiss else { return }
            updateInteractivePresentation(translation: translation)

        case .ended:
            guard panTrackMode == .dismiss else { return }
            updateInteractivePresentation(translation: translation)
            panTrackMode = .none
            let velocity = gesture.velocity(in: view).x
            let shouldPresent =
                (canPresent?() ?? true)
                && SidebarGestureMetrics.shouldPresent(
                    velocity: velocity,
                    progress: presentationProgress
                )
            if shouldPresent {
                animate(to: 1, animated: true, interactiveVelocity: velocity)
            } else {
                animate(to: 0, animated: true)
            }

        case .cancelled, .failed:
            guard panTrackMode == .dismiss else { return }
            panTrackMode = .none
            let shouldPresent =
                (canPresent?() ?? true)
                && presentationProgress >= SidebarPresentationMotion.completionThreshold
            animate(to: shouldPresent ? 1 : 0, animated: true)

        default:
            break
        }
    }
}
