import AVFAudio
import PDFKit
import PencilKit
import UIKit
import MarginCore

/// Talking with Claude about the PDF on screen while the pen marks it. What is said goes with the page and its marks: outside edit
/// mode as a question in a conversation of its own, which stays in the list; in edit mode as a change to make (`Editor.say`). The
/// answers are spoken, and talking over one stops it. When a turn is over: `CallTurns`.
@MainActor final class Call: NSObject, AVSpeechSynthesizerDelegate {
  unowned let reader: ReaderController
  /// The paper's text, read once: a long one takes a while.
  let paper: Task<Paper?, Never>
  private let pdf: String?
  private let ear = Ear()
  private var turns = CallTurns(), sentences = SpokenSentences()
  private var clock: Timer?
  private var listening = false, muted = false, writing = false
  private var marked: Int?          // the page marked since the last turn
  private var asked: String?        // the conversation's question
  private weak var run: ReaderController.Run?   // its answer being written
  private var talk: String?         // in edit mode: the edit it is about
  private var last = ""             // what was heard last
  private var shown = ""
  private var queue: [AVSpeechUtterance] = []
  /// Kept beyond the call, whose last sentence it says.
  private static let voice = AVSpeechSynthesizer()
  private static var now: Double { ProcessInfo.processInfo.systemUptime }

  init(_ reader: ReaderController) {
    self.reader = reader
    pdf = reader.current?.id
    let url = reader.pdfView.document?.documentURL, title = reader.title ?? ""
    paper = Task.detached { url.flatMap { PDFDocument(url: $0) }.map { Paper(title: title, document: $0) } }
    super.init()
    Self.voice.delegate = self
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
      do { try await ear.start(language: Ear.language, echo: true); listening = true } catch { end(error.localizedDescription) }
    }
  }

  /// `why`: a sentence for the reader when it was not the reader who ended it. An answer being written goes on in the list.
  func end(_ why: String? = nil) {
    guard reader.call === self else { return }
    clock?.invalidate()
    hush()
    Self.voice.delegate = nil   // it does not notice when its delegate is gone, and crashes at the next sentence
    ear.heard = nil
    ear.ended = nil
    UIApplication.shared.isIdleTimerDisabled = false
    reader.call = nil
    if let why {
      let bar = reader.callBar, ok = { [weak bar] in bar?.hide(); return () }
      bar.show(why, busy: false, buttons: [("OK", ok)], tap: {}, close: ok)
    } else { reader.callBar.hide() }
    Task { [ear] in
      await ear.stop()   // it lets go of the sound, so the last words come after
      if let why, UIApplication.shared.applicationState == .active { Self.voice.speak(Self.utterance(why)) }
    }
  }

  // MARK: listening

  private func heard(_ words: String, _ done: Bool) {
    if muted { return turns.deaf(words, done: done) }
    guard turns.heard(words, done: done, at: Self.now) else { return }
    #if DEBUG
    Self.spokeAt = Self.now
    #endif
    hush()
    takeBack()
    run?.task?.cancel()
    show()
  }

  /// The person goes on before the answer is heard: the question comes back, to go with the rest.
  private func takeBack() {
    guard let run, run === reader.run, turns.again() != nil else { return }
    run.unsaid = true
    run.task?.cancel()
  }

  /// The page's ink changed.
  func wrote(_ page: Int) { marked = page }

  /// A new build put the pages elsewhere.
  func moved(_ to: (Int) -> Int) {
    marked = marked.map(to)
    turns.move(to)
  }

  private func tick() {
    guard reader.current?.id == pdf else { return end("The call has ended: its document was closed.") }
    let now = Self.now
    if reader.marks.writing != writing {
      writing.toggle()
      turns.pen(down: writing, at: now)
      if writing { takeBack() }
    }
    guard listening, let page = marked ?? reader.middlePage else { return show() }
    let editor = reader.editor
    // an edit can't be called back, so a longer silence comes before it
    if let s = turns.due(at: now, page: page, longer: editor == nil ? 0 : 0.5, busy: { editor?.busy($0) ?? (reader.run != nil) }) {
      reader.texts.end()
      reader.marks.flush()
      sentences = SpokenSentences()
      last = s.words
      if let editor {
        talk = editor.say(s.page, s.words, talk: talk)
        say(["Working on page \(s.page + 1)."])
      } else { ask(s) }
      marked = nil
    }
    show()
  }

  // MARK: asking

  private func ask(_ s: CallTurns.Said) {
    guard let page = reader.pdfView.document?.page(at: s.page), let pdf, let png = picture(page, s.page) else { return }
    // from the store: the reader may have typed in it meanwhile, or deleted it
    var q = reader.store.load(pdf).first { $0.id == asked } ?? Question(page: s.page, rect: .page, text: page.string ?? "")
    var words = s.words
    if let u = q.turns.last, u.role == "user" { q.turns.removeLast(); words = u.content + " " + words }   // it got no answer
    let user = Turn(id: Question.newID(), role: "user", content: words, parent: q.turns.last?.id)
    q.turns.append(user)
    asked = q.id
    reader.start(q, user, shown: (s.page, png))
    run = reader.run
    #if DEBUG
    Self.sent += "\(Self.sent.isEmpty ? "" : "\n")page \(s.page + 1), \(strokes(s.page).strokes.count) strokes, turn \(q.turns.count) of \(q.id): \(words)"
    #endif
  }

  private func strokes(_ page: Int) -> PKDrawing { reader.marks.ink[page].flatMap { try? PKDrawing(data: $0) } ?? PKDrawing() }

  /// The page with everything on it: ink, typed texts, highlights, and the box of the open question.
  private func picture(_ page: PDFPage, _ i: Int) -> Data? {
    let marks = reader.marks, box = reader.chat.flatMap { $0.page == i && $0.rect != .page ? $0.rect : nil }
    return Editor.pictures(page, encode: { $0.pngData() }) { size, k in
      Editor.shade(marks.highlights.filter { $0.page == i }, size, room: marks.room)
      Editor.draw(strokes(i), marks.texts.filter { $0.page == i }, box, size, k, room: marks.room)
    }?.1
  }

  /// More of an answer has come. `over`: it is all there, or `failure` says why not.
  func answer(_ r: ReaderController.Run, over: Bool = false, failure: String? = nil) {
    guard r === run, !r.unsaid, r.task?.isCancelled != true else { return }
    say(sentences.next(r.reply.content, end: over))
    if let failure { failed(failure) }
  }

  /// What became of an edit, or the answer to what was asked in edit mode.
  func edited(_ r: Editor.Result) {
    guard let t = r.talk, t == talk else { return }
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
      let u = Self.utterance(s)
      turns.voice(s, at: Self.now)   // already now: from here on the question can't be taken back
      queue.append(u)
      Self.voice.speak(u)
    }
  }

  private static func utterance(_ s: String) -> AVSpeechUtterance {
    let u = AVSpeechUtterance(string: s), language = isRightToLeft(s) ? "he-IL" : "en-US"
    // a better voice than the system's own choice only if one was downloaded; the plain ones have the joke voices among them
    u.voice = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == language && $0.quality != .default }.max { $0.quality.rawValue < $1.quality.rawValue }
      ?? AVSpeechSynthesisVoice(language: language)
    #if DEBUG
    if CommandLine.arguments.contains("-ear") { u.volume = 0 }   // no voice out of the UI tests
    #endif
    return u
  }

  private func hush() {
    guard !queue.isEmpty else { return }
    queue = []
    Self.voice.stopSpeaking(at: .immediate)
    turns.voice(nil, at: Self.now)
  }

  // Apple does not say on which thread these come.
  nonisolated func speechSynthesizer(_ v: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
    let id = ObjectIdentifier(u)
    DispatchQueue.main.async { [self] in
      if let u = queue.first(where: { ObjectIdentifier($0) == id }) { turns.voice(u.speechString, at: Self.now) }
    }
  }
  nonisolated func speechSynthesizer(_ v: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
    let id = ObjectIdentifier(u)
    DispatchQueue.main.async { [self] in
      guard let i = queue.firstIndex(where: { ObjectIdentifier($0) == id }) else { return }
      queue.remove(at: i)
      if queue.isEmpty { turns.voice(nil, at: Self.now) }
      show()
    }
  }

  // MARK: the bar

  private func show() {
    let now = turns.words, thinking = run != nil && run === reader.run && run?.unsaid == false
    let state = !listening ? "Starting the call…" : turns.waiting.first.map { reader.editor == nil ? "Waiting for the last answer" : "Waiting: page \($0.page + 1) is being edited" }
      ?? (muted ? "Muted" : !queue.isEmpty ? "Speaking" : thinking ? "Thinking…" : "Listening")
    let words = now.isEmpty ? turns.waiting.last?.words ?? last : now
    let text = words.isEmpty ? state : "\(state)\n\(words.count > 60 ? "…" + words.suffix(60) : words)"
    guard text != shown else { return }
    shown = text
    reader.callBar.show(text, busy: !listening || thinking && queue.isEmpty, buttons: [
      (muted ? "Unmute" : "Mute", { [weak self] in self?.muted.toggle(); self?.show() }),
      ("End", { [weak self] in self?.end() }),
    ], tap: {}, close: {})   // a swipe must not hide the way to hang up
  }

  #if DEBUG
  // for the UI tests: the turns asked, and how long after the last word the last request left
  static var sent = "", spokeAt = 0.0, delay = 0.0
  #endif
}
