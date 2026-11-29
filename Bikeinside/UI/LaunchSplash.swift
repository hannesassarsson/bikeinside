import SwiftUI

/// Short intro when the app starts: the logo springs in, a ring pulses out,
/// the name rises letter by letter, then everything lifts away to reveal the app.
struct LaunchSplash: View {
    /// Called when the intro has finished and the splash should be removed.
    var onFinished: () -> Void

    @State private var logoIn = false
    @State private var ring = false
    @State private var lettersIn = 0
    @State private var taglineIn = false
    @State private var wheelTurn = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let name = Array("Pedly")

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            RadialGradient(colors: [Theme.accent.opacity(logoIn ? 0.18 : 0), .clear], center: .center, startRadius: 10, endRadius: 520)
                .ignoresSafeArea()

            VStack(spacing: 22) {
                ZStack {
                    Circle()
                        .stroke(Theme.accent.opacity(ring ? 0 : 0.6), lineWidth: ring ? 1 : 6)
                        .frame(width: 112, height: 112)
                        .scaleEffect(ring ? 2.4 : 0.9)
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .fill(LinearGradient(colors: [Theme.accent, Color(red: 1.0, green: 0.38, blue: 0.16)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 112, height: 112)
                        .shadow(color: Theme.accent.opacity(0.5), radius: logoIn ? 30 : 0, y: 10)
                    Image(systemName: "bicycle")
                        .font(.system(size: 52, weight: .bold))
                        .foregroundStyle(.black.opacity(0.85))
                        .rotationEffect(.degrees(wheelTurn))
                }
                .scaleEffect(logoIn ? 1 : 0.4)
                .opacity(logoIn ? 1 : 0)

                HStack(spacing: 1) {
                    ForEach(name.indices, id: \.self) { i in
                        Text(String(name[i]))
                            .font(.system(size: 54, weight: .heavy, design: .rounded))
                            .opacity(i < lettersIn ? 1 : 0)
                            .offset(y: i < lettersIn ? 0 : 18)
                            .blur(radius: i < lettersIn ? 0 : 6)
                    }
                }

                Text("Cykla inomhus. På riktigt.")
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .opacity(taglineIn ? 1 : 0)
                    .offset(y: taglineIn ? 0 : 8)
            }
        }
        .task { await run() }
    }

    private func run() async {
        if reduceMotion {
            logoIn = true; lettersIn = name.count; taglineIn = true
            try? await Task.sleep(for: .milliseconds(500))
            onFinished()
            return
        }
        withAnimation(.spring(response: 0.55, dampingFraction: 0.62)) { logoIn = true }
        withAnimation(.easeOut(duration: 0.9).delay(0.15)) { ring = true }
        withAnimation(.spring(response: 0.6, dampingFraction: 0.5).delay(0.1)) { wheelTurn = -8 }
        try? await Task.sleep(for: .milliseconds(260))
        for i in 1...name.count {
            withAnimation(Motion.snappy) { lettersIn = i }
            try? await Task.sleep(for: .milliseconds(55))
        }
        withAnimation(Motion.smooth) { taglineIn = true; wheelTurn = 0 }
        try? await Task.sleep(for: .milliseconds(750))
        onFinished()
    }
}
