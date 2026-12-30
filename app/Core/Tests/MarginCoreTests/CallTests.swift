import XCTest
@testable import MarginCore

final class CallTests: XCTestCase {
  private let free: (Int) -> Bool = { _ in false }

  /// Says `text` a word every 0.2 s from `at`; returns when the last word came.
  @discardableResult private func say(_ text: String, _ c: inout CallTurns, at: Double, done: Bool = false) -> Double {
    let w = text.split(separator: " ")
    for n in w.indices { _ = c.heard(w[...n].joined(separator: " "), done: false, at: at + 0.2 * Double(n)) }
    if done { _ = c.heard(text, done: true, at: at + 0.2 * Double(w.count)) }
    return at + 0.2 * Double(w.count - 1)
  }

  func testSilenceEndsATurn() {
    var c = CallTurns()
    XCTAssertNil(c.due(at: 9, page: 0, busy: free))
    var end = say("What does this mean?", &c, at: 10)
    XCTAssertNil(c.due(at: end + 0.7, page: 3, busy: free))
    XCTAssertEqual(c.due(at: end + 0.9, page: 3, busy: free), .init(words: "What does this mean?", page: 3))
    XCTAssertNil(c.due(at: end + 5, page: 3, busy: free))
    end = say("What does this mean? And the", &c, at: end + 6)   // the same phrase, still open; no whole sentence
    XCTAssertEqual(c.words, "And the")
    XCTAssertNil(c.due(at: end + 1.4, page: 3, busy: free))
    XCTAssertEqual(c.due(at: end + 1.6, page: 3, busy: free)?.words, "And the")
    XCTAssertNil(c.due(at: 99, page: 3, busy: free))
  }

  func testWordsWhileMutedAreNotSent() {
    var c = CallTurns()
    _ = c.heard("Explain this.", done: false, at: 1)
    c.deaf("Explain this. Yes, coming", done: false)   // to somebody in the room
    XCTAssertEqual(c.due(at: 2, page: 0, busy: free)?.words, "Explain this.")
    _ = c.heard("Explain this. Yes, coming in a minute. And this one?", done: true, at: 3)
    XCTAssertEqual(c.words, "in a minute. And this one?")   // what is said after Unmute counts
    var d = CallTurns()
    d.deaf("Not for you.", done: true)
    XCTAssertEqual(d.words, "")
    _ = d.heard("For you.", done: true, at: 1)
    XCTAssertNil(d.due(at: 2, page: 1, busy: { _ in true }))
    d.move { $0 + 1 }
    XCTAssertEqual(d.due(at: 3, page: 1, busy: free), .init(words: "For you.", page: 2))
  }

  /// The final form of a phrase that was already sent may have a word more: that is no new turn. A new phrase is.
  func testTheTranscribersLastWordIsNoTurn() {
    var c = CallTurns()
    let end = say("And why is the coefficient negative?", &c, at: 10)
    XCTAssertNotNil(c.due(at: end + 0.9, page: 0, busy: free))
    XCTAssertFalse(c.heard("And why is that the coefficient negative?", done: true, at: end + 1.2))
    XCTAssertFalse(c.heard(".", done: true, at: end + 1.2))
    XCTAssertNil(c.due(at: end + 9, page: 0, busy: free))
    XCTAssertTrue(c.heard("No", done: false, at: 30))
    XCTAssertEqual(c.words, "No")
  }

  func testPhrasesOfOneTurnAreJoined() {
    var c = CallTurns()
    say("Make this shorter.", &c, at: 10, done: true)
    say("And the title too.", &c, at: 10.8, done: true)
    XCTAssertEqual(c.due(at: 13, page: 1, busy: free)?.words, "Make this shorter. And the title too.")
  }

  func testThePenHoldsTheTurn() {
    var c = CallTurns()
    c.pen(down: true, at: 10)
    say("Cut this one.", &c, at: 10, done: true)
    XCTAssertNil(c.due(at: 20, page: 0, busy: free))
    c.pen(down: false, at: 20)
    XCTAssertNil(c.due(at: 20.5, page: 0, busy: free))
    XCTAssertEqual(c.due(at: 20.8, page: 0, busy: free)?.words, "Cut this one.")
    c.pen(down: true, at: 30)
    c.pen(down: false, at: 31)
    XCTAssertNil(c.due(at: 40, page: 0, busy: free))   // a mark without words is no turn
  }

  func testABusyPageWaitsAndOthersPass() {
    var c = CallTurns()
    say("Cut this.", &c, at: 10, done: true)
    XCTAssertNil(c.due(at: 12, page: 0) { $0 == 0 })
    XCTAssertEqual(c.waiting, [.init(words: "Cut this.", page: 0)])
    say("And this.", &c, at: 13, done: true)
    XCTAssertNil(c.due(at: 15, page: 0) { $0 == 0 })
    say("Bigger here.", &c, at: 16, done: true)
    XCTAssertEqual(c.due(at: 18, page: 1) { $0 == 0 }, .init(words: "Bigger here.", page: 1))
    XCTAssertEqual(c.due(at: 19, page: 1, busy: free), .init(words: "Cut this. And this.", page: 0))
    XCTAssertEqual(c.waiting, [])
  }

  func testTalkingOverTheVoiceButNotItsEcho() {
    var c = CallTurns()
    c.voice("The discount rate is low, so the household is patient.", at: 10)
    XCTAssertFalse(c.heard("The", done: false, at: 10.5))
    XCTAssertFalse(c.heard("The discount rate is no so the household", done: false, at: 11))
    XCTAssertFalse(c.heard("The discount rate is no so the household is patient", done: true, at: 13))
    XCTAssertNil(c.due(at: 20, page: 0, busy: free))
    XCTAssertTrue(c.heard("Wait", done: false, at: 21))
    c.voice(nil, at: 21)
    XCTAssertTrue(c.heard("Wait what is patient?", done: false, at: 21.5))
    XCTAssertEqual(c.due(at: 23, page: 0, busy: free)?.words, "Wait what is patient?")
    _ = c.heard("Wait what is patient?", done: true, at: 23.1)
    XCTAssertTrue(c.heard("The discount rate", done: false, at: 30))   // long after: the person's own words
  }

  /// Going on before the answer was heard makes one question; after it, a new one.
  func testMoreWordsBeforeTheAnswerJoinTheQuestion() {
    var c = CallTurns()
    say("What does this mean?", &c, at: 10, done: true)
    XCTAssertNotNil(c.due(at: 12, page: 2, busy: free))
    XCTAssertTrue(c.heard("This one", done: false, at: 12.5))
    XCTAssertEqual(c.again(), .init(words: "What does this mean?", page: 2))
    XCTAssertEqual(c.due(at: 15, page: 2, busy: free)?.words, "What does this mean? This one")
    c.voice("It is a rate.", at: 16)
    XCTAssertNil(c.again())
  }

  /// The turn is about the marked page if that was on the screen when the person began to speak, else about the one they look at.
  func testAMarkCountsWhileItsPageIsInSight() {
    var c = CallTurns()
    c.mark(0)
    XCTAssertNil(c.due(at: 5, page: 4, seen: { $0 == 4 }, busy: free))   // marked, then scrolled on without a word
    say("Make this shorter.", &c, at: 10, done: true)
    XCTAssertEqual(c.due(at: 12, page: 4, seen: { $0 == 4 }, busy: free)?.page, 4)
    c.mark(0)
    XCTAssertNil(c.due(at: 20, page: 1, seen: { $0 < 2 }, busy: free))
    say("And this.", &c, at: 21, done: true)
    XCTAssertEqual(c.due(at: 23, page: 4, seen: { $0 == 4 }, busy: free)?.page, 0)   // scrolled on after speaking
    c.mark(0)
    say("Cut it.", &c, at: 30, done: true)
    XCTAssertNil(c.due(at: 32, page: 0) { $0 == 0 })
    say("Bigger here.", &c, at: 33, done: true)
    XCTAssertEqual(c.due(at: 35, page: 1) { $0 == 0 }, .init(words: "Bigger here.", page: 1))   // the mark went with the waiting turn
  }

  func testAJoinedQuestionKeepsItsPage() {
    var c = CallTurns()
    c.mark(2)
    say("What does this mean?", &c, at: 10, done: true)
    XCTAssertEqual(c.due(at: 12, page: 3, busy: free)?.page, 2)
    XCTAssertTrue(c.heard("The red one", done: true, at: 12.5))
    XCTAssertNotNil(c.again())
    XCTAssertEqual(c.due(at: 15, page: 3, seen: { $0 == 3 }, busy: free), .init(words: "What does this mean? The red one", page: 2))
    XCTAssertTrue(c.heard("No, here.", done: true, at: 15.5))
    XCTAssertNotNil(c.again())
    c.mark(3)
    XCTAssertEqual(c.due(at: 18, page: 3, busy: free)?.page, 3)   // a new mark wins
  }

  /// The transcriber may still change the words that were sent: only what comes after them is new.
  func testRevisedWordsAreNotSentAgain() {
    var c = CallTurns()
    var end = say("Make this shorter.", &c, at: 10)
    XCTAssertNotNil(c.due(at: end + 0.9, page: 0, busy: free))
    XCTAssertFalse(c.heard("Make it a bit shorter.", done: false, at: end + 1))
    XCTAssertTrue(c.heard("Make it a bit shorter. And the title", done: false, at: end + 2))
    XCTAssertEqual(c.words, "And the title")
    c = CallTurns()
    end = say("Cut the second one here.", &c, at: 10)
    XCTAssertNotNil(c.due(at: end + 0.9, page: 0, busy: free))
    XCTAssertTrue(c.heard("Cut the 2nd here. Then", done: false, at: end + 1))   // fewer words than before
    XCTAssertEqual(c.words, "Then")
  }

  /// The person speaks into Claude's sentence, and the transcriber puts both in one phrase.
  func testTheVoicesWordsBeforeThePersonsAreDropped() {
    var c = CallTurns()
    c.voice("The discount rate is low, so the household is patient.", at: 10)
    XCTAssertFalse(c.heard("The discount rate", done: false, at: 11))
    XCTAssertTrue(c.heard("The discount rate is wait what", done: false, at: 11.5))
    c.voice(nil, at: 11.5)
    XCTAssertEqual(c.words, "wait what")
    XCTAssertTrue(c.heard("The discount rate is. Wait, what is patient?", done: true, at: 12.5))
    XCTAssertEqual(c.due(at: 14, page: 0, busy: free)?.words, "Wait, what is patient?")
    // Claude is silent: the same words are the person's
    XCTAssertTrue(c.heard("The discount rate is low, why?", done: true, at: 14.5))
    XCTAssertEqual(c.words, "The discount rate is low, why?")
  }

  func testSentencesAreSpokenAsTheyArrive() {
    var s = SpokenSentences()
    XCTAssertEqual(s.next("The rate is"), [])
    XCTAssertEqual(s.next("The rate is **low**, e.g. 2.5 percent."), [])   // may go on: "percent.) "
    XCTAssertEqual(s.next("The rate is **low**, e.g. 2.5 percent. So $\\rho = 1. 5$ is"), ["The rate is low, e.g. 2.5 percent."])
    XCTAssertEqual(s.next("The rate is **low**, e.g. 2.5 percent. So $\\rho = 1. 5$ is small", end: true), ["So rho = 1. 5 is small"])
    XCTAssertEqual(s.next("The rate is **low**, e.g. 2.5 percent. So $\\rho = 1. 5$ is small", end: true), [])
  }

  func testSignsAreNotSpoken() {
    XCTAssertEqual(SpokenSentences.plain("## See $\\beta_t$ and $\\frac{a}{b}$, or [this](https://example.com)"),
                   "See beta t and the formula on the screen, or this")
    XCTAssertEqual(SpokenSentences.plain("- `one`"), "one")
  }

  /// Said into Claude's answer: the voice goes on, and the words wait for its end, without what the microphone caught of it.
  func testWordsIntoAnAnswerWait() {
    var c = CallTurns()
    say("What is rho?", &c, at: 10, done: true)
    XCTAssertNotNil(c.due(at: 12, page: 0, busy: free))
    c.voice("It is the rate at which a household discounts later consumption.", at: 13)
    XCTAssertTrue(c.heard("And what about beta", done: false, at: 14))
    XCTAssertNil(c.again())   // answered: the first question is not taken back
    XCTAssertTrue(c.heard("And what about beta at which a household discounts later is it the same?", done: true, at: 15))
    XCTAssertNil(c.due(at: 17, page: 0, busy: { _ in true }))
    XCTAssertEqual(c.waiting, [.init(words: "And what about beta is it the same?", page: 0)])
    c.voice(nil, at: 20)
    XCTAssertEqual(c.due(at: 20.1, page: 0, busy: free)?.words, "And what about beta is it the same?")
  }

  /// A drawing is shown, not read aloud, also while it is only half there.
  func testDrawingsAreNotSpoken() {
    var s = SpokenSentences()
    let words = "Here it is. ", drawing = "\n```vega-lite\n{\"a\": 1.\n}\n```\n"
    XCTAssertEqual(s.next(words + "\n```vega-lite\n{\"a\": 1.\n"), ["Here it is."])
    XCTAssertEqual(s.next(words + drawing + "It rises. "), ["It rises."])
    XCTAssertEqual(s.next(words + drawing + "It rises. Then not", end: true), ["Then not"])
  }
}
