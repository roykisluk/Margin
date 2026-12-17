/// What the Pencil (and, on the Mac, the mouse) does on the page. A finger scrolls and selects in every tool. The laser
/// leaves nothing behind: a red dot and a trail that fades, for showing a page to others.
public enum Tool: String, CaseIterable { case ask, highlight, pen, eraser, laser }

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
