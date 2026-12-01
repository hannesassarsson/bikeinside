import Foundation

/// Prototype meshes for the scenery, built from the Kenney models (see ModelLibrary)
/// with wind sway, baked shading and autumn variants applied once per world.
struct NatureSet {
    var spruces: [Mesh] = []
    var pines: [Mesh] = []
    var birches: [Mesh] = []
    var broadleaves: [Mesh] = []
    var bushes: [Mesh] = []
    var junipers: [Mesh] = []
    var rocks: [Mesh] = []
    var flowers: [Mesh] = []
    var forestFloor: [Mesh] = []
    var fence: Mesh?

    /// nil when the model resource is unavailable (procedural fallback is used).
    static func make(season: Season) -> NatureSet? {
        guard ModelLibrary.isAvailable else { return nil }
        func p(_ name: String, _ height: Float, _ style: ModelLibrary.Style, sway: Float = 0, shade: Float = 1) -> Mesh? {
            guard var m = ModelLibrary.mesh(name, height: height, style: style) else { return nil }
            if sway > 0 { m.applySway(height: height, maxSway: sway) }
            if shade < 1 { m.applyHeightShade(height: height * 0.8, minFactor: shade) }
            return m
        }
        var n = NatureSet()
        // (kept to the lighter models: they are used by the thousand)
        n.spruces = ["tree_pineTallA", "tree_pineTallB"].compactMap { p($0, 17, .conifer, sway: 0.8, shade: 0.6) }
        n.pines = ["tree_pineTallC", "tree_pineTallD"].compactMap { p($0, 15, .conifer, sway: 0.8, shade: 0.65) }
        n.birches = ["tree_tall", "tree_fat"].compactMap { p($0, 12, .birch, sway: 1, shade: 0.75) }
        n.broadleaves = ["tree_default", "tree_fat", "tree_simple"]
            .compactMap { p($0, 11, .broadleaf, sway: 0.9, shade: 0.7) }
        n.bushes = ["plant_bush", "plant_bushLarge", "plant_bushSmall", "plant_bushTriangle"]
            .compactMap { p($0, 1.3, .broadleaf, sway: 0.35, shade: 0.65) }
        n.junipers = ["tree_pineSmallC", "tree_pineSmallD"].compactMap { p($0, 2.6, .conifer, sway: 0.3, shade: 0.7) }
        n.rocks = ["rock_largeA", "rock_largeB", "rock_largeC", "rock_largeD", "rock_largeE", "rock_largeF",
                   "stone_largeA", "stone_largeC", "stone_largeE"].compactMap { p($0, 1.2, .rock) }
        n.flowers = ["flower_purpleA", "flower_purpleC", "flower_yellowA", "flower_yellowC", "flower_redA", "plant_flatShort"]
            .compactMap { p($0, 0.45, .natural, sway: 0.9) }
        n.forestFloor = ["stump_round", "stump_old", "log", "log_large", "mushroom_redGroup", "mushroom_tanGroup"]
            .compactMap { p($0, $0.hasPrefix("log") ? 0.45 : ($0.hasPrefix("mushroom") ? 0.25 : 0.55), .natural) }
        n.fence = p("fence_simple", 0.9, .natural)
        guard !n.spruces.isEmpty, !n.birches.isEmpty else { return nil }
        if season == .autumn {
            // each deciduous model in every autumn colour
            n.birches = n.birches.flatMap { b in (0..<SeasonPainter.autumnPalette.count).map { SeasonPainter.autumnLeaves(b, variant: $0) } }
            n.broadleaves = n.broadleaves.flatMap { b in (0..<SeasonPainter.autumnPalette.count).map { SeasonPainter.autumnLeaves(b, variant: $0) } }
            n.bushes = n.bushes.flatMap { b in (0..<3).map { SeasonPainter.autumnLeaves(b, variant: $0) } }
        }
        return n
    }

    static func pick<T>(_ a: [T], _ roll: Double) -> T { a[min(a.count - 1, Int(roll * Double(a.count)))] }
}
