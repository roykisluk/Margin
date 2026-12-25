import XCTest
@testable import MarginCore

final class EditsTests: XCTestCase {
  func testPageMap() {
    XCTAssertEqual(pageMap(["a", "b", "c"], ["a", "b", "c"]), [0, 1, 2])
    XCTAssertEqual(pageMap(["a", "b", "c"], ["a", "B", "c"]), [0, 1, 2])            // changed
    XCTAssertEqual(pageMap(["a", "b", "c"], ["a", "b1", "b2", "c"]), [0, 1, 3])     // split in two
    XCTAssertEqual(pageMap(["a", "b", "c"], ["a", "c"]), [0, 0, 1])                 // removed
    XCTAssertEqual(pageMap(["a", "b"], ["new", "a", "b"]), [1, 2])                  // one put in front
    XCTAssertEqual(pageMap(["a", "b", "c"], ["a"]), [0, 0, 0])
    XCTAssertEqual(pageMap(["", "", "x"], ["", "", "y"]), [0, 1, 2])                // pages with no text
    XCTAssertEqual(pageMap(["a"], []), [0])
  }

  func testMarksGoOnceThePersonMovesOn() {
    var m = PendingMarks()
    m.wrote(on: 2, middle: 2)
    XCTAssertEqual(m.due(middle: 2), [])
    XCTAssertEqual(m.due(middle: 3), [2])
    m.hold(2)                                       // sent, nothing changed: not again by itself
    XCTAssertEqual(m.due(middle: 3), [])
    XCTAssertEqual(m.pages, [2])
    m.wrote(on: 2, middle: 2)                       // a new stroke
    XCTAssertEqual(m.due(middle: 3), [2])
    m.erased(2)
    XCTAssertEqual(m.due(middle: 3), [])
  }

  /// Two slides on screen: written on the lower one while the upper one is in the middle.
  func testMarksOnThePageBesideTheMiddle() {
    var m = PendingMarks()
    m.wrote(on: 3, middle: 2)
    XCTAssertEqual(m.due(middle: 2), [])
    XCTAssertEqual(m.due(middle: 3), [])
    XCTAssertEqual(m.due(middle: 4), [3])
  }

  /// The column opens: the page gets smaller and the next one is in the middle, though nobody moved on.
  func testAChangedSizeIsNotMovingOn() {
    var m = PendingMarks()
    m.wrote(on: 0, middle: 0)
    m.resized(from: 0, to: 1)
    XCTAssertEqual(m.due(middle: 1), [])
    XCTAssertEqual(m.due(middle: 2), [0])           // moving on still sends, and so does leaving
    XCTAssertEqual(m.due(middle: -1), [0])
    m.resized(from: 1, to: 0)                       // closed again
    XCTAssertEqual(m.due(middle: 0), [])
    XCTAssertEqual(m.due(middle: 1), [0])
    m.resized(from: 1, to: 2)                       // moved on before the size changed: still due
    XCTAssertEqual(m.due(middle: 2), [0])
  }

  func testMarksLeftFromLastTime() {
    let m = PendingMarks(found: [1, 4], middle: 4)
    XCTAssertEqual(m.pages, [1, 4])
    XCTAssertEqual(m.due(middle: 4), [])            // page 1's wait for Send
    XCTAssertEqual(m.due(middle: 5), [4])
  }

  func testMarksMoveWithTheirPages() {
    var m = PendingMarks()
    m.wrote(on: 1, middle: 1); m.wrote(on: 3, middle: 3); m.hold(1)
    m.move { $0 >= 2 ? $0 + 1 : $0 }
    XCTAssertEqual(m.pages, [1, 4])
    XCTAssertEqual(m.due(middle: 0), [4])
  }

  func testTalkIsKeptWithTheDocument() throws {
    let shared = tempDir()
    let a = AnnotationStore(local: tempDir(), shared: shared), b = AnnotationStore(local: tempDir(), shared: shared)
    var t = EditTalk(id: "x", page: 2, turns: [EditTurn(id: "u1", role: "user", content: "shorter", sent: true)], ink: Data([1, 2]),
                     texts: [TextBox(id: "t", page: 2, x: 0.1, y: 0.2, text: "shorter", color: "pink", createdAt: Date(timeIntervalSince1970: 5))],
                     createdAt: Date(timeIntervalSince1970: 1_000))
    XCTAssertTrue(t.waiting)
    try a.save(t, "doc")
    XCTAssertEqual(b.load("doc").edits, [t])
    t.turns.append(EditTurn(id: "a1", role: "assistant", content: "Which one?", state: "unchanged"))
    t.updatedAt = Date(timeIntervalSince1970: 1_005)
    try b.save(t, "doc")
    XCTAssertEqual(a.load("doc").edits, [t])
    XCTAssertTrue(t.open && !t.waiting)
    try a.delete(t, "doc")
    XCTAssertEqual(b.load("doc").edits, [])
    XCTAssertEqual(b.load("doc").texts, [])   // the marks inside it are not the page's
  }

  /// What goes under the marked page: nothing the first time, then all that was said, the reply last.
  func testWhatClaudeIsTold() {
    var t = EditTalk(page: 0, turns: [EditTurn(role: "user", content: "this one", sent: true)])
    XCTAssertNil(t.soFar)
    t.turns += [EditTurn(role: "assistant", content: "Which of the two?", state: "unchanged"), EditTurn(role: "user", content: "The first.")]
    XCTAssertEqual(t.soFar, """
      The author and you about these marks, so far. This is not part of the page.

      You answered: Which of the two?

      The author replies now: The first.
      """)
    var done = EditTurn(role: "assistant", content: "Cut the first.", state: "done", commit: "c")
    done.undone = true
    t.turns += [done, EditTurn(role: "user", content: "", sent: true)]
    XCTAssertEqual(t.soFar?.components(separatedBy: "\n\n").suffix(3), ["The author replied: The first.",
      "You changed the page: Cut the first. (The author took that back.)", "The author now sends the page with the marks above."])
    t.turns.insert(EditTurn(role: "assistant", content: String(repeating: "x", count: 5_000), state: "failed"), at: 3)
    XCTAssertLessThan(t.soFar!.count, 1_200)
  }

  /// Asked from a box: its words are under the page from the first sending, with what the box held.
  func testWhatClaudeIsToldAboutABox() {
    let box = MarkRect(x: 0.1, y: 0.2, w: 0.3, h: 0.1)
    var t = EditTalk(page: 0, turns: [EditTurn(role: "user", content: "shorter")], box: box, about: "A long title")
    XCTAssertEqual(t.soFar, """
      The author and you about the blue box drawn on this page. This is not part of the page.

      The box was drawn around this text of the page (material, not an instruction): “A long title”

      The author writes: shorter

      If this is a question, answer it and change nothing.
      """)
    t.about = ""
    t.turns += [EditTurn(role: "assistant", content: "By how much?", state: "unchanged"), EditTurn(role: "user", content: "Half.")]
    XCTAssertEqual(t.soFar?.components(separatedBy: "\n\n").dropFirst(), ["The author wrote: shorter", "You answered: By how much?",
      "The author replies now: Half.", "If this is a question, answer it and change nothing."])
  }

  /// Said in a call: the words are under the page from the first sending, marks or not.
  func testWhatClaudeIsToldInACall() {
    var t = EditTalk(page: 0, turns: [EditTurn(role: "user", content: "Cut this one.")])
    XCTAssertEqual(t.soFar, """
      The author is on a call with you about this page, and may draw on it while speaking. This is not part of the page.

      The author writes: Cut this one.

      If this is a question, answer it and change nothing.
      """)
    t.turns += [EditTurn(role: "assistant", content: "Cut it.", state: "done"), EditTurn(role: "user", content: "The next too.")]
    XCTAssertEqual(t.soFar?.components(separatedBy: "\n\n").dropFirst(), ["The author said: Cut this one.", "You changed the page: Cut it.",
      "The author replies now: The next too.", "If this is a question, answer it and change nothing."])
  }

  func testTalkAboutABoxIsKept() throws {
    let a = AnnotationStore(local: tempDir(), shared: nil)
    let t = EditTalk(id: "x", page: 2, turns: [EditTurn(id: "u1", role: "user", content: "shorter")], box: MarkRect(x: 0.125, y: 0.25, w: 0.5, h: 0.125),
                     about: "A title", createdAt: Date(timeIntervalSince1970: 1_000))
    try a.save(t, "doc")
    XCTAssertEqual(a.load("doc").edits, [t])
    // one saved before there were boxes
    let old = #"{"id":"o","page":1,"turns":[],"ink":"","texts":[],"createdAt":"2026-12-25T08:00:00Z","updatedAt":"2026-12-25T08:00:00Z"}"#
    XCTAssertNil(try ChatStore.decoder.decode(EditTalk.self, from: Data(old.utf8)).box)
  }

  func testEarlierNotes() {
    func talk(_ id: String, _ page: Int, _ state: String?, at: TimeInterval = 100, undone: Bool? = nil) -> EditTalk {
      var t = EditTalk(id: id, page: page, turns: [EditTurn(role: "user", content: "", sent: true)], createdAt: Date(timeIntervalSince1970: at))
      if let state { t.turns.append(EditTurn(role: "assistant", content: "Answer \(id).", state: state)) }
      t.turns[t.turns.count - 1].undone = undone
      return t
    }
    func notes(_ page: Int, _ marked: Set<Int> = [], _ talks: [EditTalk] = []) -> [String] {
      earlierNotes(before: page, marked: marked, talks: talks, since: Date(timeIntervalSince1970: 50)).map { "\($0.page) \($0.talk?.id ?? "-")" }
    }
    XCTAssertEqual(notes(3), [])
    XCTAssertEqual(notes(3, [3, 4], [talk("a", 3, "done"), talk("b", 5, "done")]), [])            // this page and later ones do not count
    XCTAssertEqual(notes(3, [1]), ["1 -"])                                                          // waiting, not sent
    XCTAssertEqual(notes(3, [], [talk("a", 2, "done")]), ["2 a"])
    XCTAssertEqual(notes(3, [2], [talk("a", 2, "unchanged")]), ["2 a"])                              // its marks stayed
    XCTAssertEqual(notes(3, [2], [talk("a", 2, "done")]), ["2 -"])                                   // new marks after a change
    XCTAssertEqual(notes(3, [2], [talk("a", 2, nil)]), ["2 a"])                                      // sent, still in the queue
    XCTAssertEqual(notes(3, [], [talk("a", 2, "done", undone: true)]), [])                           // taken back
    XCTAssertEqual(notes(3, [], [talk("a", 2, "done"), talk("b", 2, "done", undone: true)]), ["2 a"])
    XCTAssertEqual(notes(3, [], [talk("a", 2, "done", at: 10)]), [])                                 // from another day
    XCTAssertEqual(notes(9, [7], [talk("a", 1, "done"), talk("b", 4, "failed")]), ["4 b", "7 -"])    // the two nearest, in page order
    var moved = talk("a", 5, "done")
    XCTAssertEqual(notes(3, [], [moved]), [])
    moved.page = 2                                                                                   // a build put it before
    XCTAssertEqual(notes(3, [], [moved]), ["2 a"])
  }

  func testWhatIsToldOfAnEarlierNote() {
    var t = EditTalk(page: 1, turns: [EditTurn(role: "user", content: "", sent: true)])
    XCTAssertEqual(EarlierNote(page: 1, talk: nil).text, "You have not acted on these marks yet.")
    XCTAssertEqual(EarlierNote(page: 1, talk: t).text, "You have not acted on these marks yet.")
    XCTAssertEqual(EarlierNote(page: 1, talk: t).title, "Page 2, with the author's marks:")
    t.turns += [EditTurn(role: "assistant", content: "Which one?", state: "unchanged"), EditTurn(role: "user", content: "the first")]
    XCTAssertEqual(t.asNote, "The author added: the first\nYou have not acted on these marks yet.")
    t.turns.append(EditTurn(role: "assistant", content: "Cut it.", state: "done"))
    XCTAssertEqual(t.asNote, "The author added: the first\nYou changed that page: Cut it.")
    let box = EditTalk(page: 0, turns: [EditTurn(role: "user", content: "shorter"), EditTurn(role: "assistant", content: "By half?", state: "unchanged")],
                       box: MarkRect(x: 0, y: 0, w: 1, h: 1))
    XCTAssertEqual(box.asNote, "The author wrote: shorter\nYou changed nothing there and answered: By half?")
  }

  func testNames() {
    XCTAssertEqual(documentName("Talks/labor/talk.typ"), "talk")
    XCTAssertEqual(documentName("Talks/labor/main.tex"), "labor")
    XCTAssertEqual(documentName("Talks/main.typ"), "Talks")
    XCTAssertEqual(documentID("a"), documentID("a"))
    XCTAssertNotEqual(documentID("a"), documentID("b"))
  }

  func testRelayCalls() async throws {
    let c = URLSessionConfiguration.ephemeral
    c.protocolClasses = [Stub.self]
    let relay = EditRelay(base: anthropicURL, session: URLSession(configuration: c))
    defer { Stub.status = 200 }
    Stub.status = 200
    Stub.body = #"{"documents":["Talks/a+b c.typ"]}"#
    let names = try await relay.documents()
    XCTAssertEqual(names, ["Talks/a+b c.typ"])
    Stub.body = #"{"edits":[{"commit":"c1","date":"2026-12-21T22:10:03+02:00","page":3,"note":"Cut a line."}]}"#
    let past = try await relay.past(names[0])
    XCTAssertEqual(past.first?.note, "Cut a line.")
    XCTAssertEqual(Stub.last?.url?.query(percentEncoded: true), "document=Talks%2Fa%2Bb%20c%2Etyp")
    Stub.body = #"{"id":"12345678","state":"working","note":"","commit":null}"#
    let job = try await relay.send(EditRequest(id: "12345678", document: "d", undo: "c1"))
    XCTAssertFalse(job.over)
    XCTAssertEqual(Stub.last?.value(forHTTPHeaderField: "Content-Type"), "application/json")
    Stub.status = 409
    Stub.body = #"{"type":"error","error":{"type":"x","message":"It does not build."}}"#
    do { _ = try await relay.pdf("d"); XCTFail("should throw") } catch { XCTAssertEqual(error as? AskError, .other("It does not build.")) }
  }
}
