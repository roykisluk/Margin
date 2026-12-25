import XCTest
@testable import MarginCore

final class RequestTests: XCTestCase {
  func body(_ q: Question, _ asked: String, paper: Paper = Paper(title: "T", pages: ["alpha", "beta"])) -> [String: Any] {
    try! JSONSerialization.jsonObject(with: messagesBody(paper: paper, question: q, png: Data([1, 2, 3]), askedTurn: asked)) as! [String: Any]
  }
  func question(text: String = "the rate rho") -> Question {
    Question(id: "q", page: 1, rect: MarkRect(x: 0, y: 0, w: 1, h: 1), text: text, turns: [
      Turn(id: "u1", role: "user", content: "what is rho?"),
      Turn(id: "a1", role: "assistant", content: "the discount rate", parent: "u1"),
      Turn(id: "u2", role: "user", content: "left branch", parent: "a1"),
      Turn(id: "a2", role: "assistant", content: "left answer", parent: "u2"),
      Turn(id: "u3", role: "user", content: "right branch", parent: "a1", quote: "discount rate"),
    ])
  }

  func testPathOnly() {
    let msgs = body(question(), "u3")["messages"] as! [[String: Any]]
    XCTAssertEqual(msgs.map { $0["role"] as! String }, ["user", "assistant", "user"])
    let last = msgs[2]["content"] as! String
    XCTAssertTrue(last.hasPrefix("About this passage of your answer: \"discount rate\""))
    XCTAssertTrue(last.hasSuffix("right branch"))
    XCTAssertFalse(String(data: try! JSONSerialization.data(withJSONObject: msgs), encoding: .utf8)!.contains("left"))
    let first = msgs[0]["content"] as! [[String: Any]]
    XCTAssertEqual(first[0]["type"] as? String, "image")
    let text = first[1]["text"] as! String
    XCTAssertTrue(text.contains("<marked_area page=\"2\">\nthe rate rho\n</marked_area>"))
    XCTAssertTrue(text.hasSuffix("The reader's question about the marked area: what is rho?"))
  }

  func testNoText() {
    let first = (body(question(text: ""), "u1")["messages"] as! [[String: Any]])[0]["content"] as! [[String: Any]]
    XCTAssertTrue((first[1]["text"] as! String).contains("(no extractable text — rely on the image)"))
  }

  func testCachedBlockStable() {
    var other = question(); other.id = "q2"; other.rect = MarkRect(x: 0.5, y: 0.5, w: 0.1, h: 0.1); other.text = "else"
    let enc = { (b: [String: Any]) in try! JSONSerialization.data(withJSONObject: b["system"]!, options: .sortedKeys) }
    XCTAssertEqual(enc(body(question(), "u1")), enc(body(other, "u3")))
    let sys = body(question(), "u1")["system"] as! [[String: Any]]
    XCTAssertEqual((sys[1]["cache_control"] as! [String: String])["ttl"], "1h")
    XCTAssertTrue((sys[1]["text"] as! String).hasPrefix("<paper title=\"T\">"))
  }

  /// In a call the marked page goes with the turn asked now, on whichever page the call is by then; the paper's block stays the same.
  func testATurnOfACall() {
    let data = messagesBody(paper: Paper(title: "T", pages: ["alpha", "beta"]), question: question(), png: Data([1, 2, 3]), askedTurn: "u2", call: 0)
    let b = try! JSONSerialization.jsonObject(with: data) as! [String: Any], msgs = b["messages"] as! [[String: Any]]
    XCTAssertEqual(msgs[0]["content"] as? String, "what is rho?")
    XCTAssertEqual(msgs[1]["content"] as? String, "the discount rate")
    let last = msgs[2]["content"] as! [[String: Any]], text = last[1]["text"] as! String
    XCTAssertEqual(last[0]["type"] as? String, "image")
    XCTAssertTrue(text.hasPrefix("The attached image is page 1 ") && text.contains("voice call") && text.hasSuffix("The reader says: left branch"))
    XCTAssertEqual(b["system"] as? NSArray, body(question(), "u1")["system"] as? NSArray)
    XCTAssertEqual((b["output_config"] as? [String: String])?["effort"], "low")
  }

  func testSettings() {
    let b = body(question(), "u1")
    XCTAssertEqual(b["model"] as? String, "claude-opus-5-6")
    XCTAssertEqual(b["stream"] as? Bool, true)
    XCTAssertEqual((b["output_config"] as? [String: String])?["effort"], "medium")
    XCTAssertEqual(b["fallbacks"] as? String, "default")
    XCTAssertNil(b["thinking"])
  }
}
