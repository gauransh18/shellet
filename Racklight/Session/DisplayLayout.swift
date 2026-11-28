import CoreGraphics
import Foundation
import RoyalVNCKit

/// Where each of the Mac's displays sits inside the one framebuffer Screen Sharing
/// sends. With several displays, macOS sends a single image covering all of them
/// and fills the space no display covers with pure black.
enum DisplayLayout {
    /// One display inside the framebuffer.
    struct Display: Equatable, Sendable {
        /// Where it is, in framebuffer pixels.
        var frame: CGRect
        /// Its real pixel size, when known. Screen Sharing can draw a display
        /// stretched (a 1× monitor beside 2× screens comes out twice as tall), so
        /// this can differ from `frame.size`.
        var nativeSize: CGSize?

        /// How much taller than its real shape the display is drawn; 1 = not stretched.
        var verticalStretch: CGFloat {
            guard let n = nativeSize, n.width > 0, n.height > 0, frame.width > 0 else { return 1 }
            return (frame.height / n.height) / (frame.width / n.width)
        }

        /// The size to call it by in the menu.
        var label: String {
            let s = nativeSize ?? frame.size
            return "\(Int(s.width))×\(Int(s.height))"
        }
    }

    /// One display as macOS arranges it, in points (top-left origin, y down),
    /// from `/Library/Preferences/com.apple.windowserver.displays.plist`.
    struct Arranged: Equatable, Sendable {
        var origin: CGPoint
        var size: CGSize
        var scale: CGFloat
        var pixelSize: CGSize { CGSize(width: size.width * scale, height: size.height * scale) }
        var frame: CGRect { CGRect(origin: origin, size: size) }
    }

    /// Display rectangles in framebuffer pixels, best source first:
    /// 1. the Mac's saved arrangement (read over Remote Login), placed so it matches
    ///    the framebuffer's size and picture;
    /// 2. the server's own screen list (ExtendedDesktopSize), when it sends more than one;
    /// 3. the black filler between displays.
    static func displays(in framebuffer: VNCFramebuffer, arrangements: [[Arranged]] = []) -> [Display] {
        let size = CGSize(width: CGFloat(framebuffer.size.width), height: CGFloat(framebuffer.size.height))
        let width = Int(framebuffer.size.width)
        let height = Int(framebuffer.size.height)
        let hasPixels = width > 0 && height > 0 && framebuffer.surfaceByteCount >= width * height * 4
        let pixels = framebuffer.surfaceAddress.assumingMemoryBound(to: UInt8.self)
        let isContent: (Int, Int) -> Bool = { x, y in
            let i = (y * width + x) * 4
            // BGRA; a hair of tolerance for compression noise.
            return Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2]) > 3
        }

        if hasPixels, let placed = place(arrangements, in: size, isContent: isContent) {
            return placed
        }
        let whole = [Display(frame: CGRect(origin: .zero, size: size))]
        let reported = framebuffer.screens.map(\.cgFrame).filter { $0.width > 0 && $0.height > 0 }
        if reported.count > 1 { return sorted(reported).map { Display(frame: $0) } }
        guard hasPixels else { return whole }
        let found = detect(width: width, height: height, isContent: isContent)
        return found.isEmpty ? whole : found.map { Display(frame: $0) }
    }

    // MARK: Placing the saved arrangement

    /// How Screen Sharing turns a mixed-scale arrangement into one picture isn't
    /// documented. Each rule below is a candidate; the first saved arrangement and
    /// rule whose result is exactly the framebuffer's size, and whose displays
    /// line up with the picture, wins.
    enum Rule: CaseIterable {
        /// Each display is placed against the one it touches, starting from the
        /// main display: flush along the shared edge, and offset along it by the
        /// point offset times the placed display's own scale. Matches what macOS
        /// Screen Sharing sent for a MacBook (2×) with a Sidecar iPad above it and a
        /// 1× monitor to its right: 5584×3542, monitor at (3024, 789).
        case adjacent
        /// The same, offsets at the lower scale of the two displays.
        case adjacentLowerScale
        /// Each stretch of the layout at the sharpest display covering it.
        /// Matches a MacBook (2×) beside a 1× monitor: 5584×2422.
        case sharpestCovering
        /// Each stretch at the softest display covering it.
        case softestCovering
        /// Everything at the highest scale in the arrangement.
        case uniformMax
        /// Everything at the lowest scale.
        case uniformMin
    }

    static func place(_ arrangements: [[Arranged]], in size: CGSize, isContent: (Int, Int) -> Bool) -> [Display]? {
        var best: (displays: [Display], score: Double)?
        for arrangement in arrangements where !arrangement.isEmpty {
            for rule in Rule.allCases {
                for rects in layouts(arrangement, rule: rule) {
                    let bounds = rects.reduce(CGRect.null) { $0.union($1) }
                    guard abs(bounds.width - size.width) <= 4, abs(bounds.height - size.height) <= 4 else { continue }
                    let score = agreement(rects, size: size, isContent: isContent)
                    let displays = zip(rects, arrangement).map { Display(frame: $0, nativeSize: $1.pixelSize) }
                    if score > (best?.score ?? 0) { best = (displays, score) }
                }
            }
            // The first saved arrangement that fits at all is the current one.
            if best != nil { break }
        }
        guard let best, best.score >= 0.75 else { return nil }
        return best.displays.sorted { a, b in
            abs(a.frame.minX - b.frame.minX) > 40 ? a.frame.minX < b.frame.minX : a.frame.minY < b.frame.minY
        }
    }

    /// Every way a rule can lay out the arrangement in pixels. The adjacent rules
    /// can give more than one (see `adjacentLayouts`); the others give one.
    static func layouts(_ arrangement: [Arranged], rule: Rule) -> [[CGRect]] {
        if rule == .adjacent || rule == .adjacentLowerScale {
            return adjacentLayouts(arrangement, lowerScale: rule == .adjacentLowerScale)
        }
        return [pixelRects(arrangement, rule: rule)]
    }

    /// Converts one arrangement to pixel rectangles under a covering or uniform
    /// rule, with the top-left display corner at (0, 0). Each display covers its
    /// whole stretch of the layout, so a display can come out stretched.
    static func pixelRects(_ arrangement: [Arranged], rule: Rule) -> [CGRect] {
        let scales = arrangement.map(\.scale)
        func mapper(_ axis: KeyPath<CGRect, CGFloat>, _ end: KeyPath<CGRect, CGFloat>) -> (CGFloat) -> CGFloat {
            switch rule {
            case .uniformMax:
                let s = scales.max() ?? 1
                let base = arrangement.map { $0.frame[keyPath: axis] }.min() ?? 0
                return { ($0 - base) * s }
            case .uniformMin:
                let s = scales.min() ?? 1
                let base = arrangement.map { $0.frame[keyPath: axis] }.min() ?? 0
                return { ($0 - base) * s }
            case .sharpestCovering, .softestCovering, .adjacent, .adjacentLowerScale:
                // Edges along this axis, then each interval's scale from the
                // displays covering it.
                let edges = Array(Set(arrangement.flatMap { [$0.frame[keyPath: axis], $0.frame[keyPath: end]] })).sorted()
                var starts: [CGFloat: CGFloat] = [:]
                var position: CGFloat = 0
                for (i, edge) in edges.enumerated() {
                    starts[edge] = position
                    guard i + 1 < edges.count else { break }
                    let next = edges[i + 1]
                    let covering = arrangement.filter { $0.frame[keyPath: axis] < next && $0.frame[keyPath: end] > edge }.map(\.scale)
                    let s = rule == .sharpestCovering ? (covering.max() ?? 1) : (covering.min() ?? 1)
                    position += (next - edge) * s
                }
                return { starts[$0] ?? 0 }
            }
        }
        let mapX = mapper(\.minX, \.maxX)
        let mapY = mapper(\.minY, \.maxY)
        return arrangement.map { display in
            let x0 = mapX(display.frame.minX), x1 = mapX(display.frame.maxX)
            let y0 = mapY(display.frame.minY), y1 = mapY(display.frame.maxY)
            return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0).integral
        }
    }

    /// Places displays edge to edge from the main display outwards.
    ///
    /// A display touching two placed ones (a monitor beside both the MacBook and the
    /// Sidecar iPad above it) can land in a different place depending on which it's
    /// placed against, and both can fill the framebuffer exactly. So every choice
    /// is returned, and `place` keeps the one that matches the picture.
    private static func adjacentLayouts(_ arrangement: [Arranged], lowerScale: Bool) -> [[CGRect]] {
        guard !arrangement.isEmpty else { return [] }
        let anchor = arrangement.firstIndex { $0.origin == .zero } ?? 0
        var results: [[CGRect]] = []

        func extend(_ placed: [Int: CGRect]) {
            guard results.count < 32 else { return }
            // The first unplaced display (in saved order) touching a placed one.
            for i in arrangement.indices where placed[i] == nil {
                let options = adjacentOptions(for: i, placed: placed, in: arrangement, lowerScale: lowerScale)
                guard !options.isEmpty else { continue }
                for rect in options {
                    var next = placed
                    next[i] = rect
                    extend(next)
                }
                return
            }
            // Anything not touching another display: its point origin at its own scale.
            var done = placed
            for (i, d) in arrangement.enumerated() where done[i] == nil {
                done[i] = CGRect(origin: CGPoint(x: d.origin.x * d.scale, y: d.origin.y * d.scale), size: d.pixelSize)
            }
            let rects = arrangement.indices.map { done[$0]! }
            let minX = rects.map(\.minX).min() ?? 0, minY = rects.map(\.minY).min() ?? 0
            results.append(rects.map { $0.offsetBy(dx: -minX, dy: -minY).integral })
        }

        extend([anchor: CGRect(origin: .zero, size: arrangement[anchor].pixelSize)])
        return results
    }

    /// Where display `i` goes against each placed display it touches, in saved
    /// order, without duplicates.
    private static func adjacentOptions(for i: Int, placed: [Int: CGRect], in arrangement: [Arranged],
                                        lowerScale: Bool) -> [CGRect] {
        func touches(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) <= 1 }
        func overlaps(_ a0: CGFloat, _ a1: CGFloat, _ b0: CGFloat, _ b1: CGFloat) -> Bool {
            min(a1, b1) - max(a0, b0) > 0
        }
        let d = arrangement[i], df = d.frame, size = d.pixelSize
        var options: [CGRect] = []
        for j in arrangement.indices {
            guard let p = placed[j] else { continue }
            let parent = arrangement[j], pf = parent.frame
            let s = lowerScale ? min(d.scale, parent.scale) : d.scale
            var rect: CGRect?
            if touches(df.minX, pf.maxX), overlaps(df.minY, df.maxY, pf.minY, pf.maxY) {
                rect = CGRect(x: p.maxX, y: p.minY + (df.minY - pf.minY) * s, width: size.width, height: size.height)
            } else if touches(df.maxX, pf.minX), overlaps(df.minY, df.maxY, pf.minY, pf.maxY) {
                rect = CGRect(x: p.minX - size.width, y: p.minY + (df.minY - pf.minY) * s, width: size.width, height: size.height)
            } else if touches(df.minY, pf.maxY), overlaps(df.minX, df.maxX, pf.minX, pf.maxX) {
                rect = CGRect(x: p.minX + (df.minX - pf.minX) * s, y: p.maxY, width: size.width, height: size.height)
            } else if touches(df.maxY, pf.minY), overlaps(df.minX, df.maxX, pf.minX, pf.maxX) {
                rect = CGRect(x: p.minX + (df.minX - pf.minX) * s, y: p.minY - size.height, width: size.width, height: size.height)
            }
            if let rect, !options.contains(rect) { options.append(rect) }
        }
        return options
    }

    /// How well rectangles match the picture: inside them should be content,
    /// outside them black filler. 1 is perfect.
    private static func agreement(_ rects: [CGRect], size: CGSize, isContent: (Int, Int) -> Bool) -> Double {
        let step = 24
        var inside = 0, insideHits = 0, outside = 0, outsideHits = 0
        var y = step / 2
        while y < Int(size.height) {
            var x = step / 2
            while x < Int(size.width) {
                let p = CGPoint(x: x, y: y)
                if rects.contains(where: { $0.contains(p) }) {
                    inside += 1
                    if isContent(x, y) { insideHits += 1 }
                } else {
                    outside += 1
                    if !isContent(x, y) { outsideHits += 1 }
                }
                x += step
            }
            y += step
        }
        let inScore = inside > 0 ? Double(insideHits) / Double(inside) : 0
        guard outside > 0 else { return inScore }
        return (inScore + Double(outsideHits) / Double(outside)) / 2
    }

    // MARK: Reading the arrangement

    /// The command that prints the saved arrangements as JSON. Read-only; the file
    /// is world-readable.
    static let arrangementCommand = "plutil -convert json -o - /Library/Preferences/com.apple.windowserver.displays.plist 2>/dev/null"

    /// Saved arrangements, most recent first (the order macOS keeps them in).
    static func parseArrangements(_ json: String) -> [[Arranged]] {
        guard let data = json.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let sets = root["DisplayAnyUserSets"] as? [String: Any],
              let configs = sets["Configs"] as? [[String: Any]] else { return [] }
        return configs.compactMap { config in
            guard let displays = config["DisplayConfig"] as? [[String: Any]] else { return nil }
            let arranged = displays.compactMap { entry -> Arranged? in
                guard let info = entry["CurrentInfo"] as? [String: Any],
                      let x = number(info["OriginX"]), let y = number(info["OriginY"]),
                      let w = number(info["Wide"]), let h = number(info["High"]), w > 1, h > 1 else { return nil }
                let rotated = (number(entry["Rotation"]) ?? 0).truncatingRemainder(dividingBy: 180) != 0
                return Arranged(origin: CGPoint(x: x, y: y),
                                size: rotated ? CGSize(width: h, height: w) : CGSize(width: w, height: h),
                                scale: number(info["Scale"]) ?? 1)
            }
            return arranged.isEmpty ? nil : arranged
        }
    }

    private static func number(_ value: Any?) -> CGFloat? {
        switch value {
        case let n as NSNumber: CGFloat(n.doubleValue)
        case let d as Double: CGFloat(d)
        case let i as Int: CGFloat(i)
        default: nil
        }
    }

    /// Splits the picture into display rectangles by where the black filler is.
    ///
    /// Side-by-side displays differ in which rows their content covers; stacked
    /// displays differ in which columns. So it splits columns-then-rows and
    /// rows-then-columns and keeps the answer with fewer pieces: the wrong order
    /// shatters a layout into slivers. Two same-size displays lined up edge to edge
    /// leave no black between them and come out as one; pixels can't tell them apart.
    static func detect(width: Int, height: Int, step: Int = 8, isContent: (Int, Int) -> Bool) -> [CGRect] {
        let cols = width / step, rows = height / step
        guard cols > 0, rows > 0 else { return [] }
        var grid = [Bool](repeating: false, count: cols * rows)
        for gy in 0..<rows {
            for gx in 0..<cols where isContent(gx * step + step / 2, gy * step + step / 2) {
                grid[gy * cols + gx] = true
            }
        }
        let minCells = 200 / step
        let byColumns = split(grid: grid, cols: cols, rows: rows, columnsFirst: true, minCells: minCells)
        let byRows = split(grid: grid, cols: cols, rows: rows, columnsFirst: false, minCells: minCells)
        let best = (byRows.count < byColumns.count ? byRows : byColumns)
        let rects = best.map { cell in
            snap(CGRect(x: cell.minX * CGFloat(step), y: cell.minY * CGFloat(step),
                        width: cell.width * CGFloat(step), height: cell.height * CGFloat(step)),
                 width: width, height: height, step: step)
        }
        return sorted(rects)
    }

    /// One split order, in grid cells.
    private static func split(grid: [Bool], cols: Int, rows: Int, columnsFirst: Bool, minCells: Int) -> [CGRect] {
        // a = the axis split first, b = the other one.
        let aCount = columnsFirst ? cols : rows
        let bCount = columnsFirst ? rows : cols
        func filled(_ a: Int, _ b: Int) -> Bool {
            columnsFirst ? grid[b * cols + a] : grid[a * cols + b]
        }
        let outer = bands(count: aCount, minLength: minCells) { a in
            var first: Int?, last: Int?
            for b in 0..<bCount where filled(a, b) {
                if first == nil { first = b }
                last = b
            }
            return first.map { ($0, last!) }
        }
        var cells: [CGRect] = []
        for band in outer {
            let inner = bands(count: bCount, minLength: minCells) { b in
                var first: Int?, last: Int?
                for a in band.range where filled(a, b) {
                    if first == nil { first = a }
                    last = a
                }
                return first.map { ($0, last!) }
            }
            for piece in inner {
                let a0 = piece.extent.0, a1 = piece.extent.1
                let b0 = piece.range.lowerBound, b1 = piece.range.upperBound
                let rect = columnsFirst
                    ? CGRect(x: a0, y: b0, width: a1 - a0 + 1, height: b1 - b0)
                    : CGRect(x: b0, y: a0, width: b1 - b0, height: a1 - a0 + 1)
                cells.append(rect)
            }
        }
        return cells
    }

    private struct Band {
        var range: Range<Int>
        var extent: (Int, Int)
    }

    /// Runs of consecutive indices with matching extents (within one cell). Short
    /// runs (stray black pixels inside a display) join the band before them.
    private static func bands(count: Int, minLength: Int, extent: (Int) -> (Int, Int)?) -> [Band] {
        var result: [Band] = []
        var current: Band?
        for i in 0..<count {
            guard let e = extent(i) else {
                if let c = current { result.append(c) }
                current = nil
                continue
            }
            if var c = current, abs(c.extent.0 - e.0) <= 1, abs(c.extent.1 - e.1) <= 1 {
                c.range = c.range.lowerBound..<(i + 1)
                current = c
            } else {
                if let c = current { result.append(c) }
                current = Band(range: i..<(i + 1), extent: e)
            }
        }
        if let c = current { result.append(c) }

        // Fold slivers (stray black pixels inside a display) into the band before
        // them, so noise doesn't make extra displays; drop slivers with no neighbour.
        let minimum = max(minLength, 1)
        var merged: [Band] = []
        for band in result {
            if band.range.count < minimum, var last = merged.last,
               last.range.upperBound == band.range.lowerBound {
                last.range = last.range.lowerBound..<band.range.upperBound
                last.extent = (min(last.extent.0, band.extent.0), max(last.extent.1, band.extent.1))
                merged[merged.count - 1] = last
            } else {
                merged.append(band)
            }
        }
        return merged.filter { $0.range.count >= minimum }
    }

    /// Pushes edges that are within one sampling step of the framebuffer edge onto it.
    private static func snap(_ rect: CGRect, width: Int, height: Int, step: Int) -> CGRect {
        var r = rect
        if r.minX <= CGFloat(step) { r.size.width += r.minX; r.origin.x = 0 }
        if r.minY <= CGFloat(step) { r.size.height += r.minY; r.origin.y = 0 }
        if CGFloat(width) - r.maxX <= CGFloat(step) { r.size.width = CGFloat(width) - r.minX }
        if CGFloat(height) - r.maxY <= CGFloat(step) { r.size.height = CGFloat(height) - r.minY }
        return r.integral
    }

    /// Left to right, then top to bottom, like the Displays arrangement.
    private static func sorted(_ rects: [CGRect]) -> [CGRect] {
        rects.sorted { a, b in
            abs(a.minX - b.minX) > 40 ? a.minX < b.minX : a.minY < b.minY
        }
    }
}
