import BikeinsideCore
import SwiftUI

enum Theme {
    static let background = Color(red: 0.06, green: 0.07, blue: 0.10)
    static let panel = Color(red: 0.11, green: 0.12, blue: 0.16)
    static let panelHighlight = Color(red: 0.16, green: 0.18, blue: 0.24)
    static let accent = Color(red: 1.0, green: 0.56, blue: 0.18)
    static let accentSecondary = Color(red: 0.25, green: 0.70, blue: 1.0)
    static let textSecondary = Color.white.opacity(0.62)
    static let good = Color(red: 0.30, green: 0.85, blue: 0.45)
    static let warn = Color(red: 1.0, green: 0.78, blue: 0.20)
    static let bad = Color(red: 1.0, green: 0.35, blue: 0.35)
    static let heart = Color(red: 1.0, green: 0.30, blue: 0.40)

    static let sidebar = Color(red: 0.075, green: 0.082, blue: 0.11)

    /// Cards: slightly lighter at the top, like light falling from above.
    static let cardFill = LinearGradient(colors: [Color(red: 0.13, green: 0.14, blue: 0.19), Color(red: 0.10, green: 0.11, blue: 0.15)],
                                         startPoint: .top, endPoint: .bottom)
    /// Hairline that catches the light on the top edge.
    static let cardStroke = LinearGradient(colors: [.white.opacity(0.12), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom)

    /// Page background with a faint warm glow in the top corner.
    static var pageBackground: some View {
        ZStack {
            background
            RadialGradient(colors: [accent.opacity(0.10), .clear], center: .topLeading, startRadius: 0, endRadius: 700)
            RadialGradient(colors: [accentSecondary.opacity(0.06), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 800)
        }
        .ignoresSafeArea()
    }

    static func zoneColor(_ zone: PowerZone) -> Color {
        switch zone {
        case .z1: return Color(white: 0.62)
        case .z2: return Color(red: 0.20, green: 0.55, blue: 1.0)
        case .z3: return Color(red: 0.25, green: 0.80, blue: 0.40)
        case .z4: return Color(red: 1.0, green: 0.82, blue: 0.15)
        case .z5: return Color(red: 1.0, green: 0.50, blue: 0.12)
        case .z6: return Color(red: 0.95, green: 0.22, blue: 0.22)
        case .z7: return Color(red: 0.68, green: 0.30, blue: 0.95)
        }
    }

    static func zoneColor(power: Double, ftp: Double) -> Color {
        zoneColor(PowerZone.zone(power: power, ftp: ftp))
    }

    static func jersey(_ index: Int) -> Color {
        let c = RiderProfile.jerseyPalette[min(max(index, 0), RiderProfile.jerseyPalette.count - 1)]
        return Color(red: c.x, green: c.y, blue: c.z)
    }

    static func gradeColor(_ grade: Double) -> Color {
        switch grade {
        case ..<(-0.02): return accentSecondary
        case ..<0.02: return .white
        case ..<0.05: return warn
        case ..<0.08: return accent
        default: return bad
        }
    }
}

enum Format {
    static func duration(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    static func km(_ meters: Double, decimals: Int = 1) -> String {
        String(format: "%.\(decimals)f", meters / 1000).replacingOccurrences(of: ".", with: ",")
    }

    static func number(_ v: Double, decimals: Int = 1) -> String {
        String(format: "%.\(decimals)f", v).replacingOccurrences(of: ".", with: ",")
    }

    static func percent(_ grade: Double) -> String {
        number(grade * 100, decimals: 1) + " %"
    }

    static func date(_ d: Date) -> String {
        d.formatted(.dateTime.locale(Locale(identifier: "sv_SE")).weekday(.wide).day().month(.wide).hour().minute())
    }

    static func gap(_ seconds: Double) -> String {
        let s = abs(seconds)
        let sign = seconds >= 0 ? "+" : "−"
        return s < 60 ? "\(sign)\(Int(s.rounded())) s" : "\(sign)\(duration(s))"
    }
}

/// Rounded dark card used throughout the menus.
struct Card<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.cardStroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
    }
}

/// Settings rows: label on the left, switch aligned on the right.
struct RowToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
            Spacer(minLength: 8)
            Toggle("", isOn: configuration.$isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .contentShape(Rectangle())
    }
}

/// Big primary call-to-action button: lifts on hover, springs when pressed.
struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = Theme.accent

    func makeBody(configuration: Configuration) -> some View {
        PressableLabel(isPressed: configuration.isPressed) { hovering in
            configuration.label
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(.black)
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                .background(color.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
                .shadow(color: color.opacity(hovering ? 0.45 : 0), radius: hovering ? 14 : 0, y: 4)
                .brightness(hovering && !configuration.isPressed ? 0.05 : 0)
        }
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    /// Horizontal padding; icon-only buttons in tight rows use less.
    var horizontalPadding: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        PressableLabel(isPressed: configuration.isPressed) { hovering in
            configuration.label
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 9)
                .background(Color.white.opacity(configuration.isPressed ? 0.20 : (hovering ? 0.15 : 0.10)), in: Capsule())
        }
    }
}

/// Shared press/hover behaviour for the button styles.
private struct PressableLabel<Content: View>: View {
    let isPressed: Bool
    @ViewBuilder var content: (Bool) -> Content
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content(hovering)
            .scaleEffect(reduceMotion ? 1 : (isPressed ? 0.95 : (hovering ? 1.03 : 1)))
            .animation(Motion.snappy, value: isPressed)
            .animation(Motion.snappy, value: hovering)
            .onHover { hovering = $0 }
    }
}

// MARK: - Motion

/// One set of springs for the whole app so everything moves the same way.
enum Motion {
    /// Buttons, toggles, small state changes.
    static let snappy = Animation.spring(response: 0.3, dampingFraction: 0.78)
    /// Panels and content appearing, section changes.
    static let smooth = Animation.spring(response: 0.5, dampingFraction: 0.86)
    /// Large screen changes.
    static let gentle = Animation.spring(response: 0.75, dampingFraction: 0.9)

    /// The CI screenshot tour skips the intro so captures are deterministic.
    static let isScreenshotRun = ProcessInfo.processInfo.environment["BIKEINSIDE_SCREENSHOTS"] != nil
}

/// Fades and slides a view in the first time it appears.
private struct AppearModifier: ViewModifier {
    let delay: Double
    let edge: Edge
    let distance: CGFloat
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let d = (shown || reduceMotion) ? 0 : distance
        content
            .opacity(shown ? 1 : 0)
            .offset(x: edge == .leading ? -d : (edge == .trailing ? d : 0),
                    y: edge == .top ? -d : (edge == .bottom ? d : 0))
            .onAppear {
                withAnimation(Motion.smooth.delay(delay)) { shown = true }
            }
    }
}

/// Subtle lift on hover for cards that can be clicked.
private struct HoverLift: ViewModifier {
    var scale: CGFloat = 1.02
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(hovering && !reduceMotion ? scale : 1)
            .shadow(color: .black.opacity(hovering ? 0.35 : 0), radius: hovering ? 16 : 0, y: hovering ? 8 : 0)
            .animation(Motion.snappy, value: hovering)
            .onHover { hovering = $0 }
    }
}

extension View {
    /// Fade + slide in from `edge` after `delay` seconds when first shown.
    func appear(delay: Double = 0, from edge: Edge = .bottom, distance: CGFloat = 16) -> some View {
        modifier(AppearModifier(delay: delay, edge: edge, distance: distance))
    }

    func hoverLift(_ scale: CGFloat = 1.02) -> some View { modifier(HoverLift(scale: scale)) }
}

/// Small label/value pair.
struct StatTile: View {
    let title: String
    let value: String
    var unit: String = ""
    var color: Color = .white

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .tracking(0.6)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
