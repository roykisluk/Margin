import CoreGraphics

/// What the Pencil (and, on the Mac, the mouse) does on the page. A finger scrolls and selects in every tool. The laser
/// leaves nothing behind: a red dot and a trail that fades, for showing a page to others.
public enum Tool: String, CaseIterable { case ask, highlight, pen, text, eraser, laser }

/// The current tool and the one before it: the Pencil's double tap goes back and forth between the two.
public struct ToolHistory {
  public private(set) var current: Tool
  private var previous: Tool?
  public init(_ t: Tool = .ask) { current = t }

  public mutating func pick(_ t: Tool) {
    guard t != current else { return }
    previous = current
    current = t
  }

  public mutating func back() { if let p = previous { pick(p) } }
}

/// What a letter picks: a tool, or a shape that a drag draws (on a live deck a mark for Claude, elsewhere ink).
public enum Pick: Equatable { case tool(Tool), shape(LiveShape) }

/// The one list of letters, in the Tools menu's order: the keys, that menu and the cheat sheet all read it.
public func picks(live: Bool) -> [(key: Character, pick: Pick)] {
  live ? [("a", .shape(.arrow)), ("l", .shape(.line)), ("d", .shape(.draw)), ("c", .shape(.circle)), ("b", .shape(.box)),
          ("t", .tool(.text)), ("h", .tool(.highlight)), ("e", .tool(.eraser)), ("k", .tool(.laser))]
       : [("b", .tool(.ask)), ("h", .tool(.highlight)), ("d", .tool(.pen)), ("a", .shape(.arrow)), ("l", .shape(.line)),
          ("c", .shape(.circle)), ("t", .tool(.text)), ("e", .tool(.eraser)), ("k", .tool(.laser))]
}

/// What a key picks. `key` is the key's place on the keyboard (its USB number, A is 4), which counts when a keyboard that is
/// not Latin is on, as after a Hebrew note.
public func pick(typed: String, key: Int, live: Bool) -> Pick? {
  var letter = typed.lowercased().first
  if letter?.isASCII != true { letter = (4...29).contains(key) ? Character(UnicodeScalar(UInt8(97 + key - 4))) : nil }
  return picks(live: live).first { $0.key == letter }?.pick
}

/// The way a pen goes to draw an arrow, a line or a circle in one stroke, from where the drag began to where it ended; `head`:
/// how long the arrow's two short lines are. Ink runs a smooth curve near its points, so an end or a corner is given three times.
public func penPath(_ s: LiveShape, from a: CGPoint, to b: CGPoint, head: CGFloat) -> [CGPoint] {
  if s == .circle {
    let c = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), n = 48
    return (0..<n + 3).map { i in
      let t = 2 * CGFloat.pi * CGFloat(i) / CGFloat(n)
      return CGPoint(x: c.x + (b.x - a.x) / 2 * cos(t), y: c.y + (b.y - a.y) / 2 * sin(t))
    }
  }
  var corners = [a, b]
  if s == .arrow {
    let angle = atan2(b.y - a.y, b.x - a.x)
    let side = { (d: CGFloat) in CGPoint(x: b.x - head * cos(angle + d), y: b.y - head * sin(angle + d)) }
    corners += [side(-0.45), b, side(0.45)]
  }
  return corners.flatMap { [$0, $0, $0] }
}
