import Foundation

/// The turns of a call: what was heard and what the pen does go in, each with its time in seconds; out comes what is to be sent,
/// for which page. A turn is over once nothing new was said for a moment and the pen has rested. One for a page that is
/// busy (being edited, or Claude is still answering) waits, and what is said about that page meanwhile joins it.
public struct CallTurns {
  public struct Said: Equatable {
    public var words: String, page: Int
    public init(words: String, page: Int) { self.words = words; self.page = page }
  }
  /// Silence that ends a turn: after a whole sentence, and after words that do not look like one. The transcriber gives its
  /// words up to 1.3 s apart while someone speaks, and puts the full stop once it hears the voice go down.
  static let quiet = 0.8, unsure = 1.5
  /// How long the pen must have been up.
  static let rest = 0.7

  private var said: [String] = []        // whole phrases
  private var phrase: [Substring] = []   // the one being said
  private var sent = 0                   // so many words of it went with the last turn: the transcriber still holds it open
  private var fresh = false              // more of it was heard since
  private var changed = 0.0, lifted = -Double.infinity
  private var spoken: [Substring] = [], silent = Double.infinity   // what Claude's voice has said lately, and when it ended
  private var asked: Said?
  private var marked: Int?, left = false   // the page marked since the last turn; out of sight when the person began to speak
  private var over = false                 // Claude's voice was on during this phrase
  private var mixed = false                // the person spoke while it was on, and it went on: its words may be among theirs
  public private(set) var waiting: [Said] = []

  public init() {}

  /// What was said since the last turn.
  public var words: String { (said + [own(phrase.dropFirst(sent))]).filter { !$0.isEmpty }.joined(separator: " ") }

  /// The phrase so far. True when it is the person talking and not Claude's own voice coming back through the microphone.
  /// The voice goes on all the same: what is said into an answer comes after it.
  public mutating func heard(_ text: String, done: Bool, at now: Double) -> Bool {
    let new = text.split(whereSeparator: \.isWhitespace).filter { $0.contains(where: \.isLetter) || $0.contains(where: \.isNumber) }
    defer { if done { phrase = []; sent = 0; fresh = false; over = false } }
    if sent > 0, !new.prefix(sent).map(Self.bare).elementsEqual(phrase.prefix(sent).map(Self.bare)) {
      // the transcriber changed the words that were sent: they end where their last word is now
      let last = Self.bare(phrase[sent - 1])
      if let i = [0, 1, -1, 2, -2].map({ sent - 1 + $0 }).first(where: { new.indices.contains($0) && Self.bare(new[$0]) == last }) {
        sent = i + 1
        phrase = Array(new.prefix(sent))
      } else if !fresh, new.count - sent < 3 { return false }
    }
    guard new.count > sent else { return false }
    if now < silent { over = true; mixed = true }
    if now - silent < 1.5, isEcho(new.dropFirst(sent)) {
      if !done { phrase = Array(phrase.prefix(sent)) }
      return false
    }
    if done, sent > 0, !fresh, new.count - sent < 3 { return false }   // only the transcriber's last word on what was sent
    if over {   // the person spoke into Claude's sentence
      sent += echoed(new.dropFirst(sent))
      guard new.count > sent else { phrase = new; return false }
      over = false
    }
    fresh = sent > 0
    if !done, new == phrase { return false }
    phrase = new
    changed = now
    if done { said.append(own(new.dropFirst(sent))) }
    return true
  }

  /// The phrase so far, said with the microphone muted: not for Claude. What was said before stays.
  public mutating func deaf(_ text: String, done: Bool) {
    if sent < phrase.count { said.append(phrase.dropFirst(sent).joined(separator: " ")) }
    phrase = done ? [] : text.split(whereSeparator: \.isWhitespace).filter { $0.contains(where: \.isLetter) || $0.contains(where: \.isNumber) }
    sent = phrase.count
    fresh = false
    over = false
  }

  /// The pen changed this page.
  public mutating func mark(_ page: Int) { marked = page; left = false }

  /// The pages are numbered anew.
  public mutating func move(_ to: (Int) -> Int) {
    for i in waiting.indices { waiting[i].page = to(waiting[i].page) }
    asked = asked.map { Said(words: $0.words, page: to($0.page)) }
    marked = marked.map(to)
  }

  /// The pen touched the page, or left it.
  public mutating func pen(down: Bool, at now: Double) { lifted = down ? .infinity : now }

  /// Claude's voice starts a sentence; nil: it has said all.
  public mutating func voice(_ sentence: String?, at now: Double) {
    guard let sentence else { silent = min(silent, now); return }
    if now - silent > 1.5 { spoken = [] }
    spoken = (spoken + sentence.split(whereSeparator: \.isWhitespace)).suffix(80)
    silent = .infinity
    asked = nil   // it was answered
  }

  /// Nearly all of the words are Claude's, in its order. One word is enough: a phrase begins with one.
  private func isEcho(_ words: ArraySlice<Substring>) -> Bool {
    var i = spoken.startIndex, same = 0
    for w in words.map(Self.bare) where !w.isEmpty {
      if let j = spoken[i...].firstIndex(where: { Self.bare($0) == w }) { same += 1; i = j + 1 }
    }
    return Double(same) >= 0.8 * Double(words.count)
  }
  /// So many of the first words are Claude's, one right after another. Fewer than three may be the person's own.
  private func echoed(_ words: ArraySlice<Substring>) -> Int {
    let said = spoken.map(Self.bare).filter { !$0.isEmpty }, new = words.map(Self.bare)
    let n = said.indices.map { i in zip(said[i...], new).prefix { $0 == $1 }.count }.max() ?? 0
    return n < 3 ? 0 : n
  }
  /// A phrase spoken into Claude's answer without what the microphone caught of that: runs of four or more of its words in its order.
  private func own(_ words: ArraySlice<Substring>) -> String {
    guard mixed else { return words.joined(separator: " ") }
    let said = spoken.map(Self.bare).filter { !$0.isEmpty }, all = Array(words), new = all.map(Self.bare)
    var out: [Substring] = [], i = 0
    while i < all.count {
      let n = said.indices.map { j in zip(said[j...], new[i...]).prefix { $0 == $1 }.count }.max() ?? 0
      if n < 4 { out.append(all[i]); i += 1 } else { i += n }
    }
    return out.joined(separator: " ")
  }
  private static func bare(_ w: Substring) -> String { w.lowercased().filter { $0.isLetter || $0.isNumber } }

  /// The turn to send now, if there is one. It is about the marked page if that was in sight (`seen`) when the person began to
  /// speak, else about `page`, the one they look at. `longer`: more silence, for what cannot be
  /// called back.
  public mutating func due(at now: Double, page: Int, seen: (Int) -> Bool = { _ in true }, longer: Double = 0, busy: (Int) -> Bool) -> Said? {
    let words = self.words
    if words.isEmpty, let marked { left = !seen(marked) }
    let page = left ? page : marked ?? page
    let whole = phrase.count <= sent || ".?!…".contains(phrase.last!.last!)
    if !words.isEmpty, now - changed >= (whole ? Self.quiet : Self.unsure) + longer, now - lifted >= Self.rest {
      said = []
      sent = phrase.count
      fresh = false
      marked = nil
      left = false
      mixed = false
      if let i = waiting.firstIndex(where: { $0.page == page }) { waiting[i].words += " " + words } else { waiting.append(Said(words: words, page: page)) }
    }
    guard let i = waiting.firstIndex(where: { !busy($0.page) }) else { return nil }
    asked = waiting.remove(at: i)
    return asked
  }

  /// The person went on (more words, another mark) before the last turn was answered: its words come before the new ones,
  /// and it stays about its page unless another was marked. Returns the turn to forget.
  public mutating func again() -> Said? {
    guard let a = asked else { return nil }
    said.insert(a.words, at: 0)
    if marked == nil || left { mark(a.page) }
    asked = nil
    return a
  }
}

/// Cuts an answer into sentences while it is being written, as they are to be spoken.
public struct SpokenSentences {
  private var given = 0
  public init() {}

  /// The sentences that are complete in `text`, all of the answer so far, and were not given yet; with `end` also the rest.
  public mutating func next(_ text: String, end: Bool = false) -> [String] {
    // a drawing is for the eyes; one still being written holds back what comes after it
    let text = text.replacing(#/```.*?```/#.dotMatchesNewlines(), with: "")[...]
    var out: [String] = []
    let all = Array(text.range(of: "```").map { text[..<$0.lowerBound] } ?? text)
    var from = given, i = given, math = false
    while i < all.count {
      if all[i] == "$" { math.toggle() }
      var j = i + 1
      if !math, ".?!…".contains(all[i]) {
        while j < all.count, "\"”’)*_".contains(all[j]) { j += 1 }
      }
      let over = all[i] == "\n" || (!math && ".?!…".contains(all[i]) && j < all.count && all[j].isWhitespace && !Self.short(all[from...i]))
      if over { out.append(Self.plain(String(all[from..<j]))); from = j }
      i = j
    }
    given = from
    if end { out.append(Self.plain(String(all[from...]))); given = all.count }
    return out.filter { $0.contains(where: \.isLetter) || $0.contains(where: \.isNumber) }
  }

  /// "e.g.", "vs.", "J.": no end of a sentence.
  private static func short(_ s: ArraySlice<Character>) -> Bool {
    guard s.last == "." else { return false }
    let w = String(s.dropLast().reversed().prefix { !$0.isWhitespace && $0 != "(" }.reversed()).lowercased()
    return w.count == 1 && w != "i" && w.first!.isLetter || ["e.g", "i.e", "vs", "al", "eq", "sec", "fig", "dr", "mr", "prof", "cf"].contains(w)
  }

  /// Without markdown and LaTeX: the voice would read their signs.
  static func plain(_ s: String) -> String {
    s.replacing(#/\$\$.*?\$\$/#.dotMatchesNewlines(), with: "the formula on the screen")
      .replacing(#/\$([^$]*)\$/#) { m in
        m.1.contains(#/\\(frac|sum|int|begin|prod|left)/#) ? "the formula on the screen"
          : m.1.replacing(#/\\[,;! ]/#, with: " ").filter { !"\\{}$".contains($0) }.replacing("_", with: " ").replacing("^", with: " to the ")
      }
      .replacing(#/\[([^\]]*)\]\([^)]*\)/#) { String($0.1) }
      .replacing(#/^\s*(\#+|[-*•]|\d+\.)\s+/#.anchorsMatchLineEndings(), with: "")
      .replacing(#/[*`]|__/#, with: "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
