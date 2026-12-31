import Foundation

/// Prototype meshes for the scenery with wind sway, winter and autumn variants applied
/// once per world. Plants come from Blender (FoliageModel, textured: they have UVs), small
/// props from the Kenney models (ModelLibrary), with simple procedural stand-ins if missing.
struct NatureSet {
    /// One kind of tree at three distances from the road.
    struct Tree {
        var near: [Mesh], mid: [Mesh], far: [Mesh]

        func lod(_ k: Int) -> [Mesh] { k == 0 ? near : (k == 1 ? mid : far) }

        func mapped(_ f: (Mesh) -> [Mesh]) -> Tree {
            Tree(near: near.flatMap(f), mid: mid.flatMap(f), far: far.flatMap(f))
        }
    }

    var spruce, pine, birch, broadleaf: Tree
    var bushes: [Mesh]
    var junipers: [Mesh]
    var rocks: [Mesh]
    var grass: [Mesh]
    var flowers: [Mesh]
    var ferns: [Mesh] = []
    var forestFloor: [Mesh] = []
    var fence: Mesh?

    static func make(season: Season, foliage: FoliageModel? = .shared) -> NatureSet {
        var n = foliage.flatMap { textured($0, winter: season == .winter) } ?? procedural()
        func prop(_ name: String, _ height: Float) -> Mesh? { ModelLibrary.mesh(name, height: height, style: .natural) }
        n.forestFloor = ["stump_round", "stump_old", "log", "log_large", "mushroom_redGroup", "mushroom_tanGroup"]
            .compactMap { prop($0, $0.hasPrefix("log") ? 0.45 : ($0.hasPrefix("mushroom") ? 0.25 : 0.55)) }
        n.fence = prop("fence_simple", 0.9)
        if season == .autumn {
            // each deciduous model in every autumn colour
            let all = { (m: Mesh) in (0..<SeasonPainter.autumnPalette.count).map { SeasonPainter.autumnLeaves(m, variant: $0) } }
            n.birch = n.birch.mapped { m in [0, 3, 0, 4].map { SeasonPainter.autumnLeaves(m, variant: $0) } } // birches turn yellow
            n.broadleaf = n.broadleaf.mapped(all)
            n.bushes = n.bushes.flatMap(all)
        }
        return n
    }

    private static func textured(_ f: FoliageModel, winter: Bool) -> NatureSet? {
        func tree(_ name: String, sway: Float) -> Tree {
            Tree(near: f.all(name + "_0", sway: sway), mid: f.all(name + "_1", sway: sway), far: f.all(name + "_2", sway: sway))
        }
        func bare(_ name: String) -> Tree {
            let a = f.all("bare_\(name)_0", sway: 0.5), b = f.all("bare_\(name)_1", sway: 0.5)
            return Tree(near: a, mid: a, far: b)
        }
        let n = NatureSet(
            spruce: tree("spruce", sway: 0.7), pine: tree("pine", sway: 0.8),
            birch: winter ? bare("birch") : tree("birch", sway: 1), broadleaf: winter ? bare("broad") : tree("broad", sway: 0.8),
            bushes: f.all(winter ? "bare_bush" : "bush", sway: 0.25), junipers: f.all("juniper", sway: 0.2),
            rocks: f.all("rock").map { var m = $0; m.uvs = []; return m },
            grass: f.all("grass", sway: 0.9), flowers: f.all("flower", sway: 0.9), ferns: f.all("fern", sway: 0.5))
        let needed = [n.spruce, n.pine, n.birch, n.broadleaf].flatMap { [$0.near, $0.mid, $0.far] }
            + [n.bushes, n.junipers, n.rocks, n.grass, n.flowers]
        return needed.contains { $0.isEmpty } ? nil : n
    }

    private static func procedural() -> NatureSet {
        func tree(_ f: (Bool) -> Mesh) -> Tree { Tree(near: [f(true)], mid: [f(true)], far: [f(false)]) }
        let birch = tree { Primitives.birch(detail: $0) }
        var bush = Mesh()
        bush.setKind(.leaves)
        Primitives.blob(into: &bush, center: Float3(0, 0.5, 0), radius: Float3(0.9, 0.7, 0.9), color: Float3(0.24, 0.42, 0.18), jitter: 0.2, seed: 21)
        Primitives.blob(into: &bush, center: Float3(0.6, 0.35, 0.3), radius: Float3(0.6, 0.5, 0.6), color: Float3(0.30, 0.48, 0.20), jitter: 0.2, seed: 22)
        bush.applySway(height: 1.4, maxSway: 0.35)
        bush.applyHeightShade(height: 1.2, minFactor: 0.65)
        var juniper = Mesh()
        juniper.setKind(.needles)
        Primitives.frustum(into: &juniper, center: Float3(), bottomRadius: 0.55, topRadius: 0, height: 2.6, sides: 6, color: Float3(0.16, 0.30, 0.20))
        juniper.applySway(height: 2.6, maxSway: 0.3)
        return NatureSet(
            spruce: tree { Primitives.spruce(detail: $0) }, pine: tree { Primitives.pine(detail: $0) }, birch: birch, broadleaf: birch,
            bushes: [bush], junipers: [juniper], rocks: (0..<4).map { Primitives.rock(seed: UInt64($0) &+ 11) },
            grass: (0..<4).map { Primitives.grassTuft(seed: UInt64($0) &+ 31) },
            flowers: (0..<6).map { Primitives.flowers(kind: $0, seed: UInt64($0) &+ 41) })
    }

    static func pick<T>(_ a: [T], _ roll: Double) -> T { a[min(a.count - 1, max(0, Int(roll * Double(a.count))))] }
}
