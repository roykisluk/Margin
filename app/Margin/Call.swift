import PDFKit
import PencilKit
import UIKit
import MarginCore

/// Talking with Claude about the PDF on screen while the pen marks it. What is said goes with the page and its marks: outside edit
/// mode as a question in a conversation of its own, which stays in the list; in edit mode as a change to make (`Editor.say`). The
/// answers are spoken. What is said into an answer does not stop it: it is asked when the answer is over (Skip ends one early). Said
/// before its first sentence, it joins the question. When a turn is over: `CallTurns`.
/// Begun with a chat open, it goes on in that chat, and the chat shows it: what is being said, its state and time, and Mute and End
/// call (`Line`). A bar over the page (`callBar`) shows the same while its chat is not in sight.
@MainActor final class Call {
  unowned let reader: ReaderController
  /// The paper's text, read once: a long one takes a while.
  let paper: Task<Paper?, Never>
  private let pdf: String?
  private let ear = Ear()
  private var turns = CallTurns(), sentences = SpokenSentences()
  private var clock: Timer?
  private var listening = false, muted = false, writing = false
  private var asked: String?        // the conversation's question
  private var mine: Set<String> = []   // the turns that were said and not typed
  private var sent: (page: Int, png: Data)?   // what the last one was about
  private var again: Task<Void, Never>?, waits = Call.waits   // the connection was lost: the question is asked again
  private static let waits = [1.0, 2, 4, 8]
  private weak var run: ReaderController.Run?   // its answer being written
  private var stopped: String?      // the turn whose answer the person stopped
  private var talk: String?, talks: Set<String> = []   // in edit mode: the edit it is about, and all it asked for
  private var sending = false
  private var last = ""             // what was heard last
  private var shown = "", line: Line?
  private var since: Double?        // when it began, in milliseconds
  private let voice = Voice.shared
  private static var now: Double { ProcessInfo.processInfo.systemUptime }

  init(_ reader: ReaderController) {
    self.reader = reader
    pdf = reader.current?.id
    asked = reader.chat?.id
    talk = reader.talk
    if let talk { talks = [talk] }
    let url = reader.pdfView.document?.documentURL, title = reader.title ?? ""
    paper = Task.detached { url.flatMap { PDFDocument(url: $0) }.map { Paper(title: title, document: $0) } }
    voice.wake()
    voice.saying = { [weak self] in
      guard let self else { return }
      turns.voice($0, at: Self.now)
      show()
    }
    UIApplication.shared.isIdleTimerDisabled = true   // nobody touches the screen while talking
    ear.heard = { [weak self] in self?.heard($0, $1) }
    ear.ended = { [weak self] in self?.end("\($0) The call has ended.") }
    let clock = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
    RunLoop.main.add(clock, forMode: .common)   // also while the page scrolls
    self.clock = clock
    // one microphone: dictation lets go of it before `ear` asks, both being tasks of the main actor
    reader.dictation.stop(typing: false)
    reader.dictation.bar.hide()
    show()
    Task {
      do { try await ear.start(language: Ear.language, echo: true); listening = true; since = Date().timeIntervalSince1970 * 1000 } catch { end(error.localizedDescription) }
    }
  }

  /// `why`: a sentence for the reader when it was not the reader who ended it. An answer being written goes on in the list.
  func end(_ why: String? = nil) {
    guard reader.call === self else { return }
    clock?.invalidate()
    again?.cancel()
    hush()
    voice.saying = nil
    ear.heard = nil
    ear.ended = nil
    UIApplication.shared.isIdleTimerDisabled = false
    reader.call = nil
    if let why {
      let bar = reader.callBar, ok = { [weak bar] in bar?.hide(); return () }
      bar.show(why, busy: false, buttons: [("OK", ok)], tap: {}, close: ok)
    } else { reader.callBar.hide() }
    Task { [ear, voice] in
      await ear.stop()   // it lets go of the sound, so the last words come after
      if let why, UIApplication.shared.applicationState == .active { voice.say(why) }
    }
  }

  // MARK: listening

  private func heard(_ words: String, _ done: Bool) {
    if muted || away { return turns.deaf(words, done: done) }
    guard turns.heard(words, done: done, at: Self.now) else { return }
    #if DEBUG
    Self.spokeAt = Self.now
    #endif
    takeBack()
    show()
  }

  /// The person goes on before the answer is heard: the question comes back, to go with the rest.
  private func takeBack() {
    guard let run, run === reader.run, mine.contains(run.user.id), turns.again() != nil else { return }
    run.unsaid = true
    run.task?.cancel()
  }

  /// On the Mac: another app is in front, and what is said is for somebody else. (There a window behind another app's stays
  /// "active" as a scene; only this trait tells.) Not on the iPad, whose apps lie side by side.
  private var away: Bool { ReaderController.mac && reader.traitCollection.activeAppearance == .inactive }

  /// The page's ink or typed text changed. Out of sight (Undo) that is no sign to Claude, nor is keeping what is sent just now.
  func wrote(_ page: Int) { if !sending, seen(page) { turns.mark(page) } }

  /// The page meant when no mark says so: the one in the middle, but in a new chat the chat's own while it is in view. The column, as
  /// it opened, made the pages smaller and may have moved the next one to the middle.
  private var pageNow: Int? {
    if let q = reader.chat, q.id == asked, q.turns.isEmpty, seen(q.page) { return q.page }
    return reader.middlePage
  }

  private func seen(_ page: Int) -> Bool {
    reader.pdfView.document?.page(at: page).map { reader.pdfView.visiblePages.contains($0) } ?? false
  }

  /// The person is about to stop the answer being written: its question is not to be asked again.
  func stop() { if run != nil, run === reader.run { stopped = run?.user.id } }

  /// Skip: no more of this answer, and what was said meanwhile goes next.
  func skip() {
    stop()
    if run === reader.run { run?.task?.cancel() }
    hush()
    show()
  }

  /// A new build put the pages elsewhere.
  func moved(_ to: (Int) -> Int) { turns.move(to) }

  private func tick() {
    guard reader.current?.id == pdf else { return end("The call has ended: its document was closed.") }
    let now = Self.now
    if reader.marks.writing != writing {
      writing.toggle()
      turns.pen(down: writing, at: now)
      if writing { takeBack() }
    }
    guard listening, let page = pageNow else { return show() }
    if let t = reader.texts.box, reader.texts.input?.hasText == true { wrote(t.page) }   // a note still being typed
    let editor = reader.editor
    // an edit can't be called back, so a longer silence comes before it
    if let s = turns.due(at: now, page: page, seen: seen, longer: editor == nil ? 0 : 0.5, busy: { editor?.busy($0) ?? (reader.run != nil || voice.busy) }) {
      sending = true
      reader.texts.end()
      reader.marks.flush()
      sending = false
      sentences = SpokenSentences()
      last = s.words
      if let editor {
        let here = inSight
        talk = editor.say(s.page, s.words, talk: talk)
        if let talk { talks.insert(talk); if here, reader.talk != talk { reader.openTalk(talk, go: false) } }
        say(["Working on page \(s.page + 1)."])
      } else { ask(s) }
    }
    show()
  }

  // MARK: asking

  private func ask(_ s: CallTurns.Said) {
    guard let page = reader.pdfView.document?.page(at: s.page), let pdf, let png = reader.picture(page, s.page) else { return }
    again?.cancel()
    again = nil
    // from the store: the reader may have typed in it meanwhile, or deleted it; a new chat is not there yet
    var q = reader.store.load(pdf).first { $0.id == asked } ?? reader.chat.flatMap { $0.id == asked ? $0 : nil } ?? Question(page: s.page, rect: .page, text: page.string ?? "")
    var words = s.words, parent = q.turns.last?.id
    if let u = q.turns.last, u.role == "user" {   // it got no answer
      parent = u.parent
      if mine.contains(u.id), u.id != stopped { q.turns.removeLast(); words = u.content + " " + words }
    }
    let user = Turn(id: Question.newID(), role: "user", content: words, parent: parent)
    q.turns.append(user)
    asked = q.id
    mine.insert(user.id)
    sent = (s.page, png)
    reader.start(q, user, shown: sent)
    run = reader.run
    #if DEBUG
    Self.sent += "\(Self.sent.isEmpty ? "" : "\n")page \(s.page + 1), \(strokes(s.page).strokes.count) strokes, turn \(q.turns.count) of \(q.id): \(words)"
    #endif
  }

  #if DEBUG
  private func strokes(_ page: Int) -> PKDrawing { reader.marks.ink[page].flatMap { try? PKDrawing(data: $0) } ?? PKDrawing() }
  #endif

  /// Something is typed in this call's chat: the page in view as it looks now, to go with it. nil in any other chat.
  func sight(_ chat: String) -> (page: Int, png: Data)? {
    guard chat == asked, let i = pageNow, let page = reader.pdfView.document?.page(at: i) else { return nil }
    reader.texts.end()
    reader.marks.flush()
    return reader.picture(page, i).map { (i, $0) }
  }

  /// It was asked: its answer is spoken like the others.
  func typed(_ r: ReaderController.Run) {
    again?.cancel()
    again = nil
    hush()
    sentences = SpokenSentences()
    sent = nil
    run = r
  }

  /// The connection was lost while this was asked: it is asked again after a moment, and then after longer ones. What is said
  /// meanwhile goes with it (`ask`).
  private func reconnect(_ r: ReaderController.Run) {
    guard !waits.isEmpty else { return end("The connection is gone, so the call has ended.") }
    let wait = waits.removeFirst()
    again = Task { [weak self] in
      try? await Task.sleep(for: .seconds(wait))
      while !Task.isCancelled, self?.reader.run != nil { try? await Task.sleep(for: .seconds(0.3)) }   // something else was asked
      guard !Task.isCancelled, let self, reader.call === self else { return }
      again = nil
      guard var q = reader.store.load(r.pdf).first(where: { $0.id == r.q.id }), let user = q.turns.first(where: { $0.id == r.user.id }) else { return }
      let old = q.turns.first { $0.parent == user.id && $0.role == "assistant" }
      if let old, old.incomplete != true { return }   // it was answered meanwhile
      q.turns.removeAll { $0.id == old?.id }
      sentences = SpokenSentences()
      reader.start(q, user, replacing: old, shown: sent ?? sight(q.id))
      run = reader.run
    }
  }

  /// More of an answer has come. `over`: it is all there, or `failure` says why not.
  func answer(_ r: ReaderController.Run, over: Bool = false, failure: String? = nil) {
    guard r === run, !r.unsaid, r.task?.isCancelled != true else { return }
    if !r.reply.content.isEmpty { waits = Self.waits }
    say(sentences.next(r.reply.content, end: over))
    if failure == ReaderController.plain(AskError.offline) { reconnect(r) } else if let failure { say([failure]) }
  }

  /// What became of an edit, or the answer to what was asked in edit mode.
  func edited(_ r: Editor.Result) {
    guard let t = r.talk, talks.contains(t) else { return }
    if r.state == "failed" { return failed(r.text) }
    var s = SpokenSentences()
    let all = s.next(r.text, end: true)
    say(r.state == "done" ? Array(all.prefix(1)) : all)
  }

  private func failed(_ why: String) {
    if why == ReaderController.plain(AskError.offline) { end("The connection is gone, so the call has ended.") } else { say([why]) }
  }

  // MARK: speaking

  private func say(_ all: [String]) {
    for s in all {
      turns.voice(s, at: Self.now)   // already now: from here on the question can't be taken back
      voice.say(s)
    }
  }

  private func hush() {
    guard voice.busy else { return }
    voice.stop()
    turns.voice(nil, at: Self.now)
  }

  // MARK: what is shown

  /// The call as its chat shows it. `since`: when it began, in milliseconds; none while it connects.
  struct Line: Encodable, Equatable { let id: String, state: String, words: String, muted: Bool, busy: Bool, speaking: Bool, since: Double? }

  /// Its chat, once there is one.
  var chatID: String? { talk ?? asked }
  private var inSight: Bool { reader.chat.map { $0.id == asked } ?? reader.talk.map(talks.contains) ?? false }

  func mute() { muted.toggle(); show() }

  private func show() {
    let now = turns.words, thinking = run != nil && run === reader.run && run?.unsaid == false
    let state = !listening ? "Connecting…" : away && !muted ? "Paused: another app is in front" : turns.waiting.first.map { reader.editor == nil ? "Answering, yours is next" : "Waiting: page \($0.page + 1) is being edited" }
      ?? (again != nil ? "Reconnecting…" : muted ? "Muted" : voice.busy ? "Answering" : thinking ? "Thinking…" : "Listening")
    let busy = !listening || again != nil || thinking && !voice.busy
    if inSight, let id = reader.chat?.id ?? reader.talk {
      let new = Line(id: id, state: state, words: now.isEmpty ? turns.waiting.last?.words ?? "" : now, muted: muted, busy: busy, speaking: voice.busy, since: since)
      if new != line { line = new; reader.panel.call("call", new) }
      shown = ""
      return reader.callBar.hide()
    }
    if line != nil { line = nil; reader.panel.call("call", Line?.none) }
    let words = now.isEmpty ? turns.waiting.last?.words ?? last : now
    let text = words.isEmpty ? state : "\(state)\n\(words.count > 60 ? "…" + words.suffix(60) : words)"
    guard text + "\(voice.busy)" != shown else { return }
    shown = text + "\(voice.busy)"
    reader.callBar.show(text, busy: busy, buttons: (voice.busy ? [("Skip", { [weak self] in self?.skip() })] : []) + [
      (muted ? "Unmute" : "Mute", { [weak self] in self?.mute() }),
      ("End", { [weak self] in self?.end() }),
    ], tap: { [weak self] in if let id = self?.chatID { self?.reader.open(id, go: false) } }, close: {})   // a swipe must not hide the way to hang up
  }

  #if DEBUG
  // for the UI tests: the turns asked, and how long after the last word the last request left
  static var sent = "", spokeAt = 0.0, delay = 0.0
  #endif
}
