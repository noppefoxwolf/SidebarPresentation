import Testing
import UIKit

@testable import SidebarPresentation

@MainActor
struct SidebarPresentationMotionTests {
    @Test("Presentation progress is clamped to the sidebar width")
    func presentationProgress() {
        #expect(
            SidebarGestureMetrics.presentationProgress(
                translation: 160,
                width: 320
            ) == 0.5
        )
        #expect(
            SidebarGestureMetrics.presentationProgress(
                translation: -20,
                width: 320
            ) == 0
        )
        #expect(
            SidebarGestureMetrics.presentationProgress(
                translation: 640,
                width: 320
            ) == 1
        )
    }

    @Test("Presentation overdrag applies rubber-banding up to 20pt beyond sidebar width")
    func presentationOverdrag() {
        #expect(
            SidebarGestureMetrics.presentationOverdrag(
                translation: 320,
                width: 320
            ) == 0
        )
        #expect(
            SidebarGestureMetrics.presentationOverdrag(
                translation: 340,
                width: 320
            ) == 10
        )

        let largeDrag = SidebarGestureMetrics.presentationOverdrag(
            translation: 1000,
            width: 320
        )
        #expect(largeDrag > 15)
        #expect(largeDrag < SidebarPresentationMotion.maxPresentationOverdrag)
    }

    @Test("Presentation excess inverts rubber-band overdrag and clamps boundary values")
    func presentationExcess() {
        #expect(SidebarGestureMetrics.presentationExcess(forOverdrag: -5) == 0)
        #expect(SidebarGestureMetrics.presentationExcess(forOverdrag: 0) == 0)
        #expect(SidebarGestureMetrics.presentationExcess(forOverdrag: 10, maxOverdrag: 0) == 0)
        #expect(SidebarGestureMetrics.presentationExcess(forOverdrag: 10) == 20)

        let excess = SidebarGestureMetrics.presentationExcess(forOverdrag: 10)
        let roundTrip = SidebarGestureMetrics.presentationOverdrag(
            translation: 320 + excess,
            width: 320
        )
        #expect(abs(roundTrip - 10) < 0.0001)

        let nearMaxExcess = SidebarGestureMetrics.presentationExcess(
            forOverdrag: 19.999,
            maxOverdrag: 20
        )
        #expect(nearMaxExcess == 200)
        #expect(
            SidebarGestureMetrics.presentationExcess(forOverdrag: 25, maxOverdrag: 20) == 200
        )
    }

    @Test("Pan session evaluates progress and overdrag relative to captured start state")
    func panSessionEvaluation() {
        let midSession = SidebarPanSession(startProgress: 0.5)
        let forward = midSession.evaluate(translation: 160, width: 320)
        #expect(forward.progress == 1)
        #expect(forward.overdrag == 0)

        let backward = midSession.evaluate(translation: -80, width: 320)
        #expect(abs(backward.progress - 0.25) < 0.0001)
        #expect(backward.overdrag == 0)

        let overdragSession = SidebarPanSession(startProgress: 1, startOverdrag: 10)
        let zeroDelta = overdragSession.evaluate(translation: 0, width: 320)
        #expect(zeroDelta.progress == 1)
        #expect(abs(zeroDelta.overdrag - 10) < 0.0001)

        let released = overdragSession.evaluate(translation: -20, width: 320)
        #expect(released.progress == 1)
        #expect(abs(released.overdrag) < 0.0001)
    }

    @Test("Bidirectional flick decisions prioritize flick velocity over position")
    func bidirectionalFlickDecision() {
        #expect(SidebarGestureMetrics.shouldPresent(velocity: 400, progress: 0.1) == true)
        #expect(SidebarGestureMetrics.shouldPresent(velocity: -400, progress: 0.9) == false)
        #expect(SidebarGestureMetrics.shouldPresent(velocity: 20, progress: 0.4) == false)
        #expect(SidebarGestureMetrics.shouldPresent(velocity: -20, progress: 0.6) == true)
    }

    @Test("Embedded sidebar supports interrupting presentation and dismissal")
    func embeddedInterruptibleTransitions() {
        let sidebar = UIViewController()
        let embedded = SidebarEmbeddedViewController(
            sidebarViewController: sidebar,
            sidebarWidth: 320
        )
        embedded.view.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
        embedded.view.layoutIfNeeded()

        #expect(embedded.isVisible == false)
        #expect(embedded.isTransitioning == false)
        #expect(embedded.isDismissPanGestureEnabled == false)
        #expect(embedded.view.isHidden == true)
        #expect(embedded.traitOverrides.userInterfaceLevel == .elevated)

        embedded.show(animated: true)
        #expect(embedded.isVisible == true)
        #expect(embedded.isTransitioning == true)
        #expect(embedded.isDismissPanGestureEnabled == true)
        #expect(embedded.view.isHidden == false)

        embedded.hide(animated: true)
        #expect(embedded.isVisible == false)
        #expect(embedded.isTransitioning == true)
        #expect(embedded.isDismissPanGestureEnabled == true)

        embedded.show(animated: true)
        #expect(embedded.isVisible == true)
        #expect(embedded.isTransitioning == true)

        embedded.hide(animated: false)
        #expect(embedded.isVisible == false)
        #expect(embedded.isTransitioning == false)
        #expect(embedded.isDismissPanGestureEnabled == false)
        #expect(embedded.view.isHidden == true)
    }

    @Test("Dismiss pan begins only for predominantly horizontal velocities")
    func dismissPanHorizontalPriority() {
        #expect(SidebarGestureMetrics.shouldBeginDismissPan(velocity: CGPoint(x: -200, y: 40)))
        #expect(SidebarGestureMetrics.shouldBeginDismissPan(velocity: CGPoint(x: 200, y: -40)))
        #expect(!SidebarGestureMetrics.shouldBeginDismissPan(velocity: CGPoint(x: 40, y: 200)))
        #expect(!SidebarGestureMetrics.shouldBeginDismissPan(velocity: CGPoint(x: 100, y: 100)))
    }

    @Test("Embedded SidebarInteraction detaches on view change and on dismissal")
    func embeddedSidebarInteractionLifecycle() {
        final class SpyDelegate: NSObject, SidebarInteractionDelegate {
            let host = UIViewController()
            var createdSidebarCount = 0

            func sidebarInteraction(
                _ interaction: SidebarInteraction,
                sidebarViewControllerFor viewController: UIViewController
            ) -> UIViewController? {
                createdSidebarCount += 1
                return UIViewController()
            }

            func viewController(for interaction: SidebarInteraction) -> UIViewController? {
                host
            }
        }

        let delegate = SpyDelegate()
        delegate.host.view.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
        let interaction = SidebarInteraction(delegate: delegate, presentationStyle: .embedded)

        delegate.host.view.addInteraction(interaction)
        interaction.present(animated: false)
        #expect(interaction.isVisible == true)
        #expect(delegate.host.children.count == 1)
        #expect(delegate.createdSidebarCount == 1)

        interaction.dismiss(animated: false)
        #expect(interaction.isVisible == false)
        #expect(delegate.host.children.isEmpty)

        interaction.present(animated: false)
        #expect(interaction.isVisible == true)
        #expect(delegate.host.children.count == 1)
        #expect(delegate.createdSidebarCount == 2)

        let otherView = UIView()
        otherView.addInteraction(interaction)
        #expect(interaction.isVisible == false)
        #expect(delegate.host.children.isEmpty)

        otherView.removeInteraction(interaction)
        #expect(interaction.view == nil)
    }

    @Test("Embedded programmatic hide cancels active interactive pan updates")
    func embeddedPanCancelledByProgrammaticHide() {
        let sidebar = UIViewController()
        let embedded = SidebarEmbeddedViewController(
            sidebarViewController: sidebar,
            sidebarWidth: 320
        )
        embedded.view.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
        embedded.view.layoutIfNeeded()

        embedded.beginInteractivePresentation()
        #expect(embedded.isTransitioning == true)
        #expect(embedded.isTrackingPresentPan == true)
        embedded.updateInteractivePresentation(translation: 160)
        #expect(abs(embedded.currentPresentationProgress - 0.5) < 0.001)

        embedded.hide(animated: false)
        #expect(embedded.currentPresentationProgress == 0)

        embedded.updateInteractivePresentation(translation: 240)
        #expect(embedded.currentPresentationProgress == 0)
    }

    @Test("Overdrag settle duration scales smoothly up to max overdrag")
    func overdragSettleDuration() {
        #expect(SidebarPresentationMotion.overdragSettleDuration(for: 0) == 0)

        let smallDuration = SidebarPresentationMotion.overdragSettleDuration(for: 2)
        let fullDuration = SidebarPresentationMotion.overdragSettleDuration(for: 20)
        #expect(smallDuration > 0)
        #expect(smallDuration < fullDuration)
        #expect(fullDuration <= SidebarPresentationMotion.animationDuration)
    }

    @Test("Slide spring timing parameters validate remaining distance and velocity")
    func slideSpringTimingParameters() {
        #expect(
            SidebarPresentationMotion.slideSpringTimingParameters(
                remainingDistance: 160,
                velocity: 800
            ) != nil
        )
        #expect(
            SidebarPresentationMotion.slideSpringTimingParameters(
                remainingDistance: 160,
                velocity: -200
            ) != nil
        )
        #expect(
            SidebarPresentationMotion.slideSpringTimingParameters(
                remainingDistance: 0.5,
                velocity: 800
            ) == nil
        )
        #expect(
            SidebarPresentationMotion.slideSpringTimingParameters(
                remainingDistance: 160,
                velocity: .nan
            ) == nil
        )
        #expect(
            SidebarPresentationMotion.slideSpringTimingParameters(
                remainingDistance: 160,
                velocity: .infinity
            ) == nil
        )
    }

    @Test("Overdrag settle spring timing parameters validate overdrag magnitude")
    func overdragSettleSpringTimingParameters() {
        #expect(
            SidebarPresentationMotion.overdragSettleSpringTimingParameters(overdrag: 10) != nil
        )
        #expect(
            SidebarPresentationMotion.overdragSettleSpringTimingParameters(overdrag: 0.5) == nil
        )
        #expect(
            SidebarPresentationMotion.overdragSettleSpringTimingParameters(overdrag: .nan) == nil
        )
        #expect(
            SidebarPresentationMotion.overdragSettleSpringTimingParameters(overdrag: .infinity)
                == nil
        )
    }

    @Test("Sidebar frame aligns directly to container edge without leading overdrag buffer")
    func sidebarFrame() {
        let motion = SidebarPresentationMotion(sidebarWidth: 320)
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)

        #expect(
            motion.sidebarFrame(progress: 0, in: bounds)
                == CGRect(x: -320, y: 0, width: 320, height: 600)
        )
        #expect(
            motion.sidebarFrame(progress: 1, in: bounds)
                == CGRect(x: 0, y: 0, width: 320, height: 600)
        )

        let narrowBounds = CGRect(x: 0, y: 0, width: 200, height: 600)
        #expect(
            motion.sidebarFrame(progress: 1, in: narrowBounds)
                == CGRect(x: 0, y: 0, width: 200, height: 600)
        )
        #expect(motion.sidebarWidth(in: CGRect(x: 0, y: 0, width: -50, height: 600)) == 0)

        let midState = motion.progressAndOverdrag(
            for: CGRect(x: -160, y: 0, width: 320, height: 600),
            in: bounds
        )
        #expect(midState.progress == 0.5)
        #expect(midState.overdrag == 0)

        let overdragState = motion.progressAndOverdrag(
            for: CGRect(x: 0, y: 0, width: 332, height: 600),
            in: bounds
        )
        #expect(overdragState.progress == 1)
        #expect(overdragState.overdrag == 12)
    }

    @Test("Overdrag transform stretches horizontally from the leading edge up to max overdrag")
    func overdragTransform() {
        let motion = SidebarPresentationMotion(sidebarWidth: 320)

        #expect(motion.overdragTransform(overdrag: 0, width: 320) == .identity)
        #expect(motion.overdragTransform(overdrag: 10, width: 0) == .identity)

        let stretched = motion.overdragTransform(overdrag: 20, width: 320)
        #expect(abs(stretched.a - (340.0 / 320.0)) < 0.0001)
        #expect(stretched.d == 1)
        #expect(abs(stretched.tx - 10) < 0.0001)

        let localRect = CGRect(x: -160, y: -300, width: 320, height: 600)
        let transformedRect = localRect.applying(stretched)
        #expect(abs(transformedRect.minX - (-160)) < 0.0001)
        #expect(abs(transformedRect.maxX - 180) < 0.0001)
        #expect(abs(transformedRect.height - 600) < 0.0001)

        let clamped = motion.overdragTransform(overdrag: 50, width: 320)
        #expect(abs(clamped.a - stretched.a) < 0.0001)
        #expect(abs(clamped.tx - stretched.tx) < 0.0001)

        #expect(abs(motion.overdrag(for: stretched, width: 320) - 20) < 0.0001)
        #expect(motion.overdrag(for: .identity, width: 320) == 0)
    }

    @Test("Sidebar motion expands width by leading safe area inset so content width is preserved")
    func sidebarFrameWithLeadingSafeAreaInset() {
        let motion = SidebarPresentationMotion(sidebarWidth: 280)
        let bounds = CGRect(x: 0, y: 0, width: 874, height: 402)
        let leadingSafeArea: CGFloat = 62

        #expect(
            motion.sidebarWidth(in: bounds, leadingSafeAreaInset: leadingSafeArea) == 342
        )
        #expect(
            motion.sidebarFrame(
                progress: 0,
                in: bounds,
                leadingSafeAreaInset: leadingSafeArea
            ) == CGRect(x: -342, y: 0, width: 342, height: 402)
        )
        #expect(
            motion.sidebarFrame(
                progress: 1,
                in: bounds,
                leadingSafeAreaInset: leadingSafeArea
            ) == CGRect(x: 0, y: 0, width: 342, height: 402)
        )

        let narrowBounds = CGRect(x: 0, y: 0, width: 300, height: 402)
        #expect(
            motion.sidebarWidth(in: narrowBounds, leadingSafeAreaInset: leadingSafeArea) == 300
        )

        let midState = motion.progressAndOverdrag(
            for: CGRect(x: -171, y: 0, width: 342, height: 402),
            in: bounds,
            leadingSafeAreaInset: leadingSafeArea
        )
        #expect(midState.progress == 0.5)
        #expect(midState.overdrag == 0)
    }
}
