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

    @Test("Overdrag settle duration scales smoothly up to max overdrag")
    func overdragSettleDuration() {
        #expect(SidebarPresentationMotion.overdragSettleDuration(for: 0) == 0)

        let smallDuration = SidebarPresentationMotion.overdragSettleDuration(for: 2)
        let fullDuration = SidebarPresentationMotion.overdragSettleDuration(for: 20)
        #expect(smallDuration > 0)
        #expect(smallDuration < fullDuration)
        #expect(fullDuration <= SidebarPresentationMotion.animationDuration)
    }

    @Test("Flick spring overshoots on release while staying within the 20pt buffer")
    func flickSpringOvershoot() {
        let maxOvershoot =
            SidebarPresentationMotion.maxPresentationOverdrag
            - SidebarPresentationMotion.springOvershootSafetyMargin

        let midDamping = SidebarPresentationMotion.springDamping(
            forRemainingDistance: 160,
            maxOvershoot: maxOvershoot
        )
        let midVelocity = SidebarPresentationMotion.clampedSpringVelocity(
            damping: midDamping,
            initialOffset: -160,
            velocity: 1000,
            maxOvershoot: maxOvershoot
        )
        let midOvershoot = SidebarPresentationMotion.springOvershoot(
            damping: midDamping,
            initialOffset: -160,
            velocity: midVelocity
        )
        #expect(midOvershoot > 0)
        #expect(midOvershoot <= SidebarPresentationMotion.maxPresentationOverdrag)

        let fastDamping = SidebarPresentationMotion.springDamping(
            forRemainingDistance: 10,
            maxOvershoot: maxOvershoot
        )
        let fastVelocity = SidebarPresentationMotion.clampedSpringVelocity(
            damping: fastDamping,
            initialOffset: -10,
            velocity: 5000,
            maxOvershoot: maxOvershoot
        )
        let fastOvershoot = SidebarPresentationMotion.springOvershoot(
            damping: fastDamping,
            initialOffset: -10,
            velocity: fastVelocity
        )
        #expect(fastOvershoot > 15)
        #expect(fastOvershoot <= SidebarPresentationMotion.maxPresentationOverdrag)

        let wideDamping = SidebarPresentationMotion.springDamping(
            forRemainingDistance: 600,
            maxOvershoot: maxOvershoot
        )
        let wideOvershoot = SidebarPresentationMotion.springOvershoot(
            damping: wideDamping,
            initialOffset: -600,
            velocity: 0
        )
        #expect(wideOvershoot <= SidebarPresentationMotion.maxPresentationOverdrag)

        #expect(
            SidebarPresentationMotion.presentationSpringTimingParameters(
                remainingDistance: 160,
                velocity: 800
            ) != nil
        )
        #expect(
            SidebarPresentationMotion.presentationSpringTimingParameters(
                remainingDistance: 0.5,
                velocity: 800
            ) == nil
        )
    }

    @Test("Overdrag settle clamps negative velocity and handles critical/overdamped overshoot")
    func springEdgeCases() {
        let maxOvershoot =
            SidebarPresentationMotion.maxPresentationOverdrag
            - SidebarPresentationMotion.springOvershootSafetyMargin

        #expect(
            SidebarPresentationMotion.clampedSpringVelocity(
                damping: SidebarPresentationMotion.springDamping,
                initialOffset: 4,
                velocity: -2000,
                maxOvershoot: maxOvershoot
            ) == 0
        )

        let criticalDamping = 2 * sqrt(
            SidebarPresentationMotion.springStiffness * SidebarPresentationMotion.springMass
        )
        let criticalOvershoot = SidebarPresentationMotion.springOvershoot(
            damping: criticalDamping,
            initialOffset: -10,
            velocity: 5000
        )
        #expect(criticalOvershoot > 50)

        let overdampedOvershoot = SidebarPresentationMotion.springOvershoot(
            damping: criticalDamping * 1.4,
            initialOffset: -10,
            velocity: 5000
        )
        #expect(overdampedOvershoot > 30)

        #expect(
            SidebarPresentationMotion.presentationSpringTimingParameters(
                remainingDistance: 160,
                velocity: .nan
            ) == nil
        )
        #expect(
            SidebarPresentationMotion.presentationSpringTimingParameters(
                remainingDistance: 160,
                velocity: .infinity
            ) == nil
        )
        #expect(
            SidebarPresentationMotion.presentationSpringTimingParameters(
                remainingDistance: 160,
                velocity: 800,
                maxOverdrag: 0
            ) == nil
        )
        #expect(
            SidebarPresentationMotion.presentationSpringTimingParameters(
                remainingDistance: 160,
                velocity: 800,
                maxOverdrag: SidebarPresentationMotion.springOvershootSafetyMargin
            ) == nil
        )
    }

    @Test("Dismissal progress uses the reverse horizontal direction")
    func dismissalProgress() {
        #expect(
            SidebarGestureMetrics.dismissalProgress(
                translation: -160,
                width: 320
            ) == 0.5
        )
        #expect(
            SidebarGestureMetrics.dismissalProgress(
                translation: 20,
                width: 320
            ) == 0
        )
    }

    @Test("Sidebar motion includes 20pt leading overdrag buffer in frame calculation")
    func sidebarFrame() {
        let motion = SidebarPresentationMotion(sidebarWidth: 320)
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)

        #expect(
            motion.sidebarFrame(progress: 0, in: bounds)
                == CGRect(x: -340, y: 0, width: 340, height: 600)
        )
        #expect(
            motion.sidebarFrame(progress: 1, in: bounds)
                == CGRect(x: -20, y: 0, width: 340, height: 600)
        )
        #expect(
            motion.sidebarFrame(progress: 1, overdrag: 20, in: bounds)
                == CGRect(x: 0, y: 0, width: 340, height: 600)
        )
        #expect(
            motion.sidebarFrame(progress: 1, overdrag: 50, in: bounds)
                == CGRect(x: 0, y: 0, width: 340, height: 600)
        )

        let narrowBounds = CGRect(x: 0, y: 0, width: 200, height: 600)
        #expect(
            motion.sidebarFrame(progress: 1, in: narrowBounds)
                == CGRect(x: -20, y: 0, width: 220, height: 600)
        )
        #expect(motion.sidebarWidth(in: CGRect(x: 0, y: 0, width: -50, height: 600)) == 0)

        let midState = motion.progressAndOverdrag(
            for: CGRect(x: -180, y: 0, width: 340, height: 600),
            in: bounds
        )
        #expect(midState.progress == 0.5)
        #expect(midState.overdrag == 0)

        let overdragState = motion.progressAndOverdrag(
            for: CGRect(x: -8, y: 0, width: 340, height: 600),
            in: bounds
        )
        #expect(overdragState.progress == 1)
        #expect(overdragState.overdrag == 12)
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
            ) == CGRect(x: -362, y: 0, width: 362, height: 402)
        )
        #expect(
            motion.sidebarFrame(
                progress: 1,
                in: bounds,
                leadingSafeAreaInset: leadingSafeArea
            ) == CGRect(x: -20, y: 0, width: 362, height: 402)
        )

        let narrowBounds = CGRect(x: 0, y: 0, width: 300, height: 402)
        #expect(
            motion.sidebarWidth(in: narrowBounds, leadingSafeAreaInset: leadingSafeArea) == 300
        )

        let midState = motion.progressAndOverdrag(
            for: CGRect(x: -191, y: 0, width: 362, height: 402),
            in: bounds,
            leadingSafeAreaInset: leadingSafeArea
        )
        #expect(midState.progress == 0.5)
        #expect(midState.overdrag == 0)
    }

    @Test("Leading safe area adjustment preserves existing insets and avoids double counting")
    func leadingSafeAreaAdjustment() {
        let viewController = UIViewController()
        viewController.additionalSafeAreaInsets = UIEdgeInsets(
            top: 4,
            left: 8,
            bottom: 12,
            right: 16
        )

        var adjustment = SidebarLeadingSafeAreaAdjustment()
        adjustment.apply(20, to: viewController)
        #expect(viewController.additionalSafeAreaInsets.left == 28)

        adjustment.apply(20, to: viewController)
        #expect(viewController.additionalSafeAreaInsets.left == 28)

        adjustment.reset(from: viewController)
        #expect(
            viewController.additionalSafeAreaInsets
                == UIEdgeInsets(top: 4, left: 8, bottom: 12, right: 16)
        )

        #expect(
            SidebarLeadingSafeAreaAdjustment.requiredAdditionalInset(
                leadingBuffer: 20,
                containerLeadingSafeAreaInset: 0,
                inheritedLeadingSafeAreaInset: nil
            ) == 20
        )
        #expect(
            SidebarLeadingSafeAreaAdjustment.requiredAdditionalInset(
                leadingBuffer: 20,
                containerLeadingSafeAreaInset: 62,
                inheritedLeadingSafeAreaInset: nil
            ) == 0
        )
        #expect(
            SidebarLeadingSafeAreaAdjustment.requiredAdditionalInset(
                leadingBuffer: 20,
                containerLeadingSafeAreaInset: 62,
                inheritedLeadingSafeAreaInset: 82
            ) == 0
        )
        #expect(
            SidebarLeadingSafeAreaAdjustment.requiredAdditionalInset(
                leadingBuffer: 20,
                containerLeadingSafeAreaInset: 62,
                inheritedLeadingSafeAreaInset: 62
            ) == 20
        )
    }
}
