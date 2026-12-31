import Foundation
import CoreGraphics
import CryptoKit

/// A PDF's key: its first built-in ID as hex, else the SHA-256 of its bytes; then "-<page count>".
public func pdfID(_ doc: CGPDFDocument, data: Data) -> String {
  var head: String?
  if let ids = doc.fileIdentifier, CGPDFArrayGetCount(ids) > 0 {
    var s: CGPDFStringRef?
    if CGPDFArrayGetString(ids, 0, &s), let s, let bytes = CGPDFStringGetBytePtr(s) {
      let n = CGPDFStringGetLength(s)
      if n > 0 { head = (0..<n).map { String(format: "%02x", bytes[$0]) }.joined() }
    }
  }
  if head == nil { head = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
  return head! + "-\(doc.numberOfPages)"
}

/// One file per question, `<folder>/<pdfID>/<question id>.json`, in the app's own folder and, if picked, a shared
/// one. Every save goes to `local` first. A deleted question stays as a file with `deleted: true` and no turns, so
/// a sync can't bring it back.
public final class ChatStore {
  let local: URL
  public let shared: URL?
  public init(local: URL, shared: URL?) { self.local = local; self.shared = shared }

  static let encoder: JSONEncoder = {
    let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys, .prettyPrinted]; return e
  }()
  static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

  /// Oldest first; a question's number on the page is its index + 1 among that page's questions.
  public func load(_ pdf: String) -> [Question] {
    let mine = read(local, pdf)?.found ?? [:]
    let there = sharedReady.flatMap { read($0, pdf) }, theirs = there?.found ?? [:]
    var all = mine
    for (id, q) in theirs where all[id].map({ q.updatedAt > $0.updatedAt }) ?? true { all[id] = q }
    for (id, q) in all {
      if mine[id].map({ $0.updatedAt < q.updatedAt }) ?? true { try? write(q, pdf, to: local) }
      if let there, !there.waiting.contains(id + ".json"), let s = sharedReady, theirs[id].map({ $0.updatedAt < q.updatedAt }) ?? true { try? write(q, pdf, to: s) }
    }
    return all.values.filter { $0.deleted != true }.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
  }

  public func save(_ q: Question, _ pdf: String) throws {
    try write(q, pdf, to: local)
    if let s = sharedReady { try? write(q, pdf, to: s) }   // shared is a copy: a failure there loses nothing
  }

  public func delete(_ q: Question, _ pdf: String) throws {
    var gone = q
    gone.turns = []; gone.text = ""; gone.deleted = true; gone.updatedAt = max(Date(), q.updatedAt.addingTimeInterval(0.001))
    try save(gone, pdf)
  }

  /// The shared folder, only if it is there (a folder that went away is not recreated here).
  var sharedReady: URL? {
    guard let shared else { return nil }
    var dir: ObjCBool = false
    return FileManager.default.fileExists(atPath: shared.path, isDirectory: &dir) && dir.boolValue ? shared : nil
  }

  func read(_ root: URL, _ pdf: String) -> (found: [String: Question], waiting: Set<String>)? {
    var out: [String: Question] = [:]
    // a damaged file is skipped and left where it is
    let waiting = readFiles(root.appendingPathComponent(pdf, isDirectory: true)) { _, d in
      if let q = try? Self.decoder.decode(Question.self, from: d) { out[q.id] = q }
    }
    return waiting.map { (out, $0) }
  }

  /// Whether iCloud has only the name of a file or folder here: reading it waits for the download, however long that takes.
  static func isInCloud(_ url: URL) -> Bool {
    var s = stat()
    return lstat(url.path, &s) == 0 && s.st_flags & UInt32(SF_DATALESS) != 0
  }
  var inCloud: (URL) -> Bool = ChatStore.isInCloud   // the tests say which

  /// The JSON files of a folder, without those still in iCloud: their names are returned, and whoever merges must not write over
  /// them. nil: the folder itself is still there. The app calls this on the main thread, so it must never wait for a download.
  func readFiles(_ dir: URL, _ each: (String, Data) -> Void) -> Set<String>? {
    if inCloud(dir) { return nil }
    var waiting: Set<String> = []
    coordinate(dir, writing: false) { dir in
      for f in Self.json(dir) {
        if inCloud(f) { waiting.insert(f.lastPathComponent) } else if let d = try? Data(contentsOf: f) { each(f.lastPathComponent, d) }
      }
    }
    return waiting
  }

  private static func json(_ dir: URL) -> [URL] {
    ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }
  }

  private func sharedFolders(_ pdf: String) -> [URL] {
    sharedReady.map { [$0.appendingPathComponent(pdf), $0.appendingPathComponent("Annotations/\(pdf)")] } ?? []
  }

  /// Whether any of a PDF's questions or annotations in the shared folder are still in iCloud.
  public func isWaiting(_ pdf: String) -> Bool { sharedFolders(pdf).contains { inCloud($0) || Self.json($0).contains(where: inCloud) } }

  /// Gets them. It can take minutes, so never on the main thread. Not coordinated: a claim on the folder would hold up a save.
  public func download(_ pdf: String) {
    for dir in sharedFolders(pdf) { for f in Self.json(dir) where inCloud(f) { _ = try? Data(contentsOf: f) } }
  }

  func write(_ q: Question, _ pdf: String, to root: URL) throws {
    let dir = root.appendingPathComponent(pdf, isDirectory: true)
    let data = try Self.encoder.encode(q)
    var failure: Error?
    coordinate(dir.appendingPathComponent(q.id + ".json"), writing: true) { url in
      do {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
      } catch { failure = error }
    }
    if let failure { throw failure }
  }

  func coordinate(_ url: URL, writing: Bool, _ body: (URL) -> Void) {
    var err: NSError?
    let c = NSFileCoordinator()
    if writing { c.coordinate(writingItemAt: url, options: .forReplacing, error: &err, byAccessor: body) }
    else { c.coordinate(readingItemAt: url, options: [], error: &err, byAccessor: body) }
    if err != nil { body(url) }   // coordination refused (e.g. nothing there yet): do it directly
  }
}
