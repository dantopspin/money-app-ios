import CoreGraphics
import Testing
@testable import MoneyApp

struct CardStackPhysicsTests {
    @Test("Normal scrolling never changes the stack's internal layout")
    func overscrollOnly() {
        let offsets: [CGFloat] = [0, 1, 20, 399, 400, 1000, .infinity, .nan]
        for offset in offsets {
            #expect(CardStackLayout.overscrollOffset(offset) == 0)
        }
        #expect(CardStackLayout.overscrollOffset(-25) == -25)
        #expect(CardStackLayout.overscrollOffset(-200) == -200)
    }

    @Test("Gesture axis arbitration locks horizontal flip, downward dismiss, and leaves upward scroll free")
    func gestureAxisArbitration() {
        #expect(CardStackPhysics.gestureAxis(dx: 5, dy: 5) == nil)
        #expect(CardStackPhysics.gestureAxis(dx: 40, dy: 10) == .horizontal)
        #expect(CardStackPhysics.gestureAxis(dx: -40, dy: -8) == .horizontal)
        #expect(CardStackPhysics.gestureAxis(dx: 10, dy: 40) == .vertical)
        // Upward drag must not lock as dismiss so ScrollView keeps scrolling naturally
        #expect(CardStackPhysics.gestureAxis(dx: 5, dy: -50) == nil)
    }

    @Test("Dismiss progress is monotonic in [0, 1] and handles edge values safely")
    func dismissProgressBounds() {
        #expect(CardStackPhysics.dismissProgress(dragY: 0) == 1)
        #expect(CardStackPhysics.dismissProgress(dragY: -30) == 1)
        #expect(CardStackPhysics.dismissProgress(dragY: 110) == 0.5)
        #expect(CardStackPhysics.dismissProgress(dragY: 220) == 0)
        #expect(CardStackPhysics.dismissProgress(dragY: 500) == 0)
        #expect(CardStackPhysics.dismissProgress(dragY: .nan) == 1)
    }

    @Test("Velocity-projected dismiss triggers on fast flicks or deep drags and snaps back on shallow drags")
    func dismissDecision() {
        #expect(!CardStackPhysics.shouldDismiss(dragY: 30, predictedEndY: 45))
        #expect(CardStackPhysics.shouldDismiss(dragY: 25, predictedEndY: 120))
        #expect(CardStackPhysics.shouldDismiss(dragY: 100, predictedEndY: 100))
    }

    @Test("Panel reveal and hero opacity follow unified 0...1 curve without bleed-through")
    func panelAndHeroCurves() {
        #expect(CardStackPhysics.panelReveal(progress: 0) == 0)
        #expect(CardStackPhysics.panelReveal(progress: 0.25) == 0)
        #expect(CardStackPhysics.panelReveal(progress: 1) == 1)

        #expect(CardStackPhysics.heroOpacity(progress: 0) == 1)
        #expect(CardStackPhysics.heroOpacity(progress: 0.8) == 0)
        #expect(CardStackPhysics.heroOpacity(progress: 1) == 0)
    }

    @Test("3D flip face detection and velocity-driven 180-degree snapping work across positive and negative angles")
    func flipAngleAndBackFace() {
        #expect(!CardStackPhysics.isBackFace(angle: 0))
        #expect(!CardStackPhysics.isBackFace(angle: 89))
        #expect(CardStackPhysics.isBackFace(angle: 91))
        #expect(CardStackPhysics.isBackFace(angle: 180))
        #expect(CardStackPhysics.isBackFace(angle: -180))
        #expect(!CardStackPhysics.isBackFace(angle: 360))
        #expect(!CardStackPhysics.isBackFace(angle: -360))

        // Fast right flick advances +180
        #expect(CardStackPhysics.snappedFlipAngle(current: 40, predictedEndWidth: 200, baseAngle: 0) == 180)
        // Fast left flick advances -180
        #expect(CardStackPhysics.snappedFlipAngle(current: -40, predictedEndWidth: -200, baseAngle: 0) == -180)
        // Slow shallow drag snaps back to 0
        #expect(CardStackPhysics.snappedFlipAngle(current: 45, predictedEndWidth: 50, baseAngle: 0) == 0)
        // Slow deep drag past 90 snaps to 180
        #expect(CardStackPhysics.snappedFlipAngle(current: 110, predictedEndWidth: 110, baseAngle: 0) == 180)
    }
}
