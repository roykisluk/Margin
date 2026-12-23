import UIKit
import PDFKit
import MarginCore

/// A live deck on screen: a Claude Code session on this Mac has it open and rebuilds it as its source changes (`plugin/`).
/// Three times a second it looks at the shared folder: a new build takes the old one's place once the person's hands are
/// off it, and Claude's replies reach their marks. Marks it cannot save are kept and tried again.
@MainActor final class LiveDeck {
  static var root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Margin/Live")

  let id: String, folder: LiveFolder
  unowned let reader: ReaderController
  private(set) var marks: [LiveMark]
  private(set) var replies: [String: LiveReply]
  private(set) var info: LiveInfo?
  private var unsaved: [(mark: LiveMark, picture: Data?, marked: Data?)] = []
  private var problem: String?          // why the last mark could not be saved

  typealias Page = (label: String, text: String)
  private struct Build { let data: Data, pages: [Page] }
  private var shown: Build?
  private var next: Build?              // read, and waiting for a quiet moment
  private var stamp: Date?              // of the last deck.pdf dealt with
  private var reading = false
  private var timer: Timer?

  init(_ id: String, folder: LiveFolder, reader: ReaderController) {
    self.id = id; self.folder = folder; self.reader = reader
    marks = folder.marks()
    replies = folder.replies()
    info = folder.info()
  }

  static func hears(_ i: LiveInfo?) -> Bool { i.map { Date().timeIntervalSince($0.beat) < 6 } ?? false }
  var listening: Bool { Self.hears(info) }

  /// The deck was opened (not merely rebuilt); `data` is the build on screen.
  func opened(_ data: Data) {
    Task {
      let pages = await Task.detached { Self.pages(data) ?? [] }.value
      shown = Build(data: data, pages: pages)
    }
    timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    render()
  }

  func close() { timer?.invalidate(); timer = nil; reader.marks.lit = [] }

  // MARK: looking at the folder

  // ponytail: every reply is read at each look; a deck has tens of marks. Watch the folder if it ever has thousands.
  private func look() {
    for u in unsaved { save(u.mark, u.picture, u.marked) }
    let r = folder.replies(), i = folder.info()
    if r != replies { replies = r; reader.liveMarks.refresh() }
    if let i { info = i }                // a damaged one is read again at the next look
    if let i, i.beat.timeIntervalSince1970 < 1 {   // live mode was ended: what is done needs no dot any more
      for var m in marks where m.cleared != true && state(m) == "done" { m.cleared = true; save(m) }
    }
    readBuild()
    if let n = next, !reader.busy, !reader.typing { next = nil; put(n) }
    render()
  }

  private func readBuild() {
    guard let shown, !reading, let now = modified(), now != stamp else { return }
    reading = true
    let url = folder.pdf, last = (next ?? shown).data
    Task {
      let build = await Task.detached { () -> (same: Bool, build: Build?) in
        guard let data = try? Data(contentsOf: url) else { return (false, nil) }
        return data == last ? (true, nil) : (false, Self.pages(data).map { Build(data: data, pages: $0) })
      }.value
      reading = false
      if let b = build.build { next = b }
      if build.same || build.build != nil { stamp = now }   // one that does not open is left for the next look
    }
  }

  private func modified() -> Date? {
    try? FileManager.default.attributesOfItem(atPath: folder.pdf.path)[.modificationDate] as? Date
  }

  /// The new build in the old one's place; ink, highlights, marks and the place go along with their pages.
  private func put(_ n: Build) {
    guard reader.live === self, let old = shown, let doc = PDFDocument(data: n.data) else { return }
    reader.marks.lit = []
    reader.marks.flush()
    let map = livePageMap(old.pages, n.pages)
    func to(_ p: Int) -> Int { p < map.count ? map[p] : min(p, n.pages.count - 1) }
    let clicks = liveClicks(n.pages.map(\.label))
    reader.movePages(id: id, map: to)
    for (i, var m) in marks.enumerated() {
      m.page = to(m.page); m.label = n.pages[m.page].label; m.click = clicks[m.page]
      if m != marks[i] { save(m) }
    }
    shown = n
    reader.replace(doc, page: to)
    reader.liveMarks.refresh()
    light(old, n, to)
  }

  /// What changed on the pages in view is lit for 2 seconds. The pictures are made from the files, off the main thread.
  private func light(_ old: Build, _ new: Build, _ to: (Int) -> Int) {
    let seen = Set(reader.pdfView.visiblePages.compactMap { reader.pdfView.document?.index(for: $0) })
    let pairs = old.pages.indices.map { ($0, to($0)) }.filter { seen.contains($0.1) }
    let a = old.data, b = new.data
    Task {
      let parts = await Task.detached { () -> [(page: Int, rect: MarkRect)] in
        guard let a = PDFDocument(data: a), let b = PDFDocument(data: b) else { return [] }
        return pairs.flatMap { i, j -> [(page: Int, rect: MarkRect)] in
          guard let p = a.page(at: i).flatMap({ pageImage($0) }), let q = b.page(at: j).flatMap({ pageImage($0) }) else { return [] }
          return changedRects(p, q).map { (j, $0) }
        }
      }.value
      guard shown?.data == b, reader.live === self, !parts.isEmpty else { return }   // no newer build came in meanwhile
      reader.marks.lit = parts
      try? await Task.sleep(for: .seconds(2))
      if shown?.data == b { reader.marks.lit = [] }
    }
  }

  nonisolated static func pages(_ data: Data) -> [Page]? {
    guard let d = PDFDocument(data: data), d.pageCount > 0 else { return nil }
    return (0..<d.pageCount).map { (d.page(at: $0)?.label ?? "", d.page(at: $0)?.string ?? "") }
  }

  // MARK: marks

  /// Saves a new mark, or one with a new message or place. A failure keeps it here, says so on the bar and tries again.
  func send(_ m: LiveMark, picture: Data, marked: Data) { save(m, picture, marked); render() }

  func save(_ m: LiveMark, _ picture: Data? = nil, _ marked: Data? = nil) {
    if let i = marks.firstIndex(where: { $0.id == m.id }) { marks[i] = m } else { marks.append(m) }
    let waiting = unsaved.first { $0.mark.id == m.id }   // its pictures were not saved either
    unsaved.removeAll { $0.mark.id == m.id }
    let p = picture ?? waiting?.picture, q = marked ?? waiting?.marked
    do { try folder.save(m, picture: p, marked: q) } catch {
      unsaved.append((m, p, q))
      problem = error.localizedDescription
    }
    reader.liveMarks.refresh()
  }

  func state(_ m: LiveMark) -> String { liveState(m, replies[m.id]) }

  // MARK: the bar

  private func render() {
    guard reader.live === self else { return }
    let bar = reader.editBar
    if !unsaved.isEmpty {
      bar.show("A mark is not saved yet: \(problem ?? "") Trying again.", busy: true, button: nil, tap: {})
    } else if !listening {
      bar.show("Claude is not listening. Marks wait here.", busy: false, button: nil, tap: {})
    } else if let e = info?.error {
      bar.show("The deck does not build: \(e.split(separator: "\n").first ?? "")", busy: false, button: nil, tap: { [weak self] in self?.read(e) })
    } else { bar.isHidden = true }
  }

  private func read(_ error: String) {
    guard reader.presentedViewController == nil else { return }
    let a = UIAlertController(title: "The deck does not build", message: error, preferredStyle: .alert)
    a.addAction(UIAlertAction(title: "OK", style: .default))
    reader.present(a, animated: true)
  }
}
