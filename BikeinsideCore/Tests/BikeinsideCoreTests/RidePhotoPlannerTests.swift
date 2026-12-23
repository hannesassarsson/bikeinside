import Testing
@testable import BikeinsideCore

@Suite struct RidePhotoPlannerTests {
    /// Runs a ride second by second, returning the times photos were taken.
    func run(_ p: inout RidePhotoPlanner, seconds: Int, moments: [Int: RidePhotoPlanner.Moment] = [:]) -> [Double] {
        var taken: [Double] = []
        var t = 0.0
        while t < Double(seconds) {
            if let m = moments[Int(t)], t == t.rounded() { p.note(m, at: t) }
            if p.shouldCapture(at: t, riding: true) {
                taken.append(t)
            }
            t += 0.5
        }
        return taken
    }

    @Test func photographsBigMomentsShortlyAfter() {
        var p = RidePhotoPlanner()
        let taken = run(&p, seconds: 400, moments: [100: .segmentFinished(personalBest: true)])
        #expect(taken.first == 101.6 + 0.4) // next half-second tick after the delay
    }

    @Test func quietRideStillGetsPhotosButNotTooMany() {
        var p = RidePhotoPlanner()
        let taken = run(&p, seconds: 3 * 3600)
        // first after 12 minutes, then every 12 minutes, capped
        #expect(taken.first == 720)
        #expect(taken.count == p.maxAutomatic)
        for (a, b) in zip(taken, taken.dropFirst()) { #expect(b - a >= 720) }
    }

    @Test func momentsCloseTogetherGiveOnePhoto() {
        var p = RidePhotoPlanner()
        let taken = run(&p, seconds: 400, moments: [200: .segmentFinished(personalBest: false), 230: .segmentFinished(personalBest: true)])
        #expect(taken.count == 1)
    }

    @Test func manualPhotosAreImmediateAndUnlimited() {
        var p = RidePhotoPlanner(maxAutomatic: 0)
        var moments: [Int: RidePhotoPlanner.Moment] = [:]
        for s in stride(from: 10, to: 60, by: 5) { moments[s] = .manual }
        let taken = run(&p, seconds: 61, moments: moments)
        #expect(taken == stride(from: 10, to: 60, by: 5).map(Double.init))
    }
}
