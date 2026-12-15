import UIKit

@MainActor
final class SidebarEmbeddedViewController: UIViewController {
    let sidebarViewController: UIViewController
    let sidebarWidth: CGFloat

    var onVisibilityChanged: ((Bool) -> Void)?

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

    private(set) var isVisible = false

    var currentPresentationProgress: CGFloat {
        presentationProgress
    }

    var isAnimatingToVisible: Bool {
        presentationAnimator?.isRunning == true && animationTargetProgress > 0.5
    }

    init(sidebarViewController: UIViewController, sidebarWidth: CGFloat) {
        self.sidebarViewController = sidebarViewController
        self.sidebarWidth = sidebarWidth
        motion = SidebarPresentationMotion(sidebarWidth: sidebarWidth)
        super.init(nibName: nil, bundle: nil)

        dismissPanGesture.addTarget(self, action: #selector(onDismissPan))
        sidebarViewController.traitOverrides.userInterfaceLevel = .elevated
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

        updateViewForProgress()
        updateInteractionState()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        guard presentationAnimator?.isRunning != true else { return }
        updateViewForProgress()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard presentationAnimator?.isRunning != true else { return }
        updateViewForProgress()
    }

    func show(animated: Bool) {
        view.isUserInteractionEnabled = true
        animate(to: 1, animated: animated)
    }

    func beginInteractivePresentation() {
        stopPresentationAnimator()
        panStartProgress = presentationProgress
        panStartOverdrag = presentationOverdrag
        view.isUserInteractionEnabled = true
        dismissPanGesture.isEnabled = false
        updateViewForProgress()
    }

    func updateInteractivePresentation(translation: CGFloat) {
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
        animate(to: 1, animated: true, interactiveVelocity: velocity)
    }

    func cancelInteractivePresentation() {
        animate(to: 0, animated: true)
    }

    func hide(animated: Bool) {
        animate(to: 0, animated: animated)
    }

    func detachFromParent() {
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
        interactiveVelocity: CGFloat? = nil
    ) {
        stopPresentationAnimator()
        updateViewForProgress()

        let targetProgress = min(max(targetProgress, 0), 1)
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
            onVisibilityChanged?(isVisible)
            return
        }

        animationStartProgress = startProgress
        animationStartOverdrag = startOverdrag
        animationTargetProgress = targetProgress
        if isVisible != targetIsVisible {
            isVisible = targetIsVisible
            onVisibilityChanged?(isVisible)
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
            guard let self, self.presentationAnimator === animator else { return }
            self.presentationProgress = targetProgress
            self.presentationOverdrag = 0
            self.isVisible = targetIsVisible
            self.presentationAnimator = nil
            self.updateViewForProgress()
            self.updateInteractionState()
            self.onVisibilityChanged?(self.isVisible)
        }

        presentationAnimator = animator
        updateInteractionState()
        animator.startAnimation()
    }

    private func makeAnimator(
        startProgress: CGFloat,
        targetProgress: CGFloat,
        startOverdrag: CGFloat,
        interactiveVelocity: CGFloat?
    ) -> UIViewPropertyAnimator {
        let fallbackDuration = abs(startProgress - targetProgress) < 0.001
            ? SidebarPresentationMotion.overdragSettleDuration(
                for: startOverdrag,
                maxOverdrag: motion.presentationOverdrag
            )
            : SidebarPresentationMotion.animationDuration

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

    private func stopPresentationAnimator() {
        guard let presentationAnimator else { return }

        if presentationAnimator.isRunning {
            if let presentationFrame = sidebarViewController.view.layer.presentation()?.frame {
                let state = motion.progressAndOverdrag(
                    for: presentationFrame,
                    in: view.bounds,
                    leadingSafeAreaInset: view.safeAreaInsets.left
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
        view.isUserInteractionEnabled = isInteractive
        dismissPanGesture.isEnabled = isInteractive
        view.accessibilityViewIsModal = isVisible
    }

    @objc
    private func onDismissPan(_ gesture: UIPanGestureRecognizer) {
        let translation = gesture.translation(in: view).x

        switch gesture.state {
        case .began:
            stopPresentationAnimator()
            panStartProgress = presentationProgress
            panStartOverdrag = presentationOverdrag
            updateViewForProgress()

        case .changed:
            updateInteractivePresentation(translation: translation)

        case .ended:
            updateInteractivePresentation(translation: translation)
            let velocity = gesture.velocity(in: view).x
            if SidebarGestureMetrics.shouldFinishDismissal(
                velocity: velocity,
                progress: 1 - presentationProgress
            ) {
                animate(to: 0, animated: true)
            } else {
                animate(to: 1, animated: true, interactiveVelocity: velocity)
            }

        case .cancelled, .failed:
            animate(to: presentationProgress >= 0.5 ? 1 : 0, animated: true)

        default:
            break
        }
    }
}
