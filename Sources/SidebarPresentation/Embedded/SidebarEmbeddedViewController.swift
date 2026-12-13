import UIKit

@MainActor
final class SidebarEmbeddedViewController: UIViewController {
    let sidebarViewController: UIViewController
    let sidebarWidth: CGFloat

    var onVisibilityChanged: ((Bool) -> Void)?

    private let dimmingView = DimmingView()
    private let dismissPanGesture = UIPanGestureRecognizer()
    private let motion: SidebarPresentationMotion
    private var leadingSafeAreaAdjustment = SidebarLeadingSafeAreaAdjustment()
    private var presentationAnimator: UIViewPropertyAnimator?
    private var animationStartProgress: CGFloat = 0
    private var animationStartOverdrag: CGFloat = 0
    private var animationTargetProgress: CGFloat = 0
    private var presentationProgress: CGFloat = 0
    private var presentationOverdrag: CGFloat = 0

    private(set) var isVisible = false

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
        updateLeadingSafeAreaAdjustment()
        updateInteractionState()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        guard presentationAnimator?.isRunning != true else { return }
        updateViewForProgress()
        updateLeadingSafeAreaAdjustment()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard presentationAnimator?.isRunning != true else { return }
        updateViewForProgress()
        updateLeadingSafeAreaAdjustment()
    }

    func show(animated: Bool) {
        view.isUserInteractionEnabled = true
        animate(to: 1, animated: animated)
    }

    func beginInteractivePresentation() {
        stopPresentationAnimator()
        presentationProgress = 0
        presentationOverdrag = 0
        isVisible = false
        view.isUserInteractionEnabled = true
        dismissPanGesture.isEnabled = false
        updateViewForProgress()
        updateLeadingSafeAreaAdjustment()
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
        leadingSafeAreaAdjustment.reset(from: sidebarViewController)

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
        let progressDelta = abs(startProgress - targetProgress)
        if !animated || (progressDelta < 0.001 && abs(startOverdrag) < 0.001) {
            presentationProgress = targetProgress
            presentationOverdrag = 0
            isVisible = targetProgress > 0.5
            updateViewForProgress()
            updateLeadingSafeAreaAdjustment()
            updateInteractionState()
            onVisibilityChanged?(isVisible)
            return
        }

        animationStartProgress = startProgress
        animationStartOverdrag = startOverdrag
        animationTargetProgress = targetProgress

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
        animator.addCompletion { [weak self] _ in
            guard let self else { return }
            self.presentationProgress = targetProgress
            self.presentationOverdrag = 0
            self.isVisible = targetProgress > 0.5
            self.presentationAnimator = nil
            self.updateViewForProgress()
            self.updateLeadingSafeAreaAdjustment()
            self.updateInteractionState()
            self.onVisibilityChanged?(self.isVisible)
        }

        presentationAnimator = animator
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

        if targetProgress == 1, let interactiveVelocity {
            let remainingDistance = (1 - startProgress) * effectiveSidebarWidth - startOverdrag
            return motion.makePresentationSettleAnimator(
                remainingDistance: remainingDistance,
                velocity: interactiveVelocity,
                fallbackDuration: fallbackDuration
            )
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

    private func updateLeadingSafeAreaAdjustment() {
        guard isViewLoaded else { return }

        let restingMinX = view.bounds.minX - motion.presentationOverdrag
        let isAtRestingFrame =
            presentationProgress >= 0.999
            && abs(presentationOverdrag) < 0.001
            && abs(sidebarViewController.view.frame.minX - restingMinX) < 0.5
        leadingSafeAreaAdjustment.update(
            leadingBuffer: motion.presentationOverdrag,
            containerLeadingSafeAreaInset: view.safeAreaInsets.left,
            in: sidebarViewController,
            isAtRestingFrame: isAtRestingFrame
        )
    }

    private func updateInteractionState() {
        let isPresented = presentationProgress > 0.001
        view.isUserInteractionEnabled = isPresented
        dismissPanGesture.isEnabled = isVisible
        view.accessibilityViewIsModal = isVisible
    }

    @objc
    private func onDismissPan(_ gesture: UIPanGestureRecognizer) {
        let translation = gesture.translation(in: view).x
        let fractionCompleted = SidebarGestureMetrics.dismissalProgress(
            translation: translation,
            width: effectiveSidebarWidth
        )

        switch gesture.state {
        case .began:
            stopPresentationAnimator()
            presentationProgress = 1
            presentationOverdrag = 0
            updateViewForProgress()

        case .changed:
            updateInteractivePresentation(1 - fractionCompleted)

        case .ended:
            let velocity = gesture.velocity(in: view).x
            if SidebarGestureMetrics.shouldFinishDismissal(
                velocity: velocity,
                progress: fractionCompleted
            ) {
                animate(to: 0, animated: true)
            } else {
                animate(to: 1, animated: true)
            }

        case .cancelled, .failed:
            animate(to: 1, animated: true)

        default:
            break
        }
    }
}
