import AppKit
import BikeinsideCore
import SwiftUI

/// Kit, helmet, bike, skin and hair, with a preview of the rider you can turn by dragging.
struct KitEditor: View {
    @Environment(AppModel.self) private var model
    @State private var image: CGImage?
    @State private var yaw: Float = 0.55
    @State private var dragStart: Float?

    var body: some View {
        @Bindable var model = model
        HStack(alignment: .top, spacing: 22) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                    if let image {
                        Image(decorative: image, scale: 2)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .padding(6)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(width: 280, height: 210)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 1)
                    .onChanged { v in
                        if dragStart == nil { dragStart = yaw }
                        yaw = (dragStart ?? yaw) + Float(v.translation.width) * 0.012
                    }
                    .onEnded { _ in dragStart = nil })
                .help("Dra för att vrida")
                Text("Dra för att vrida").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            }
            VStack(alignment: .leading, spacing: 12) {
                row("Tröja") {
                    ForEach(RiderProfile.jerseyPalette.indices, id: \.self) { i in
                        let unlocked = model.progression.isJerseyUnlocked(i)
                        dot(Theme.jersey(i), selected: model.profile.jerseyColorIndex == i, locked: !unlocked)
                            .help(unlocked ? "" : "Låses upp på nivå \(Progression.jerseyUnlockLevel[i] ?? 1)")
                            .onTapGesture { if unlocked { model.profile.jerseyColorIndex = i } }
                    }
                }
                row("Mönster") {
                    Picker("", selection: $model.settings.look.pattern) {
                        ForEach(RiderLook.Pattern.allCases) { Text($0.displayName).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 160)
                }
                row("Andrafärg") { palette($model.settings.look.secondaryIndex) }
                row("Hjälm") { optionalPalette($model.settings.look.helmetIndex, auto: "Ljus") }
                row("Cykel") { optionalPalette($model.settings.look.bikeIndex, auto: "Som tröjan") }
                row("Hud") {
                    ForEach(RiderLook.skinTones.indices, id: \.self) { i in
                        dot(Self.color(RiderLook.skinTones[i]), selected: model.settings.look.skinIndex == i)
                            .onTapGesture { model.settings.look.skinIndex = i }
                    }
                }
                row("Hår") {
                    ForEach(RiderLook.hairColors.indices, id: \.self) { i in
                        dot(Self.color(RiderLook.hairColors[i]), selected: model.settings.look.hairIndex == i)
                            .onTapGesture { model.settings.look.hairIndex = i }
                    }
                }
                row("Strumpor") {
                    Picker("", selection: $model.settings.look.whiteSocks) {
                        Text("Vita").tag(true)
                        Text("Svarta").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 140)
                }
                Text("Så här ser du ut för andra Pedly-cyklister online.")
                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            }
        }
        .task(id: PreviewKey(look: model.settings.look, jersey: model.profile.jerseyColorIndex, height: model.profile.heightCm, yaw: yaw)) {
            await render()
        }
    }

    private struct PreviewKey: Equatable {
        let look: RiderLook, jersey: Int, height: Double, yaw: Float
    }

    private func render() async {
        let look = model.settings.look, jersey = model.profile.jerseyColorIndex, height = model.profile.heightCm, yaw = yaw
        let img = await Task.detached(priority: .userInitiated) {
            SoftwareRenderer.riderPortrait(look: look, jerseyIndex: jersey, heightCm: height, width: 536, height: 396, yaw: yaw)
        }.value
        guard !Task.isCancelled else { return }
        image = Self.cgImage(img)
    }

    static func cgImage(_ img: SoftwareRenderer.Image) -> CGImage? {
        let data = Data(img.pixels) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: img.width, height: img.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: img.width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    static func color(_ c: Float3) -> Color { Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)) }

    private func row<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textSecondary).frame(width: 74, alignment: .leading)
            content()
        }
    }

    private func dot(_ color: Color, selected: Bool, locked: Bool = false) -> some View {
        Circle()
            .fill(color)
            .frame(width: 22, height: 22)
            .opacity(locked ? 0.3 : 1)
            .overlay(Circle().strokeBorder(.white, lineWidth: selected ? 2.5 : 0))
            .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
            .overlay { if locked { Image(systemName: "lock.fill").font(.system(size: 9)) } }
            .contentShape(Circle())
    }

    private func palette(_ binding: Binding<Int>) -> some View {
        ForEach(RiderProfile.jerseyPalette.indices, id: \.self) { i in
            dot(Theme.jersey(i), selected: binding.wrappedValue == i).onTapGesture { binding.wrappedValue = i }
        }
    }

    private func optionalPalette(_ binding: Binding<Int?>, auto: String) -> some View {
        Group {
            Text(auto)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(binding.wrappedValue == nil ? Theme.accent.opacity(0.9) : Color.white.opacity(0.08), in: Capsule())
                .foregroundStyle(binding.wrappedValue == nil ? .black : .white)
                .onTapGesture { binding.wrappedValue = nil }
            ForEach(RiderProfile.jerseyPalette.indices, id: \.self) { i in
                dot(Theme.jersey(i), selected: binding.wrappedValue == i).onTapGesture { binding.wrappedValue = i }
            }
        }
    }
}
