import AppKit

/// Pixel sprites drawn as text grids. One character = one sprite pixel; '.' is transparent.
enum Palette {
    static let colors: [Character: NSColor] = [
        "r": rgb(104, 124, 190),  // rim light
        "b": rgb(38, 48, 92),     // body
        "d": rgb(24, 30, 62),     // body shadow
        "f": rgb(64, 80, 140),    // fin
        "e": rgb(236, 246, 255),  // eye white
        "k": rgb(10, 12, 22),     // pupil
        "t": rgb(244, 240, 226),  // teeth
        "s": rgb(88, 104, 168),   // lantern stalk
        "j": rgb(200, 120, 255),  // jelly
        "J": rgb(240, 200, 255),  // jelly light
    ]

    static func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
    }

    static let lanternCore = rgb(255, 244, 170)
    static let lanternWarn = rgb(255, 170, 80)
    static let text = rgb(255, 240, 190)
    static let dim = rgb(150, 170, 220)
    static let teal = rgb(120, 230, 200)
}

struct Sprite {
    let rows: [[Character]]
    var width: Int { rows.first?.count ?? 0 }
    var height: Int { rows.count }

    init(_ lines: [String]) { rows = lines.map { Array($0) } }

    /// Draws with the top-left at `origin` (flipped view), `px` points per sprite pixel.
    func draw(at origin: CGPoint, px: CGFloat, mirrored: Bool = false, alpha: CGFloat = 1) {
        for (y, row) in rows.enumerated() {
            for (x, c) in row.enumerated() {
                guard let color = Palette.colors[c] else { continue }
                let col = mirrored ? (width - 1 - x) : x
                color.withAlphaComponent(alpha).setFill()
                NSRect(x: origin.x + CGFloat(col) * px, y: origin.y + CGFloat(y) * px, width: px, height: px).fill()
            }
        }
    }
}

enum Sprites {
    static let fishA = Sprite([
        "..........rrrrrr...........",
        ".......rrrbbbbbbrrr........",
        ".....rrbbbbbbbbbbbbrr......",
        "....rbbbbbbbbbbbbbbbbr.....",
        "...rbbbbbbbbbbbbbbeeebr....",
        "r.rbbbbbbbbbbbbbbbekeebr...",
        "rrrbbbbbbbbbbbbbbbeeebbbr..",
        "rfrbbbbbbbbbbbbbbbbbbbrrrr.",
        "rffbbbbbbbbbbbbbbbbbbrt.t.t",
        "rffbbbbbbbbbbbbbbbbbbr.....",
        "rffdbbbbbbbbbbbbbbbbbr..t.t",
        "rfrdbbbbbbbbbbbbbbbbbbrt.t.",
        "rrrddbbbbbbbbbbbbbbbbbbrrrr",
        "r.rdddbbbbbbbbbbbbbbbbbbbr.",
        "....rrddddddffbbbbbbbbbrr..",
        "......rrrrrrfffrrrrrrrr....",
        "............rr.............",
    ])

    /// Second swim frame: the tail flicks.
    static let fishB = Sprite([
            "..........rrrrrr...........",
            ".......rrrbbbbbbrrr........",
            ".....rrbbbbbbbbbbbbrr......",
            "....rbbbbbbbbbbbbbbbbr.....",
            "...rbbbbbbbbbbbbbbeeebr....",
            "..rbbbbbbbbbbbbbbbekeebr...",
            ".rrbbbbbbbbbbbbbbbeeebbbr..",
            "frrbbbbbbbbbbbbbbbbbbbrrrr.",
            "ffrbbbbbbbbbbbbbbbbbbrt.t.t",
            "ffrbbbbbbbbbbbbbbbbbbr.....",
            "ffrdbbbbbbbbbbbbbbbbbr..t.t",
            "frrdbbbbbbbbbbbbbbbbbbrt.t.",
            ".rrddbbbbbbbbbbbbbbbbbbrrrr",
            "..rdddbbbbbbbbbbbbbbbbbbbr.",
            "....rrddddddffbbbbbbbbbrr..",
            "......rrrrrrfffrrrrrrrr....",
            "............rr.............",
        ])

    /// Stalk pixels relative to the fish sprite origin (some sit above it, negative y).
    static let stalk: [(Int, Int)] = [(13, -1), (13, -2), (14, -3), (15, -4), (16, -5), (17, -5), (18, -5),
                                      (19, -5), (20, -4), (21, -3), (22, -2)]
    /// Lantern centre in sprite pixels.
    static let lantern = CGPoint(x: 23, y: 0)

    static let jellyA = Sprite([
        "...JJJJ...",
        ".JJjjjjJJ.",
        "JjjJjjjjjJ",
        "JjjjjjjjjJ",
        "jjjjjjjjjj",
        ".j.j..j.j.",
        ".j..j.j..j",
        "j...j..j.j",
        ".j..j..j..",
        ".j...j....",
    ])
    static let jellyB = Sprite([
        "..........",
        "...JJJJ...",
        ".JJjJjjJJ.",
        "JjjjjjjjjJ",
        "jjjjjjjjjj",
        "j.j..j..jj",
        ".j.j..j.j.",
        ".j..j.j..j",
        "j...j..j..",
        "....j...j.",
    ])
}
