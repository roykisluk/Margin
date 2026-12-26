import UIKit
import PDFKit
import MarginCore

/// Typing by speaking. Two ways in: the microphone in the chat, for its ask box, and the Dictate tool (V, or a finger's tap where Tools says
/// so), for a text on the page where it is tapped. ⌘ D speaks into whatever text is open. Words go in at the cursor, as they are heard,
/// and stay there to be read, corrected and sent by hand. While it listens the keys are the
/// reader's, so that V and Esc end it and no keyboard covers an iPad's page; typing in the text ends it too.
@MainActor final class Dictation {
  unowned let reader: ReaderController
  let bar = EditBar("dictation")
  private(set) var on = false {
    didSet {
      item.isSelected = on; item.image = UIImage(systemName: on ? "mic.fill" : "mic"); item.tintColor = on ? .systemRed : nil
      reader.panel.call("mic", on)
    }
  }

  private enum Place { case field(UITextView), chat }
  private let ear = Ear()
  private var place: Place?          // where the words go; still set after a stop, until the last ones came
  private var phrase: (start: Int, text: String, cursor: NSRange)?   // the one being heard, in a field, and what the field held then
  private var hadKeys = false
  private weak var page: PDFPage?    // the page it began on
  private var turn = 0
  private var work = Task<Void, Never> {}   // starts and stops, one after another

  init(_ reader: ReaderController) {
    self.reader = reader
    ear.heard = { [weak self] in self?.heard($0, done: $1) }
    ear.ended = { [weak self] why in self?.leave(); self?.say(why) }
  }

  /// A live deck's button. A long press (a right click on the Mac) offers the languages.
  lazy var item = UIBarButtonItem(title: "Dictate", image: UIImage(systemName: "mic"), primaryAction: UIAction { [weak self] _ in self?.toggle() },
                                  menu: languages)
  var languages: UIMenu { UIMenu(title: "Spoken Language", image: UIImage(systemName: "globe"), children: [UIDeferredMenuElement.uncached { [weak self] done in
    done(Ear.languages.sorted { $0.value < $1.value }.map { code, name in
      UIAction(title: name, state: Ear.language == code ? .on : .off) { _ in self?.stop(); Ear.language = code }
    })
  }]) }

  func toggle(typing: Bool? = nil) { if !stop(typing: typing) { start() } }

  func toggleInChat() { if !stop() { start(inChat: true) } }

  /// `p`: where the page was tapped, for a text there.
  func start(at p: CGPoint? = nil, inChat: Bool = false) {
    guard Ear.works, !on, reader.pdfView.document != nil else { return }
    let first = UIResponder.first as? UIView
    page = reader.middlePage.flatMap { reader.pdfView.document?.page(at: $0) }
    guard let to = inChat ? .chat : open(at: p, first) else { return }
    if case .field(let v) = to { hadKeys = v === first } else { hadKeys = first?.isDescendant(of: reader.panel.view) == true }
    reader.call?.end()   // one microphone
    reader.callBar.hide()
    turn += 1
    on = true
    reader.becomeFirstResponder()
    show("Getting ready to listen…", busy: true, "Stop") { [weak self] in self?.stop() }
    work = Task { [weak self, work, turn] in
      await work.value
      guard let self, on, turn == self.turn else { return }
      (place, phrase) = (to, nil)
      do {
        try await ear.start(language: Ear.language, echo: false)
        if on, turn == self.turn { show("Listening…", busy: false, "Stop") { [weak self] in self?.stop() } }
      } catch {
        guard on, turn == self.turn else { return }
        stop()
        say(error.localizedDescription)
      }
    }
  }

  /// The words stay, and the last ones still come. The text gets the keys if it had them, or if `typing`: a keyboard is in use (nil: on the Mac).
  /// False if it was not listening.
  @discardableResult func stop(typing: Bool? = nil) -> Bool {
    guard on else { return false }
    let keys = typing ?? ReaderController.mac || hadKeys, to = place
    end()
    if keys {
      switch to {
      case .field(let v): v.becomeFirstResponder()
      case .chat: reader.panel.takeKeys()
      case nil: break
      }
    }
    return true
  }

  /// The text is going away, or the person typed in it: it keeps what it shows, and nothing more is put in.
  func leave() {
    place = nil
    if on { end() }
  }
  func leave(_ v: UITextView) { if case .field(v) = place { leave() } }

  /// Scrolled: the page it began on is out of sight.
  func scrolled() { if on, let page, !reader.pdfView.visiblePages.contains(page) { stop() } }

  private func end() {
    on = false
    bar.hide()
    work = Task { [work] in
      await ear.stop()   // at once: a start still under way ends with it
      await work.value
      place = nil
    }
  }

  private func say(_ why: String) { show(why, busy: false, "OK") { [weak self] in self?.bar.hide() } }
  /// Closing the bar (a swipe up, a middle click) does what its button does.
  private func show(_ text: String, busy: Bool, _ button: String, press: @escaping () -> Void) {
    bar.show(text, busy: busy, buttons: [(button, press)], tap: {}, close: press)
  }

  /// Tapped: a text there, a note on a live deck. Else the text that is open, the one with the keys first; else a new one: a text in the
  /// Text and Dictate tools, a note on a live deck, or an Ask box, at the pointer or in the middle of what is seen.
  private func open(at p: CGPoint?, _ first: UIView?) -> Place? {
    let r = reader, chat = r.chat != nil || r.talk != nil
    var field: Place? { (r.texts.input ?? r.liveMarks.card?.input).map(Place.field) }
    if p == nil {
      if chat, first?.isDescendant(of: r.panel.view) == true { return .chat }
      if let field { return field }
      if chat { return .chat }
    }
    let at = p ?? r.pointer ?? CGPoint(x: r.pdfView.bounds.midX, y: r.pdfView.bounds.midY)
    if r.tool == .text || r.live == nil && (p != nil || r.tool == .dictate) { r.texts.tap(at: at) } else { r.ask(at: at) }
    return field ?? (r.chat == nil ? nil : .chat)
  }

  private struct Heard: Encodable { let turn: Int, text: String, spaced: String, done: Bool }

  /// Each time the phrase comes again, longer, it takes its own place.
  private func heard(_ words: String, done: Bool) {
    switch place {
    case .chat: reader.panel.call("dictate", Heard(turn: turn, text: dictated(words, after: nil), spaced: dictated(words, after: "a"), done: done))
    case .field(let v):
      if let p = phrase, v.text != p.text || v.selectedRange != p.cursor { return leave() }   // typed or moved the cursor meanwhile
      let start = phrase?.start ?? NSMaxRange(v.selectedRange), to = NSMaxRange(v.selectedRange)
      guard v.window != nil, let a = v.position(from: v.beginningOfDocument, offset: start), let b = v.position(from: v.beginningOfDocument, offset: to),
            let r = v.textRange(from: a, to: b) else { return leave() }
      let new = dictated(words, after: (v.text as NSString).substring(to: start).last)
      v.replace(r, withText: new)
      v.selectedRange = NSRange(location: start + new.utf16.count, length: 0)
      v.delegate?.textViewDidChange?(v)
      phrase = done ? nil : (start, v.text, v.selectedRange)
    case nil: break
    }
  }
}
