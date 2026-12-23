import BikeinsideCore

/// What each handlebar-controller button does during a ride. Shown in the
/// devices view so the mapping is never a mystery.
enum ControllerMapping {
    static let rows: [(buttons: [ZwiftController.Button], label: String, action: String)] = [
        ([.shiftUp], "Växla upp (höger växlingsknapp/paddel, + på Click)", "Tyngre växel"),
        ([.shiftDown], "Växla ner (vänster växlingsknapp/paddel, − på Click)", "Lättare växel"),
        ([.left, .right], "Styrkors vänster / höger", "Byt kameravinkel"),
        ([.up, .down], "Styrkors upp / ner", "Intervallet +5 / −5 W (i pass)"),
        ([.y], "Y", "Paus / fortsätt"),
        ([.a], "A", "Heja (online)"),
        ([.b], "B", "ERG av / på (i pass)"),
        ([.z, .powerUp], "Z / power-up", "Skicka \"Bra jobbat!\""),
    ]

    static func name(_ b: ZwiftController.Button) -> String {
        switch b {
        case .shiftUp: return "Växla upp"
        case .shiftDown: return "Växla ner"
        case .up: return "Upp"
        case .down: return "Ner"
        case .left: return "Vänster"
        case .right: return "Höger"
        case .a: return "A"
        case .b: return "B"
        case .y: return "Y"
        case .z: return "Z"
        case .powerUp: return "Power-up"
        case .onOff: return "På/av"
        }
    }
}

extension RideController {
    /// Handlebar-controller presses (Zwift Play, Ride, Click).
    func handleControllerButton(_ b: ZwiftController.Button) {
        switch b {
        case .shiftUp: shiftGear(+1)
        case .shiftDown: shiftGear(-1)
        case .right: cycleCamera()
        case .left:
            let all = CameraMode.allCases
            cameraMode = all[(all.firstIndex(of: cameraMode)! + all.count - 1) % all.count]
        case .up:
            if engine.workoutStatus != nil { adjustStep(5) } else { adjustVirtualPower(10) }
        case .down:
            if engine.workoutStatus != nil { adjustStep(-5) } else { adjustVirtualPower(-10) }
        case .y: togglePause()
        case .a: sendCheer(Cheer.presets[0])
        case .b: if engine.workoutStatus != nil { ergEnabled.toggle() }
        case .z, .powerUp: sendCheer(Cheer.presets[1])
        case .onOff: break
        }
    }
}
