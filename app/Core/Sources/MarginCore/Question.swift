import Foundation

/// One turn of a chat, in the shape tree.js reads. A user turn's parent is the assistant turn it was asked from
/// (nil: from the marked area); an assistant turn's parent is its user turn.
public struct Turn: Codable, Equatable {
  public var id: String
  public var role: String
  public var content: String
  public var parent: String?
  public var quote: String?
  public var model: String?
  public var incomplete: Bool?
  public init(id: String, role: String, content: String, parent: String? = nil, quote: String? = nil,
              model: String? = nil, incomplete: Bool? = nil) {
    self.id = id; self.role = role; self.content = content; self.parent = parent
    self.quote = quote; self.model = model; self.incomplete = incomplete
  }
}

/// Fractions of the page as shown (after rotation), from its top left.
public struct MarkRect: Codable, Equatable {
  public var x, y, w, h: Double
  public init(x: Double, y: Double, w: Double, h: Double) { self.x = x; self.y = y; self.w = w; self.h = h }

  /// The whole page: what a call is about.
  public static let page = MarkRect(x: 0, y: 0, w: 1, h: 1)

  /// The same place in fractions of the page as shown, with room to write (`room`: a share of its width) on both sides.
  public func shown(room: Double) -> MarkRect {
    MarkRect(x: (x + room) / (1 + 2 * room), y: y, w: w / (1 + 2 * room), h: h)
  }
}

public struct Question: Codable, Identifiable, Equatable {
  public var id: String
  public var page: Int            // from 0
  public var rect: MarkRect
  public var text: String         // the marked text, possibly empty
  public var turns: [Turn]
  public var createdAt: Date
  public var updatedAt: Date
  public var deleted: Bool?
  public init(id: String = Question.newID(), page: Int, rect: MarkRect, text: String, turns: [Turn] = [],
              createdAt: Date = Date(), updatedAt: Date? = nil, deleted: Bool? = nil) {
    self.id = id; self.page = page; self.rect = rect; self.text = text; self.turns = turns
    self.createdAt = createdAt; self.updatedAt = updatedAt ?? createdAt; self.deleted = deleted
  }
  /// Same form as tree.js's newId.
  public static func newID() -> String {
    "t" + String(Int(Date().timeIntervalSince1970 * 1000), radix: 36) + String(UUID().uuidString.lowercased().prefix(4))
  }
}
