import CoreGraphics

/// What the Pencil (and, on the Mac, the mouse) does on the page. A finger scrolls and selects in every tool. The laser
/// leaves nothing behind: a red dot and a trail that fades, for showing a page to others.
public enum Tool: String, CaseIterable { case ask, highlight, strike, pen, text, dictate, eraser, laser }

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
          ("t", .tool(.text)), ("h", .tool(.highlight)), ("s", .tool(.strike)), ("e", .tool(.eraser)), ("k", .tool(.laser))]
       : [("b", .tool(.ask)), ("h", .tool(.highlight)), ("s", .tool(.strike)), ("d", .tool(.pen)), ("a", .shape(.arrow)), ("l", .shape(.line)),
          ("c", .shape(.circle)), ("t", .tool(.text)), (dictationKey, .tool(.dictate)), ("e", .tool(.eraser)), ("k", .tool(.laser))]
}

/// What a key picks. `key`: as in `letter`.
public func pick(typed: String, key: Int, live: Bool) -> Pick? {
  let l = letter(typed: typed, key: key)
  return picks(live: live).first { $0.key == l }?.pick
}

/// The letter of a key. `key` is the key's place on the keyboard (its USB number, A is 4), which counts when a keyboard that is
/// not Latin is on, as after a Hebrew note.
public func letter(typed: String, key: Int) -> Character? {
  if let l = typed.lowercased().first, l.isASCII { return l }
  return (4...29).contains(key) ? Character(UnicodeScalar(UInt8(97 + key - 4))) : nil
}

/// Picks Dictate in a paper. On a live deck, where that is no tool, it starts a spoken note at once; everywhere it stops dictation.
public let dictationKey: Character = "v"

/// A phrase that was heard, as it goes in after `before` (nil: at the start): a space between them, but none before a full stop.
/// Never a line break, which would send a note.
public func dictated(_ phrase: String, after before: Character?) -> String {
  let line = phrase.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  guard let b = before, !b.isWhitespace, let f = line.first, !".,;:!?…)".contains(f) else { return line }
  return " " + line
}

/// What a finger's tap on the page does, whatever tool the Pencil has. `bars`: nothing of its own, so in Text and Dictate a finger does as the
/// Pencil does.
public enum FingerTap: String, CaseIterable { case bars, dictate, ask, text }

/// What one finger's drag does to the page: nothing, up and down only, or every way. Two fingers always move and zoom it.
public enum FingerDrag: String, CaseIterable { case none, scroll, free }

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
