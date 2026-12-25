import XCTest
@testable import MarginCore

final class ClaudeStreamTests: XCTestCase {
  func testParse() {
    XCTAssertEqual(parse(line: #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi"}}"#), .text("Hi"))
    XCTAssertNil(parse(line: #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":""}}"#))
    XCTAssertEqual(parse(line: #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{}}"#), .finished("end_turn"))
    XCTAssertEqual(parse(line: #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#), .failed("Overloaded"))
    XCTAssertNil(parse(line: #"data: {"type":"something_new"}"#))
    XCTAssertNil(parse(line: ": ping"))
    XCTAssertNil(parse(line: "event: message_start"))
  }

  override func tearDown() { Stub.status = 200; Stub.body = "" }

  func session() -> URLSession {
    let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [Stub.self]; return URLSession(configuration: c)
  }

  func testBadKey() async {
    Stub.status = 401; Stub.body = #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#
    do { for try await _ in ask(body: Data(), key: "k", session: session()) {}; XCTFail("no throw") }
    catch { XCTAssertEqual(error as? AskError, .badKey) }
  }

  func testCutOff() async {
    Stub.body = [#"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"a"}}"#,
                 #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"b"}}"#].joined(separator: "\n\n") + "\n\n"
    var got: [String] = []
    do { for try await s in ask(body: Data(), key: "k", session: session()) { got.append(s) }; XCTFail("no throw") }
    catch { XCTAssertEqual(got, ["a", "b"]) }
  }

  func testComplete() async throws {
    Stub.body = [#"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"a"}}"#,
                 #"data: {"type":"message_delta","delta":{"stop_reason":"max_tokens"}}"#,
                 #"data: {"type":"message_stop"}"#].joined(separator: "\n\n") + "\n\n"
    var got: [String] = []
    for try await s in ask(body: Data(), key: "k", session: session()) { got.append(s) }
    XCTAssertEqual(got, ["a", cutShortNote])
  }

  func testRepository() async throws {
    Stub.body = #"{"repositories":["A","B"]}"#
    let names = try await repositories(base: anthropicURL, session: session())
    XCTAssertEqual(names, ["A", "B"])
    Stub.body = #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}"# + "\n\n"
    for try await _ in ask(body: Data(), key: "k", repository: "A", session: session()) {}
    XCTAssertEqual(Stub.last?.value(forHTTPHeaderField: "X-Relay-Repository"), "A")
    for try await _ in ask(body: Data(), key: "k", session: session()) {}
    XCTAssertNil(Stub.last?.value(forHTTPHeaderField: "X-Relay-Repository"))
  }

  /// One real question and a follow-up; runs only with MARGIN_KEY set (any value for a relay at MARGIN_URL). Costs a
  /// few cents on the API.
  func testRealFollowUpUsesCache() async throws {
    let env = ProcessInfo.processInfo.environment
    guard let key = env["MARGIN_KEY"] else { throw XCTSkip("MARGIN_KEY not set") }
    let base = env["MARGIN_URL"].flatMap(URL.init(string:)) ?? anthropicURL
    let pages = (1...12).map { "Page \($0). The household maximises sum of beta^t u(c_t). " + String(repeating: "Filler text about the model. ", count: 80) }
    let paper = Paper(title: "Test", pages: pages)
    var q = Question(page: 0, rect: MarkRect(x: 0, y: 0, w: 1, h: 0.2), text: "beta^t u(c_t)",
                     turns: [Turn(id: "u1", role: "user", content: "What is beta?")])
    let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC")!
    var first = ""
    for try await s in ask(body: messagesBody(paper: paper, question: q, png: png, askedTurn: "u1"), key: key, base: base) { first += s }
    XCTAssertFalse(first.isEmpty)
    q.turns += [Turn(id: "a1", role: "assistant", content: first, parent: "u1"),
                Turn(id: "u2", role: "user", content: "And rho?", parent: "a1")]
    var req = URLRequest(url: base.appendingPathComponent("v1/messages"))
    req.httpMethod = "POST"; req.httpBody = messagesBody(paper: paper, question: q, png: png, askedTurn: "u2")
    for (k, v) in ["content-type": "application/json", "x-api-key": key, "anthropic-version": "2026-10-21",
                   "anthropic-beta": "server-side-fallback-2026-07-01"] { req.setValue(v, forHTTPHeaderField: k) }
    let (bytes, _) = try await URLSession.shared.bytes(for: req)
    var cacheRead = 0, second = ""
    for try await line in bytes.lines {
      if case .text(let s)? = parse(line: line) { second += s }
      if line.contains("\"message_start\""), let r = line.range(of: #""cache_read_input_tokens":(\d+)"#, options: .regularExpression) {
        cacheRead = Int(line[r].split(separator: ":").last!) ?? 0
      }
    }
    XCTAssertFalse(second.isEmpty)
    XCTAssertGreaterThan(cacheRead, 0)
  }
}

final class Stub: URLProtocol {
  nonisolated(unsafe) static var status = 200
  nonisolated(unsafe) static var body = ""
  nonisolated(unsafe) static var last: URLRequest?
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    Stub.last = request
    let r = HTTPURLResponse(url: request.url!, statusCode: Stub.status, httpVersion: nil, headerFields: nil)!
    client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(Stub.body.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}
