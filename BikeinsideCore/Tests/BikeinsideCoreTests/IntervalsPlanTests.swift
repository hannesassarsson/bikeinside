import Foundation
import Testing
@testable import BikeinsideCore

struct IntervalsPlanTests {
    let sample = """
    [
      {"id": 7781, "category": "WORKOUT", "type": "Ride", "name": "3x8 tröskel", "start_date_local": "2026-12-24T00:00:00",
       "description": "Håll jämnt.\\nSista intervallen får vara hårdare.",
       "workout_doc": {"ftp": 250, "steps": [
          {"warmup": true, "duration": 600, "power": {"units": "%ftp", "start": 50, "end": 75}},
          {"reps": 3, "steps": [
              {"duration": 480, "power": {"units": "%ftp", "value": 98}, "cadence": {"units": "rpm", "value": 90}},
              {"duration": 240, "power": {"units": "%ftp", "value": 55}}
          ]},
          {"duration": 300, "power": {"units": "power_zone", "value": 2}},
          {"duration": 120, "power": {"units": "w", "value": 300}, "text": "Hårt!"},
          {"duration": 180, "hr": {"units": "%lthr", "value": 70}},
          {"cooldown": true, "duration": 300, "power": {"units": "%ftp", "value": 45}}
       ]}},
      {"id": 7782, "category": "NOTE", "name": "Vila"},
      {"id": 7783, "category": "WORKOUT", "type": "Run", "name": "Löpning", "workout_doc": {"steps": [{"duration": 1800}]}},
      {"id": 7784, "category": "WORKOUT", "type": "VirtualRide", "name": "Fritt", "start_date_local": "2026-12-24T17:00:00"}
    ]
    """

    @Test func plannedRideWorkoutsBecomePedlyWorkouts() throws {
        let plans = try IntervalsPlan.parseEvents(Data(sample.utf8))
        #expect(plans.map(\.name) == ["3x8 tröskel", "Fritt"], "notes and runs are skipped")
        let w = try #require(plans[0].workout)
        #expect(w.id == "intervals-7781")
        #expect(plans[0].date == "2026-12-24")
        #expect(plans[0].note == "Håll jämnt.")
        // warmup + 3 × (work + rest) + zone + watts + hr(free) + cooldown
        #expect(w.steps.count == 11)
        #expect(w.steps[0].kind == .warmup)
        #expect(w.steps[0].start == .ftp(0.5) && w.steps[0].end == .ftp(0.75))
        #expect(w.steps[1].kind == .work && w.steps[1].start == .ftp(0.98) && w.steps[1].cadence == 90)
        #expect(w.steps[2].kind == .recovery)
        #expect(w.steps[7].start == .ftp(0.65), "zone 2")
        #expect(w.steps[8].start == .watts(300) && w.steps[8].label == "Hårt!")
        #expect(w.steps[9].isFree, "heart-rate only steps are ridden free")
        #expect(w.steps[10].kind == .cooldown)
        let expected = 3660.0 // 600 + 3 × 720 + 300 + 120 + 180 + 300
        #expect(w.duration == expected)
        // an event without structured steps has no workout
        #expect(plans[1].workout == nil)
    }

    @Test func garbageIsRejected() {
        #expect(throws: (any Error).self) { try IntervalsPlan.parseEvents(Data("{\"a\":1}".utf8)) }
        let plans = try? IntervalsPlan.parseEvents(Data("[{\"category\":\"WORKOUT\",\"workout_doc\":{\"steps\":[{\"reps\":1000000,\"steps\":[{\"duration\":-5}]}]}}]".utf8))
        #expect(plans?.first?.workout == nil)
    }
}
