import UIKit
import PDFKit
import PencilKit
import MarginCore

/// Edit mode, on for a document the relay builds (`Recent.document`): the pen's marks, the typed texts and the struck-out words on a page are changes to make. Once
/// the person moves on to another page, or taps Send, the page goes to the relay with its marks; Claude changes the
/// source there, and the new PDF takes the old one's place, with the marks it acted on gone. Marks can be written on
/// other pages meanwhile. Pages go one at a time, in the order sent. It outlives the PDF's time on screen: an edit under
/// way when the person goes back to the library is finished and saved. Every page sent starts a talk (`EditTalk`), or goes on with
/// the one its marks belong to; it is listed in the column, where the person can write back.
@MainActor final class Editor {
  /// One request: a page's marks, or an edit to undo.
  struct Round {
    var id = Question.newID()       // that of its turn in `talk`
    var talk: String?
    var page: Int?
    var marks: Set<String> = []   // the ones sent, strokes and texts: what was written or changed since stays
    var undoes: String?
    var request: ((String) throws -> EditRequest)?   // nil: sent before Margin was closed; only its answer is asked for
  }
  /// What the bar says about the last round.
  struct Result { let text: String; var page: Int?; let commit: String?; let state: String; var talk: String? }
  private(set) var talks: [EditTalk] = []   // oldest first

  let document: String, id: String
  unowned let reader: ReaderController
  let relay: EditRelay
  private(set) var pending = PendingMarks()
  private var rounds: [Round] = []
  private var again: Set<Int> = []   // Send was tapped while these pages' marks were on their way: they go next
  private var texts: [String]?       // the shown build's pages, to find each one again in the next
  private var builds = 0             // how many have been put in place
  private var result: Result?
  private var place: (size: CGSize, middle: Int)?   // the page in the middle, and the view's size at that time
  private var soon: DispatchWorkItem?, fade: DispatchWorkItem?
  private var asking = false         // for a newer build
  /// Each talk's page with its marks as Claude last got it: a later page's note may lean on it when the page itself has changed.
  private var seen: [String: Data] = [:]
  /// Notes sent longer ago than this are of another sitting.
  static let sitting: TimeInterval = 3 * 3600

  static var auto: Bool {   // send when the page is turned
    get { UserDefaults.standard.object(forKey: "editAuto") as? Bool ?? true }
    set { UserDefaults.standard.set(newValue, forKey: "editAuto") }
  }
  /// The relay runs the newest model of that name. Sonnet unless changed: the wait between a mark and its change is short.
  static var model: String {
    get { UserDefaults.standard.string(forKey: "editModel") ?? "sonnet" }
    set { UserDefaults.standard.set(newValue, forKey: "editModel") }
  }

  init(_ document: String, reader: ReaderController, relay: EditRelay) {
    self.document = document
    self.reader = reader
    self.relay = relay
    id = documentID(document)
  }

  static func file(_ id: String) -> URL { ReaderController.documents.appendingPathComponent("\(id).pdf") }
  var showing: Bool { reader.current?.id == id }

  // MARK: marks

  /// The document was opened (not merely rebuilt): what was marked before, and whether its repository has a newer build.
  func opened() {
    if rounds.isEmpty { pending = PendingMarks(found: (0..<(reader.pdfView.document?.pageCount ?? 0)).filter(marked), middle: reader.middlePage ?? 0) }
    reloadTalks()
    for t in talks where t.waiting && !rounds.contains(where: { $0.id == t.turns.last?.id }) {
      add(Round(id: t.turns.last!.id, talk: t.id, page: t.page, marks: Self.keys(t)))
    }
    render()
    refresh()
  }

  // MARK: what was said

  func reloadTalks() {
    talks = reader.annotations.load(id).edits
    guard showing else { return }
    reader.sidebar.reload()
    reader.showTalk()
  }

  private func keep(_ t: EditTalk) {
    var t = t
    t.updatedAt = max(Date(), t.updatedAt)
    try? reader.annotations.save(t, id)
    reloadTalks()
  }

  func forget(_ t: EditTalk) {
    guard !t.waiting else { return }
    try? reader.annotations.delete(t, id)
    reloadTalks()
  }

  /// One edit of a page at a time: the next would be about a page that is changing.
  func canReply(_ t: EditTalk) -> Bool { !t.waiting && !rounds.contains { $0.page == t.page } }

  /// The page as it is now, with the marks the talk is about (they are gone from the page after a done edit) and any newer ones.
  func reply(_ id: String, _ text: String) {
    guard showing, var t = talks.first(where: { $0.id == id }), canReply(t) else { return }
    if t.box != nil {   // about a box: the page's marks are not part of it
      t.turns.append(EditTurn(role: "user", content: text))
      return go(t)
    }
    reader.texts.end()
    reader.marks.flush()
    let (now, typed) = marks(on: t.page), here = Set(now.strokes.map(Self.key))
    var ink = (try? PKDrawing(data: t.ink)) ?? PKDrawing()
    ink.strokes.removeAll { here.contains(Self.key($0)) }
    go(t, EditTurn(role: "user", content: text), ink.appending(now), t.texts.filter { o in !typed.contains { $0.id == o.id } } + typed)
  }

  /// Something said in a call about a page, which goes with the marks that are on it now; `talk`: the one the call is in, if this goes on with it.
  /// Returns the talk it went to.
  func say(_ page: Int, _ words: String, talk id: String?) -> String? {
    if let q = reader.chat, q.page == page, q.turns.isEmpty {   // about the box just drawn
      reader.change(parent: nil, words, quote: nil)
      return reader.talk
    }
    let (drawing, texts) = marks(on: page), bare = drawing.strokes.isEmpty && texts.isEmpty
    let t = talks.first { $0.id == id && $0.page == page && canReply($0) && ($0.box == nil || bare) } ?? EditTalk(page: page)
    if t.box != nil { reply(t.id, words) } else { go(t, EditTurn(role: "user", content: words), drawing, texts) }
    return t.id
  }

  /// An edit of this page is under way or waits its turn.
  func busy(_ page: Int) -> Bool { rounds.contains { $0.page == page } }

  /// What was typed for a box or a selection, as a change to make (`after`: what was asked and answered about it before).
  /// Marks waiting on the page stay as they are, unless it is about the whole page. Returns the talk it starts.
  func ask(_ q: Question, _ text: String, after: [EditTurn]) -> String {
    if q.rect == .page {   // about the whole page: as a note on it, with its marks
      reader.texts.end()
      reader.marks.flush()
      let t = EditTalk(page: q.page, turns: after), (drawing, texts) = marks(on: q.page)
      go(t, EditTurn(role: "user", content: text), drawing, texts)
      return t.id
    }
    let t = EditTalk(page: q.page, turns: after + [EditTurn(role: "user", content: text)], box: q.rect, about: q.text)
    go(t)
    return t.id
  }

  /// Sends a talk about a box.
  private func go(_ t: EditTalk) {
    keep(t)
    add(Round(id: t.turns.last!.id, talk: t.id, page: t.page) { [unowned self] in try request($0, t, room: 0) })
  }

  /// A round's request, made when its turn comes and not when it was asked for: an edit before it may have changed the page, or moved
  /// it, and the note may lean on what became of an earlier page's. From the file, so also with the document closed. `room`:
  /// what the page had beside it when it was sent.
  private func request(_ id: String, _ asked: EditTalk, room: CGFloat) throws -> EditRequest {
    let t = talks.first { $0.id == asked.id } ?? asked, drawing = (try? PKDrawing(data: t.ink)) ?? PKDrawing()
    let notes = earlier(than: t.page)
    guard let doc = PDFDocument(url: Self.file(self.id)), let page = Self.page(t.page, of: doc, room: room),
          let (clean, marked) = Self.pictures(page, below: (t.soFar.map { [.words($0)] } ?? []) + notes.flatMap(\.strip),
                                              encode: { $0.jpegData(compressionQuality: 0.85) },
                                              marks: { Self.draw(drawing, t.texts, t.box, $0, $1, room: room) })
    else { throw AskError.other("Margin could not draw the page for Claude.") }
    seen[t.id] = Self.noted(page, drawing, t.texts, t.box, room: room)
    #if DEBUG
    Self.sent = "page \(t.page + 1): " + (t.box != nil ? "a box" : "\(drawing.strokes.count) strokes, texts: " + t.texts.map(\.text).joined(separator: " | "))
      + (t.soFar.map { "\n" + $0 } ?? "") + notes.map { "\n" + $0.note.title + "\n" + $0.note.text }.joined()
    try? marked.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("marked.jpg"))
    #endif
    return EditRequest(id: id, document: document, page: t.page, text: page.string ?? "", model: Self.model, clean: clean, marked: marked)
  }

  /// The notes on the pages before this one that it may lean on ("same"), with their marks as Claude got them, or as they are now.
  /// Handwriting is read from a picture, so its words alone would not do.
  private func earlier(than page: Int) -> [(note: EarlierNote, strip: [Below])] {
    if showing { reader.marks.flush() }
    let saved = reader.annotations.load(id)   // not `reader.marks`: another document may be shown
    let marked = Set(saved.ink.filter { !$0.value.data.isEmpty }.keys).union(saved.texts.map(\.page))
      .union(saved.highlights.filter { $0.strike == true }.map(\.page))
    let notes = earlierNotes(before: page, marked: marked, talks: talks, since: Date(timeIntervalSinceNow: -Self.sitting))
    guard !notes.isEmpty, let doc = PDFDocument(url: Self.file(id)) else { return [] }
    return notes.enumerated().compactMap { i, n in
      let ink = n.talk?.ink ?? saved.ink[n.page]?.data ?? Data(), texts = n.talk?.texts ?? saved.texts.filter { $0.page == n.page }
      var drawing = (try? PKDrawing(data: ink)) ?? PKDrawing()
      if n.talk == nil { drawing = Self.struck(saved.highlights, n.page, doc.page(at: n.page), room: 0, on: drawing) }
      let room = n.talk?.box == nil ? reader.marks.room : 0
      guard let data = n.talk.flatMap({ seen[$0.id] })
              ?? Self.page(n.page, of: doc, room: room).flatMap({ Self.noted($0, drawing, texts, n.talk?.box, room: room) }),
            let picture = UIImage(data: data) else { return nil }
      return (n, (i == 0 ? [.words(EarlierNote.heading)] : []) + [.words(n.title), .picture(picture), .words(n.text)])
    }
  }

  private static func page(_ i: Int, of doc: PDFDocument, room: CGFloat) -> PDFPage? {
    guard let p = doc.page(at: i) else { return nil }
    if room > 0 { ReaderController.widen(p, crop: p.bounds(for: .cropBox), media: p.bounds(for: .mediaBox), by: room) }
    return p
  }

  /// The last thing the person said, sent once more.
  private func again(_ id: String) {
    guard let t = talks.first(where: { $0.id == id }), let u = t.turns.last(where: { $0.role == "user" }) else { return }
    if u.sent == true { send(t.page, asked: true) } else { reply(id, u.content) }
  }

  private func marks(on page: Int) -> (PKDrawing, [TextBox]) {
    let ink = reader.marks.ink[page].flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
    return (Self.struck(reader.marks.highlights, page, reader.pdfView.document?.page(at: page), room: reader.marks.room, on: ink),
            reader.marks.texts.filter { $0.page == page })
  }

  /// A page's ink with its strikethroughs as strokes of the pen: for Claude, and in a talk, they are ink from here on. An `EditTalk`
  /// needs no new field for them, which an older version would drop. `room`: what `page` was widened by.
  private static func struck(_ all: [Highlight], _ i: Int, _ page: PDFPage?, room: CGFloat, on ink: PKDrawing) -> PKDrawing {
    guard let page else { return ink }
    let b = page.bounds(for: .cropBox), turned = page.rotation % 180 != 0
    let W = (turned ? b.height : b.width) / (1 + 2 * room), H = turned ? b.width : b.height
    return ink.appending(PKDrawing(strokes: all.filter { $0.strike == true && $0.page == i }.flatMap { h in
      h.rects.map(\.struck).map { r in
        let y = (r.y + r.h / 2) * H, thick = max(r.h * H, 3.2)   // the pen of width 2.5: PencilKit draws a thinner stroke so pale that it is hard to see
        let points = penPath(.line, from: CGPoint(x: r.x * W, y: y), to: CGPoint(x: (r.x + r.w) * W, y: y), head: 0).enumerated().map { n, p in
          PKStrokePoint(location: p, timeOffset: Double(n) * 0.01, size: CGSize(width: thick, height: thick), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: ReaderController.uiColor(h.color, ink: true)), path: PKStrokePath(controlPoints: points, creationDate: h.createdAt))
      }
    }))
  }

  /// The document as its repository has it now, if that is not what is shown: asked for when it is opened and on coming back to
  /// the app. With no connection the last copy stays, and the card says so.
  func refresh() {
    guard !asking, rounds.isEmpty else { return }
    asking = true
    let had = builds
    Task {
      defer { asking = false }
      do {
        try await insist(3) { try await relay.reach() }   // a VPN takes a moment to wake up with the device
        let data = try await relay.pdf(document)
        if rounds.isEmpty, builds == had { try await settle(data, nil) }   // else an edit has brought a newer one meanwhile
      } catch {
        guard showing, rounds.isEmpty, result == nil else { return }
        var text = ReaderController.plain(error)
        if case AskError.offline? = error as? AskError { text = "The relay could not be reached, so this may not be the newest version." }
        tell(Result(text: text, page: nil, commit: nil, state: "failed"))
      }
    }
  }

  private func marked(_ page: Int) -> Bool {
    reader.marks.ink[page]?.isEmpty == false || reader.marks.texts.contains { $0.page == page }
      || reader.marks.highlights.contains { $0.page == page && $0.strike == true }
  }

  /// A page's ink, texts or strikethroughs changed.
  func wrote(_ page: Int) {
    if marked(page) { pending.wrote(on: page, middle: reader.middlePage ?? page) } else { pending.erased(page) }
    render()
  }

  /// The page scrolled, or a stroke ended: a second later, marks on pages the person has left are sent.
  func moved() {
    let size = reader.pdfView.bounds.size
    if place == nil || place?.size == size, let middle = reader.middlePage { place = (size, middle) }
    guard Self.auto || !again.isEmpty else { return }
    soon?.cancel()
    let w = DispatchWorkItem { [weak self] in self?.sendDue() }
    soon = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
  }

  private func sendDue() {
    guard showing, let middle = reader.middlePage else { return }
    if reader.marks.writing || reader.texts.typing { return moved() }
    let size = reader.pdfView.bounds.size
    if let was = place, was.size != size {   // not the person's move: the page now in the middle is where they are
      pending.resized(from: was.middle, to: middle)
      place = (size, middle)
    }
    let asked = again.filter(pending.pages.contains)
    again = []
    // in a call the marks go with what is said about them
    for p in Set(Self.auto && reader.call == nil ? pending.due(middle: middle) : []).union(asked).sorted() { send(p, asked: asked.contains(p)) }
  }

  /// Back to the library counts as moving on.
  func leave() {
    soon?.cancel()
    guard Self.auto else { return }
    for p in pending.due(middle: -1) { send(p, asked: false) }
  }

  /// The Send button: every page with marks, the one on screen and the held ones too.
  func sendAll() {
    reader.texts.end()
    for p in pending.pages { send(p, asked: true) }
  }

  private func send(_ page: Int, asked: Bool) {
    // a page whose marks are on their way waits, or the same marks would be sent twice
    if rounds.contains(where: { $0.page == page }) { if asked { again.insert(page) }; return }
    reader.marks.flush()
    let (drawing, texts) = marks(on: page), keys = Set(drawing.strokes.map(Self.key) + texts.map(Self.key))
    guard showing, !keys.isEmpty else { return }
    let t = talks.last { $0.page == page && $0.open && !$0.waiting && !Self.keys($0).isDisjoint(with: keys) } ?? EditTalk(page: page)
    go(t, EditTurn(role: "user", content: texts.map(\.text).joined(separator: " · "), sent: true), drawing, texts)
  }

  private func go(_ t: EditTalk, _ turn: EditTurn, _ drawing: PKDrawing, _ texts: [TextBox]) {
    var t = t
    t.turns.append(turn)
    t.ink = drawing.dataRepresentation()
    t.texts = texts
    pending.hold(t.page)
    keep(t)
    let room = reader.marks.room
    add(Round(id: turn.id, talk: t.id, page: t.page, marks: Self.keys(t)) { [unowned self] in try request($0, t, room: room) })
  }

  func undo(_ commit: String) {
    let document = self.document
    add(Round(undoes: commit) { EditRequest(id: $0, document: document, undo: commit) })
  }

  /// A stroke is known by when it was made and how many points it has: PencilKit gives it no name that is saved.
  static func key(_ s: PKStroke) -> String {
    "\(Int((s.path.creationDate.timeIntervalSinceReferenceDate * 1000).rounded())) \(s.path.count)"
  }

  /// A text by what it says and where, not by its page or date, which change when a build moves it.
  static func key(_ t: TextBox) -> String { "\(t.id) \(t.x) \(t.y) \(t.color) \(t.text)" }

  /// A strikethrough as its strokes are known (`struck`): by when it was made, and a line's six points.
  static func key(_ h: Highlight) -> String { "\(Int((h.createdAt.timeIntervalSinceReferenceDate * 1000).rounded())) 6" }

  static func keys(_ t: EditTalk) -> Set<String> {
    Set(((try? PKDrawing(data: t.ink))?.strokes ?? []).map(Self.key) + t.texts.map(Self.key))
  }

  #if DEBUG
  static var sent = ""   // for the UI tests: what the last pictures showed
  #endif

  /// The marks as they look on the page: the ink, the typed texts and the box asked about. A note may be written in the room beside the page.
  static func draw(_ drawing: PKDrawing, _ texts: [TextBox], _ box: MarkRect?, _ size: CGSize, _ k: CGFloat, room: CGFloat) {
    let W = size.width / k, H = size.height / k
    var ink = UIImage()
    UITraitCollection(userInterfaceStyle: .light).performAsCurrent {   // in dark mode PencilKit turns dark ink light
      ink = drawing.image(from: CGRect(x: -W * room / (1 + 2 * room), y: 0, width: W, height: H), scale: k)
    }
    ink.draw(in: CGRect(origin: .zero, size: size))
    let w = size.width / (1 + 2 * room), own = CGRect(x: room * w, y: 0, width: w, height: size.height)   // the page without the room
    for t in texts {
      let rtl = isRightToLeft(t.text), s = TextTool.styled(t.text, t.color, k, rtl: rtl)
      s.draw(with: TextTool.frame(t, s, rtl: rtl, in: own, k, room: room), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
    }
    if let b = box {
      UIColor.systemBlue.setStroke()
      let r = UIBezierPath(rect: CGRect(x: own.minX + b.x * w, y: b.y * size.height, width: b.w * w, height: b.h * size.height).insetBy(dx: -2 * k, dy: -2 * k))
      r.lineWidth = 2 * k
      r.stroke()
    }
  }

  /// Highlights as they look on the page.
  static func shade(_ all: [Highlight], _ size: CGSize, room: CGFloat) {
    let w = size.width / (1 + 2 * room)
    for h in all {
      let strike = h.strike == true
      (strike ? ReaderController.uiColor(h.color, ink: true) : ReaderController.uiColor(h.color).withAlphaComponent(0.4)).setFill()
      for r in strike ? h.rects.map(\.struck) : h.rects { UIRectFillUsingBlendMode(CGRect(x: (room + r.x) * w, y: r.y * size.height, width: r.w * w, height: r.h * size.height), strike ? .normal : .multiply) }
    }
  }

  /// A marked page to show under a later one: all of a slide; of a tall page the part around the marks, or their writing would come out too small.
  static func noted(_ page: PDFPage, _ drawing: PKDrawing, _ texts: [TextBox], _ box: MarkRect?, room: CGFloat) -> Data? {
    var part = CGRect.null, height: CGFloat = 1
    guard let (_, data) = pictures(page, encode: { $0.jpegData(compressionQuality: 0.85) }, marks: { size, k in
      draw(drawing, texts, box, size, k, room: room)
      height = size.height
      if !drawing.strokes.isEmpty { part = CGRect(x: 0, y: drawing.bounds.minY * k, width: 1, height: drawing.bounds.height * k) }
      for t in texts { part = part.union(CGRect(x: 0, y: t.y * size.height, width: 1, height: size.height / 20)) }
      if let b = box { part = part.union(CGRect(x: 0, y: b.y * size.height, width: 1, height: b.h * size.height)) }
    }), let all = UIImage(data: data)?.cgImage else { return nil }
    let tall = min(height, max(part.height + height / 5, CGFloat(all.width) * 0.6))
    let top = min(max(0, part.midY - tall / 2), height - tall)
    return part.isNull ? data : all.cropping(to: CGRect(x: 0, y: top, width: CGFloat(all.width), height: tall)).flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.85) }
  }

  /// What is put under the marked page, on a strip that is no part of it.
  enum Below { case words(String), picture(UIImage) }

  /// The page as shown, and the same with `marks` drawn on it and `below` on a strip under it: JPEG or PNG, at most 1800 pixels without
  /// the strip (a slide with a photo is several MB as a PNG, more than a request may carry). The relay tells Claude that what only the
  /// second picture has is the author's. The marks get the picture's size and its pixels per page point.
  static func pictures(_ page: PDFPage, below: [Below] = [], encode: (UIImage) -> Data?, marks: (CGSize, CGFloat) -> Void) -> (Data, Data)? {
    guard let sheet = UIImage(data: crop(page, MarkRect(x: 0, y: 0, w: 1, h: 1))) else { return nil }
    let box = page.bounds(for: .cropBox), turned = page.rotation % 180 != 0
    let W = turned ? box.height : box.width, H = turned ? box.width : box.height
    let k = min(1800 / max(W, H), sheet.size.width / W)
    let size = CGSize(width: (W * k).rounded(), height: (H * k).rounded())
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let pad = size.width / 30, options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
    var y = size.height + pad, rows: [(CGRect) -> Void] = [], frames: [CGRect] = []
    for b in below {
      var frame = CGRect(x: pad, y: y, width: size.width - 2 * pad, height: 0)
      switch b {
      case .words(let s):
        let words = NSAttributedString(string: s, attributes: [.font: UIFont.systemFont(ofSize: size.width / 40), .foregroundColor: UIColor.black])
        frame.size.height = words.boundingRect(with: CGSize(width: frame.width, height: .greatestFiniteMagnitude), options: options, context: nil).height.rounded(.up)
        rows.append { words.draw(with: $0, options: options, context: nil) }
      case .picture(let i):
        frame.size.width = (size.width * 0.65).rounded()
        frame.size.height = (frame.width * i.size.height / i.size.width).rounded()
        rows.append { i.draw(in: $0); UIColor.gray.setStroke(); UIBezierPath(rect: $0).stroke() }
      }
      frames.append(frame)
      y = frame.maxY + pad / 2
    }
    let end = below.isEmpty ? size.height : (y + pad / 2).rounded(.up)
    func picture(_ with: Bool) -> Data? {
      encode(UIGraphicsImageRenderer(size: CGSize(width: size.width, height: with ? end : size.height), format: format).image { c in
        if with, !below.isEmpty {
          UIColor(white: 0.93, alpha: 1).setFill()
          c.fill(CGRect(x: 0, y: size.height, width: size.width, height: end - size.height))
          for (draw, f) in zip(rows, frames) { draw(f) }
        }
        sheet.draw(in: CGRect(origin: .zero, size: size))
        if with { marks(size, k) }
      })
    }
    guard let clean = picture(false), let marked = picture(true) else { return nil }
    return (clean, marked)
  }

  // MARK: rounds

  private func add(_ r: Round) {
    rounds.append(r)
    render()
    guard rounds.count == 1 else { return }   // one runner; it takes them in order
    Task {
      while let r = rounds.first {
        let after = await run(r)
        rounds.removeFirst()
        note(r, after)
        tell(after)
        reader.call?.edited(after)
        if r.request == nil, rounds.isEmpty { refresh() }
      }
      moved()   // marks written on a page while its earlier ones were being acted on
    }
  }

  /// Claude's answer goes into the talk; an edit taken back is marked in it.
  private func note(_ r: Round, _ after: Result) {
    if var t = talks.first(where: { $0.id == r.talk }) {
      t.turns.append(EditTurn(id: "a" + r.id, role: "assistant", content: after.text, state: after.state, commit: after.commit))
      keep(t)
    }
    guard let c = r.undoes, after.state == "done" else { return }
    for var t in talks {
      guard let i = t.turns.firstIndex(where: { $0.commit == c }) else { continue }
      t.turns[i].undone = true
      keep(t)
    }
  }

  private func run(_ r: Round) async -> Result {
    do {
      let request = try r.request?(r.id)
      var job = try await insist(15) { if let request { try await self.relay.send(request) } else { try await self.relay.job(r.id) } }
      while !job.over {
        try await Task.sleep(for: .seconds(1))
        // the edit is running on the relay whatever happens here, so a lost connection (or a night asleep) is waited out
        job = try await insist(300) { try await self.relay.job(r.id) }
      }
      let page = rounds.first?.page   // a newer build may have moved it
      guard job.state == "done" else {
        if let page, !r.marks.isEmpty { pending.hold(page) }   // a box's edit leaves the page's marks to go when they would
        return Result(text: job.note, page: page, commit: nil, state: job.state, talk: r.talk)
      }
      let data = try await insist(15) { try await self.relay.pdf(self.document) }
      try await settle(data, rounds.first)
      return Result(text: job.note, page: nil, commit: r.page == nil ? nil : job.commit, state: "done", talk: r.talk)
    } catch {
      if let page = rounds.first?.page, !r.marks.isEmpty { pending.hold(page) }
      var text = ReaderController.plain(error)
      if r.request == nil, case AskError.other? = error as? AskError { text = "Margin was closed before Claude answered, and the relay no longer knows this edit." }
      return Result(text: text, page: rounds.first?.page, commit: nil, state: "failed", talk: r.talk)
    }
  }

  /// Tries again every 2 seconds while there is no connection.
  private func insist<T>(_ times: Int, _ call: () async throws -> T) async throws -> T {
    var n = 0
    while true {
      do { return try await call() } catch AskError.offline where n < times {
        n += 1
        try await Task.sleep(for: .seconds(2))
      }
    }
  }

  /// Puts a new build in the old one's place: the marks it acted on go, and what belongs to a page (other marks,
  /// highlights, questions, the place) moves along if the page did. It works on the saved files, so it does the same when
  /// the document is not on screen. It waits for a quiet moment: never under a moving Pencil or a scrolling page.
  private func settle(_ data: Data, _ round: Round?) async throws {
    let file = Self.file(id)
    if round?.page == nil, (try? Data(contentsOf: file)) == data { return }
    let had = builds
    let old = try? Data(contentsOf: file), known = texts
    let (before, after) = await Task.detached { (known ?? old.flatMap(Self.pages) ?? [], Self.pages(data)) }.value
    guard let after, !after.isEmpty else { throw AskError.other("The new PDF could not be read.") }
    while showing, reader.busy { try await Task.sleep(for: .milliseconds(300)) }

    // a build fetched on opening is dropped once an edit is on its way: that one brings a newer build
    if round == nil, builds != had || !rounds.isEmpty { return }

    // from here to the end nothing waits, so no stroke can come in between
    builds += 1
    if showing { reader.marks.flush() }
    let map = pageMap(before, after)
    func to(_ p: Int) -> Int { p < map.count ? map[p] : min(p, after.count - 1) }
    try data.write(to: file, options: .atomic)
    let left = reader.movePages(id: id, map: to, gone: { p, key in round?.page == p && round?.marks.contains(key) == true })
    if let p = round?.page, !left.contains(to(p)) { pending.erased(p) }
    pending.move(to)
    if showing { reader.call?.moved(to) }
    reloadTalks()
    again = Set(again.map(to))
    for i in rounds.indices { rounds[i].page = rounds[i].page.map(to) }
    if let p = result?.page { result?.page = to(p) }
    texts = after
    if showing, let doc = PDFDocument(url: file) { reader.replace(doc, page: to) }
    else { reader.recents.update(id) { $0.page = to($0.page) } }
  }

  nonisolated static func pages(_ data: Data) -> [String]? {
    PDFDocument(data: data).map { d in (0..<d.pageCount).map { d.page(at: $0)?.string ?? "" } }
  }

  // MARK: what the person sees

  private func tell(_ r: Result) {
    result = r
    fade?.cancel()
    if r.page == nil {   // done: it goes by itself. Not done: it stays, as the marks do
      let w = DispatchWorkItem { [weak self] in self?.result = nil; self?.render() }
      fade = w
      DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: w)
    }
    render()
  }

  func render() {
    guard showing, reader.editor === self else { return }
    // dimmed, never disabled: its menu is there without marks too
    let none = pending.pages.isEmpty
    reader.sendItem.tintColor = none ? .tertiaryLabel : nil
    reader.sendItem.accessibilityValue = none ? "Nothing to send" : nil
    let bar = reader.editBar
    if let r = result {
      let open = r.talk.map { t in { [weak self] in self?.result = nil; self?.render(); self?.reader.openTalk(t) } }
      let reply = open.map { [("Reply", $0)] } ?? []
      let again = r.talk.map { t in [("Send Again", { [weak self] in self?.result = nil; self?.again(t); self?.render() })] } ?? []
      let undo = r.commit.map { c in [("Undo", { [weak self] in self?.result = nil; self?.undo(c) })] } ?? []
      bar.show(r.text, busy: !rounds.isEmpty, buttons: r.state == "done" ? undo + reply : r.state == "failed" ? again + reply : reply + again,
               tap: r.talk.map { t in { [weak self] in self?.jump(t) } } ?? { [weak self] in self?.read(r) }, close: { [weak self] in self?.result = nil; self?.render() })
    } else if let r = rounds.first {
      let more = rounds.count > 1 ? " · \(rounds.count - 1) more waiting" : ""
      bar.show((r.page.map { "Editing page \($0 + 1)…" } ?? "Undoing an edit…") + more, busy: true,
               tap: { [weak self] in if let t = r.talk { self?.jump(t) } })
    } else { bar.hide() }
  }

  /// To the marks a talk is about, or where they were.
  private func jump(_ id: String) {
    guard let t = talks.first(where: { $0.id == id }), let page = reader.pdfView.document?.page(at: t.page) else { return }
    let size = page.bounds(for: .cropBox), H = page.rotation % 180 == 0 ? size.height : size.width, W = reader.shownFrame(page).width / reader.shownFrame(page).height * H
    var part = CGRect.null
    if let b = t.box { part = CGRect(x: b.x, y: b.y, width: b.w, height: b.h) }
    if let d = try? PKDrawing(data: t.ink), !d.strokes.isEmpty {
      part = part.union(CGRect(x: d.bounds.minX / W, y: d.bounds.minY / H, width: d.bounds.width / W, height: d.bounds.height / H))
    }
    for x in t.texts { part = part.union(CGRect(x: x.x, y: x.y, width: 0.1, height: 0.02)) }
    reader.jump(to: t.page, part.isNull ? CGRect(x: 0, y: 0, width: 1, height: 0) : part)   // only spoken about: the page's top
  }

  /// The whole note (the bar shows twelve lines), and the way to clear it.
  private func read(_ r: Result) {
    guard reader.presentedViewController == nil else { return }
    let a = UIAlertController(title: nil, message: r.text, preferredStyle: .alert)
    a.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in self?.result = nil; self?.render() })
    reader.present(a, animated: true)
  }

  /// On a long press of Send.
  func menu() -> [UIMenuElement] {
    let auto = UIAction(title: "Send When I Turn the Page", state: Self.auto ? .on : .off) { [weak self] _ in Self.auto.toggle(); self?.moved() }
    let models = [("sonnet", "Sonnet", "Faster"), ("opus", "Opus", "More careful")].map { m, name, why in
      UIAction(title: name, subtitle: why, state: Self.model == m ? .on : .off) { _ in Self.model = m }
    }
    let past = UIDeferredMenuElement.uncached { [weak self] done in
      Task { @MainActor in
        guard let self, let edits = try? await self.relay.past(self.document) else {
          return done([UIAction(title: "The relay did not answer", attributes: .disabled) { _ in }])
        }
        done(edits.isEmpty ? [UIAction(title: "No edits yet", attributes: .disabled) { _ in }] : edits.map { e in
          UIAction(title: e.note, subtitle: "Page \(e.page) · \(e.date.formatted(date: .abbreviated, time: .shortened))") { [weak self] _ in
            self?.undo(e.commit)
          }
        })
      }
    }
    return [auto, UIMenu(title: "Model", options: .displayInline, children: models),
            UIMenu(title: "Undo an Edit", image: UIImage(systemName: "arrow.uturn.backward"), children: [past]),
            UIAction(title: "Get the Newest Version", image: UIImage(systemName: "arrow.clockwise")) { [weak self] _ in self?.refresh() }]
  }
}

/// The card at the page's top right that says what an edit is doing or did; dictation has one at the top centre, the call one above this. A swipe up, a
/// scroll up or a middle click closes it: that hides it and does nothing else, unless `close` says so.
final class EditBar: UIVisualEffectView {
  private let label = UILabel(), spin = UIActivityIndicatorView(style: .medium)
  private let buttons = [UIButton(configuration: .borderless()), UIButton(configuration: .borderless())], row: UIStackView
  private var presses: [() -> Void] = [], tap = {}, onClose: (() -> Void)?
  private var closed: String?   // the text it was closed on: it stays away until there is another
  /// The other bar may move. Only at a change: a live deck hides this one three times a second, and each new layout of the page
  /// closes the menu of a selection.
  override var isHidden: Bool { didSet { if isHidden != oldValue { superview?.setNeedsLayout() } } }

  init(_ id: String = "edit") {
    row = UIStackView(arrangedSubviews: buttons)
    super.init(effect: UIBlurEffect(style: .systemThickMaterial))
    isHidden = true
    layer.cornerRadius = 14
    clipsToBounds = true
    label.font = .preferredFont(forTextStyle: .subheadline)
    label.numberOfLines = 12
    label.accessibilityIdentifier = id
    for (i, b) in buttons.enumerated() {
      b.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0)
      b.contentHorizontalAlignment = .leading
      b.addAction(UIAction { [weak self] _ in self?.presses[i]() }, for: .touchUpInside)
    }
    row.spacing = 24
    addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    let up = UIPanGestureRecognizer(target: self, action: #selector(swiped))
    up.allowedScrollTypesMask = .continuous   // two fingers on a trackpad
    addGestureRecognizer(up)
    #if targetEnvironment(macCatalyst)
    watchMiddleButton()
    #else
    let middle = UITapGestureRecognizer(target: self, action: #selector(close))
    middle.buttonMaskRequired = .button(3)
    middle.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]   // a finger has no buttons, and its tap would close the card too
    addGestureRecognizer(middle)
    #endif
    let line = UIStackView(arrangedSubviews: [spin, label]), all = UIStackView(arrangedSubviews: [line, row])
    line.spacing = 10
    line.alignment = .top
    all.axis = .vertical
    all.alignment = .leading
    all.spacing = 4
    all.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(all)
    NSLayoutConstraint.activate([
      all.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
      all.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
      all.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
      all.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  @objc private func tapped() { tap() }

  @objc private func swiped(_ g: UIPanGestureRecognizer) {
    let d = g.translation(in: self)
    if g.state == .ended, d.y < -20, -d.y > abs(d.x) { close() }
  }

  /// `onClose` when there is one; otherwise it stays hidden for as long as it would say the same.
  @objc private func close() {
    if let onClose { return onClose() }
    closed = label.text
    isHidden = true
  }

  #if targetEnvironment(macCatalyst)
  /// UIKit on the Mac never hears of the middle button (its view has no `otherMouseUp`), so AppKit is asked, which Catalyst
  /// reaches only by name.
  private func watchMiddleButton() {
    typealias Watch = @convention(c) (AnyClass, Selector, UInt64, @escaping @convention(block) (NSObject) -> NSObject?) -> AnyObject?
    let add = NSSelectorFromString("addLocalMonitorForEventsMatchingMask:handler:")
    guard let event = NSClassFromString("NSEvent"), let m = class_getClassMethod(event, add) else { return }
    let over = UIHoverGestureRecognizer()
    addGestureRecognizer(over)
    _ = unsafeBitCast(method_getImplementation(m), to: Watch.self)(event, add, 1 << 26) { [weak self] e in   // otherMouseUp
      if let self, !isHidden, [.began, .changed].contains(over.state), e.value(forKey: "buttonNumber") as? Int == 2 { close() }
      return e
    }
  }
  #endif

  func show(_ text: String, busy: Bool, buttons all: [(String, () -> Void)] = [], tap: @escaping () -> Void, close: (() -> Void)? = nil) {
    label.text = text
    if busy { spin.startAnimating() } else { spin.stopAnimating() }   // it hides when it stops
    for (i, b) in buttons.enumerated() {
      b.isHidden = i >= all.count
      if i < all.count { b.configuration?.title = all[i].0 }
    }
    row.isHidden = all.isEmpty
    presses = all.map(\.1)
    self.tap = tap
    onClose = close
    if text != closed { closed = nil }
    isHidden = closed != nil
  }

  /// Nothing to say; what comes next is shown, also when it was closed before.
  func hide() {
    closed = nil
    isHidden = true
  }
}
