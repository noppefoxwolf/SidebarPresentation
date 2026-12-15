import UIKit

@MainActor
final class SidebarEmbeddedViewController: UIViewController, UIGestureRecognizerDelegate {
    private enum PanTrackMode {
        case present
        case dismiss
    }

    private enum TransitionState {
        case idle(isVisible: Bool)
        case dragging(mode: PanTrackMode, session: SidebarPanSession)
        case animating(
            animator: UIViewPropertyAnimator,
            startProgress: CGFloat,
            startOverdrag: CGFloat,
            targetProgress: CGFloat
        )
    }

    let sidebarViewController: UIViewController
    let sidebarWidth: CGFloat

    var onStateChanged: (() -> Void)?
    var onDidDismiss: (() -> Void)?
    var canPresent: (() -> Bool)?

    private let dimmingView = DimmingView()
    private let dismissPanGesture = UIPanGestureRecognizer()
    private let motion: SidebarPresentationMotion
    private var state: TransitionState = .idle(isVisible: false)
    private var presentationProgress: CGFloat = 0
    private var presentationOverdrag: CGFloat = 0
    private var lastLayoutBounds: CGRect = .zero
    private var lastLeadingSafeAreaInset: CGFloat = 0

    var isVisible: Bool {
        switch state {
        case .idle(let isVisible):
            return isVisible
        case .dragging:
            return false
        case .animating(_, _, _, let targetProgress):
            return targetProgress > 0.5
        }
    }

    var isTransitioning: Bool {
        switch state {
        case .idle:
            return false
        case .dragging, .animating:
            return true
        }
    }

    var isTrackingPresentPan: Bool {
        if case .dragging(mode: .present, _) = state {
            return true
        }
        return false
    }

    var isDismissPanGestureEnabled: Bool {
        dismissPanGesture.isEnabled
    }

    var currentPresentationProgress: CGFloat {
        presentationProgress
    }

    private var activeAnimator: UIViewPropertyAnimator? {
        if case .animating(let animator, _, _, _) = state {
            return animator
        }
        return nil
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
        let previousVisible = isVisible
        let previousTransitioning = isTransitioning
        stopActiveAnimator()
        let session = SidebarPanSession(
            startProgress: presentationProgress,
            startOverdrag: presentationOverdrag,
            maxOverdrag: motion.presentationOverdrag
        )
        state = .dragging(mode: .present, session: session)
        view.isHidden = false
        view.isUserInteractionEnabled = true
        dismissPanGesture.isEnabled = false
        updateViewForProgress()
        if previousVisible != isVisible || previousTransitioning != isTransitioning {
            onStateChanged?()
        }
    }

    func updateInteractivePresentation(translation: CGFloat) {
        guard case .dragging(_, let session) = state else { return }
        let evaluated = session.evaluate(translation: translation, width: effectiveSidebarWidth)
        updateInteractivePresentation(evaluated.progress, overdrag: evaluated.overdrag)
    }

    func updateInteractivePresentation(_ progress: CGFloat, overdrag: CGFloat = 0) {
        presentationProgress = min(max(progress, 0), 1)
        presentationOverdrag = min(max(overdrag, 0), motion.presentationOverdrag)
        updateViewForProgress()
    }

    func finishInteractivePresentation(velocity: CGFloat = 0) {
        guard case .dragging(mode: .present, _) = state else { return }
        animate(to: 1, animated: true, interactiveVelocity: velocity)
    }

    func cancelInteractivePresentation() {
        guard case .dragging(mode: .present, _) = state else { return }
        animate(to: 0, animated: true)
    }

    func hide(animated: Bool) {
        animate(to: 0, animated: animated)
    }

    func detachFromParent() {
        stopActiveAnimator()
        state = .idle(isVisible: false)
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

        if case .animating(let animator, _, _, let target) = state, animator.isRunning {
            guard geometryChanged else { return }
            stopActiveAnimator(
                in: previousBounds,
                leadingSafeAreaInset: previousLeadingInset
            )
            animate(to: target, animated: true, forceRestart: true)
            return
        }

        updateViewForProgress()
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
            case .animating(let runningAnimator, _, _, let currentTarget) = state,
            runningAnimator.isRunning,
            abs(currentTarget - targetProgress) < 0.001
        {
            return
        }

        let previousVisible = isVisible
        let previousTransitioning = isTransitioning
        stopActiveAnimator()
        updateViewForProgress()

        let startProgress = presentationProgress
        let startOverdrag = presentationOverdrag
        let targetIsVisible = targetProgress > 0.5
        let progressDelta = abs(startProgress - targetProgress)
        if !animated || (progressDelta < 0.001 && abs(startOverdrag) < 0.001) {
            presentationProgress = targetProgress
            presentationOverdrag = 0
            state = .idle(isVisible: targetIsVisible)
            updateViewForProgress()
            updateInteractionState()
            if !targetIsVisible {
                onDidDismiss?()
            }
            if previousVisible != isVisible || previousTransitioning != isTransitioning {
                onStateChanged?()
            }
            return
        }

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
            guard let self, self.activeAnimator === animator else { return }
            self.presentationProgress = targetProgress
            self.presentationOverdrag = 0
            self.state = .idle(isVisible: targetIsVisible)
            self.updateViewForProgress()
            self.updateInteractionState()
            if !targetIsVisible {
                self.onDidDismiss?()
            }
            self.onStateChanged?()
        }

        state = .animating(
            animator: animator,
            startProgress: startProgress,
            startOverdrag: startOverdrag,
            targetProgress: targetProgress
        )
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
            let scaledDuration =
                SidebarPresentationMotion.animationDuration * TimeInterval(progressDelta)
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

    private func stopActiveAnimator(
        in referenceBounds: CGRect? = nil,
        leadingSafeAreaInset referenceLeadingInset: CGFloat? = nil
    ) {
        guard
            case .animating(
                let animator,
                let startProgress,
                let startOverdrag,
                let targetProgress
            ) = state
        else {
            return
        }

        if animator.isRunning {
            let bounds = referenceBounds ?? view.bounds
            let leadingInset = referenceLeadingInset ?? view.safeAreaInsets.left
            let referenceWidth =
                bounds.width > 0
                ? motion.sidebarWidth(in: bounds, leadingSafeAreaInset: leadingInset)
                : sidebarWidth
            let isOverdragOnlySettle =
                abs(startProgress - 1) < 0.001 && abs(targetProgress - 1) < 0.001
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
                    let fractionComplete = CGFloat(animator.fractionComplete)
                    presentationOverdrag = startOverdrag * (1 - fractionComplete)
                }
            } else if let presentationFrame = sidebarViewController.view.layer.presentation()?.frame
            {
                let captured = motion.progressAndOverdrag(
                    for: presentationFrame,
                    in: bounds,
                    leadingSafeAreaInset: leadingInset
                )
                presentationProgress = captured.progress
                presentationOverdrag = captured.overdrag
            } else {
                let fractionComplete = CGFloat(animator.fractionComplete)
                presentationProgress =
                    startProgress + (targetProgress - startProgress) * fractionComplete
                presentationOverdrag = startOverdrag * (1 - fractionComplete)
            }
            animator.stopAnimation(true)
            updateViewForProgress()
        }

        state = .idle(isVisible: presentationProgress > 0.5)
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
        let isInteractive = presentationProgress > 0.001 || activeAnimator != nil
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
            let previousTransitioning = isTransitioning
            stopActiveAnimator()
            let session = SidebarPanSession(
                startProgress: presentationProgress,
                startOverdrag: presentationOverdrag,
                maxOverdrag: motion.presentationOverdrag
            )
            state = .dragging(mode: .dismiss, session: session)
            updateViewForProgress()
            if previousTransitioning != isTransitioning {
                onStateChanged?()
            }

        case .changed:
            guard case .dragging(mode: .dismiss, _) = state else { return }
            updateInteractivePresentation(translation: translation)

        case .ended:
            guard case .dragging(mode: .dismiss, _) = state else { return }
            updateInteractivePresentation(translation: translation)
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
            guard case .dragging(mode: .dismiss, _) = state else { return }
            let shouldPresent =
                (canPresent?() ?? true)
                && presentationProgress >= SidebarPresentationMotion.completionThreshold
            animate(to: shouldPresent ? 1 : 0, animated: true)

        default:
            break
        }
    }
}
