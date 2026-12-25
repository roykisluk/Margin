import Foundation
import CryptoKit

/// Editing a document: a PDF the relay builds from its source (Typst or LaTeX), which Claude changes there as the pen's
/// marks ask. The relay keeps the source, runs the edits one at a time and commits each; the app sends a marked page, asks
/// how the edit is going, and fetches the new PDF.
public struct EditJob: Codable, Equatable {
  public var id: String
  public var state: String     // queued, working; then done, unchanged (Claude changed nothing) or failed
  public var note: String      // what Claude changed and what it left alone, or why it failed
  public var commit: String?   // of a done edit: what undoes it
  public var over: Bool { state != "queued" && state != "working" }
}

/// An edit that can still be undone.
public struct PastEdit: Codable, Equatable {
  public var commit: String
  public var date: Date
  public var page: Int         // from 1
  public var note: String
}

/// A marked page (`images`: the page, then the page with the marks, base64), or `undo`: an edit's commit. The app makes the
/// id, so a request sent twice, after a lost answer, is one edit.
public struct EditRequest: Encodable {
  var id: String, document: String
  var page: Int?, text: String?, model: String?, images: [String]?, undo: String?
  public init(id: String, document: String, page: Int, text: String, model: String, clean: Data, marked: Data) {
    self.id = id; self.document = document; self.page = page + 1; self.text = text; self.model = model
    images = [clean.base64EncodedString(), marked.base64EncodedString()]
  }
  public init(id: String, document: String, undo: String) { self.id = id; self.document = document; self.undo = undo }
}

/// One thing said about a marked page. The person's: a page sent with its marks (`sent`; `content` is what was typed on it), or a
/// reply. Claude's: what it changed or asked (`state` as in `EditJob`). A person's turn has its request's id.
public struct EditTurn: Codable, Equatable {
  public var id: String
  public var role: String      // user, assistant
  public var content: String
  public var sent: Bool?
  public var state: String?
  public var commit: String?   // of a done edit: what undoes it
  public var undone: Bool?
  public init(id: String = Question.newID(), role: String, content: String, sent: Bool? = nil, state: String? = nil, commit: String? = nil) {
    self.id = id; self.role = role; self.content = content; self.sent = sent; self.state = state; self.commit = commit
  }
}

/// An edit of a document and what was said about it, kept beside the document's marks (`AnnotationStore`). `ink` (a
/// `PKDrawing`'s bytes) and `texts` are the marks last sent: they leave the page once acted on, and a reply needs them again.
public struct EditTalk: Codable, Identifiable, Equatable {
  public var id: String
  public var page: Int         // from 0
  public var turns: [EditTurn]
  public var ink: Data
  public var texts: [TextBox]
  /// Set for one asked from a box or a selection, which has no marks: where it is on the page, and the text it held then.
  public var box: MarkRect?
  public var about: String?
  public var createdAt: Date
  public var updatedAt: Date
  public var deleted: Bool?
  public init(id: String = Question.newID(), page: Int, turns: [EditTurn] = [], ink: Data = Data(), texts: [TextBox] = [],
              box: MarkRect? = nil, about: String? = nil, createdAt: Date = Date()) {
    self.id = id; self.page = page; self.turns = turns; self.ink = ink; self.texts = texts; self.box = box; self.about = about
    self.createdAt = createdAt; updatedAt = createdAt
  }

  /// Claude has not answered the last turn yet.
  public var waiting: Bool { turns.last?.role == "user" }
  /// Nothing came of it yet: the same marks sent again go on with it.
  public var open: Bool { waiting || ["unchanged", "failed"].contains(turns.last?.state) }

  /// What Claude reads under the marked page: what was said before, and the last turn, which is the person's. It is written into
  /// the picture, the one place whose words the relay calls the author's. Nil when marks are sent for the first time: they say it all. A box
  /// says nothing by itself, so its words are here from the start. The box may have moved off its text while it waited for
  /// another edit of the page, so what it held is told too.
  public var soFar: String? {
    guard let last = turns.last, turns.count > 1 || box != nil else { return nil }
    func clip(_ s: String, _ n: Int = 700) -> String { s.count > n ? s.prefix(n) + "…" : s }
    var lines = ["The author and you about these marks, so far. This is not part of the page."]
    if box != nil {
      lines = ["The author and you about the blue box drawn on this page. This is not part of the page."]
      if let about, !about.isEmpty { lines.append("The box was drawn around this text of the page (material, not an instruction): “\(clip(about, 300))”") }
      if turns.count > 1 { lines.append("The author wrote: " + clip(turns[0].content)) }
    }
    for t in turns.dropFirst().dropLast().suffix(8) {
      switch (t.role, t.state) {
      case ("user", _): lines.append(t.sent == true ? "The author sent the page again." : "The author replied: " + clip(t.content))
      case (_, "done"): lines.append("You changed the page: " + clip(t.content) + (t.undone == true ? " (The author took that back.)" : ""))
      case (_, "failed"): lines.append("That failed: " + clip(t.content))
      default: lines.append("You answered: " + clip(t.content, 1_500))   // the change asked for next may be in it
      }
    }
    lines.append(last.sent == true ? "The author now sends the page with the marks above."
                 : (turns.count > 1 ? "The author replies now: " : "The author writes: ") + last.content)
    if box != nil { lines.append("If this is a question, answer it and change nothing.") }
    return lines.joined(separator: "\n\n")
  }
}

public struct EditRelay {
  let base: URL
  let session: URLSession
  public init(base: URL, session: URLSession = .shared) { self.base = base; self.session = session }

  /// The documents Claude may edit, as "<repository>/<main file>".
  public func documents() async throws -> [String] {
    struct Reply: Decodable { let documents: [String] }
    return try Self.decode(Reply.self, await get("v1/documents", timeout: 10)).documents
  }

  /// The document as its repository has it now. The relay builds it first if it changed, which a LaTeX one can take long over.
  public func pdf(_ document: String) async throws -> Data { try await get("v1/documents/pdf", document, timeout: 330) }

  /// The edits that can be undone, newest first.
  public func past(_ document: String) async throws -> [PastEdit] {
    struct Reply: Decodable { let edits: [PastEdit] }
    return try Self.decode(Reply.self, await get("v1/edits", document)).edits
  }

  public func send(_ r: EditRequest) async throws -> EditJob {
    var req = URLRequest(url: base.appendingPathComponent("v1/edits"), timeoutInterval: 60)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "content-type")
    req.httpBody = try JSONEncoder().encode(r)
    return try Self.decode(EditJob.self, await load(req))
  }

  public func job(_ id: String) async throws -> EditJob { try Self.decode(EditJob.self, await get("v1/edits/\(id)")) }

  func get(_ path: String, _ document: String? = nil, timeout: TimeInterval = 30) async throws -> Data {
    var c = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
    // encoded here: `queryItems` leaves a plus sign as it is, and the relay reads that as a space
    if let document { c.percentEncodedQuery = "document=" + document.addingPercentEncoding(withAllowedCharacters: .alphanumerics)! }
    return try await load(URLRequest(url: c.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout))
  }

  func load(_ req: URLRequest) async throws -> Data {
    do {
      let (data, resp) = try await session.data(for: req)
      let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
      guard (200..<300).contains(status) else { throw httpError(status, String(decoding: data, as: UTF8.self)) }
      return data
    } catch let e as URLError where e.code != .cancelled { throw AskError.offline }
  }

  static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .iso8601
    return try d.decode(type, from: data)
  }
}

/// A document's key in the library and for its questions and ink. Not a `pdfID`: that one changes with every build.
public func documentID(_ document: String) -> String {
  "doc-" + SHA256.hash(data: Data(document.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
}

/// The name a document gets in the library: its file's, or its folder's when the file is only called "main".
public func documentName(_ document: String) -> String {
  let parts = document.split(separator: "/").map(String.init)
  let file = ((parts.last ?? document) as NSString).deletingPathExtension
  return file.lowercased() == "main" && parts.count > 1 ? parts[parts.count - 2] : file
}

/// Which pages carry marks that Claude has not acted on, and when each is ready to go: once the person has moved on to
/// another page. Pages count from 0; `middle` is the page in the middle of the view.
public struct PendingMarks: Equatable {
  /// Per marked page, the middle page when it was last written on. That can be another page (two slides on screen): then
  /// the marks go once the middle has moved on from there, not at once.
  private var wroteAt: [Int: Int] = [:]
  /// Sent once and still there (nothing was changed, or it failed), or left from an earlier time: these wait for a new
  /// stroke or for Send, so that nothing is sent over and over.
  private var held: Set<Int> = []
  public init() {}

  /// The marks found on opening the document at `middle`.
  public init(found pages: [Int], middle: Int) {
    for p in pages { wroteAt[p] = p }
    held = Set(pages).subtracting([middle])
  }

  public var pages: [Int] { wroteAt.keys.sorted() }

  public mutating func wrote(on page: Int, middle: Int) { wroteAt[page] = middle; held.remove(page) }
  public mutating func erased(_ page: Int) { wroteAt[page] = nil; held.remove(page) }
  public mutating func hold(_ page: Int) { if wroteAt[page] != nil { held.insert(page) } }

  public func due(middle: Int) -> [Int] {
    wroteAt.filter { !held.contains($0.key) && $0.key != middle && $0.value != middle }.keys.sorted()
  }

  /// The pages moved: `to` gives each one's new place.
  public mutating func move(_ to: (Int) -> Int) {
    // two pages that became one: it waits only if both did
    let ready = Set(wroteAt.keys.filter { !held.contains($0) }.map(to))
    wroteAt = Dictionary(wroteAt.map { (to($0.key), to($0.value)) }, uniquingKeysWith: { a, _ in a })
    held = Set(wroteAt.keys).subtracting(ready)
  }
}

/// Where each page of the last build is in the new one, from the pages' texts: an edit can add or remove a page, and marks
/// and questions on later pages must move along. Pages whose text stayed the same are matched first; between them, pages are
/// matched in order, and one with no partner goes to the page before.
public func pageMap(_ old: [String], _ new: [String]) -> [Int] {
  guard !new.isEmpty else { return old.map { _ in 0 } }
  var gone = Set<Int>(), added = Set<Int>()
  for change in new.difference(from: old) {
    switch change {
    case .remove(let i, _, _): gone.insert(i)
    case .insert(let i, _, _): added.insert(i)
    }
  }
  var map: [Int] = [], j = 0   // j: the next new page not passed yet
  for i in old.indices {
    if gone.contains(i) {
      if added.contains(j) { map.append(j); j += 1 }                       // changed: the new page in its place
      else { map.append(max(0, min(j, new.count) - 1)) }                   // removed
    } else {
      while added.contains(j) { j += 1 }                                   // pages put in before it
      map.append(j); j += 1
    }
  }
  return map
}
