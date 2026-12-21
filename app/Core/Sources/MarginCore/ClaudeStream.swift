import Foundation

public enum StreamEvent: Equatable { case text(String), finished(String), failed(String) }   // finished: the stop reason

/// One line of the event stream; nil for what we don't use.
public func parse(line: String) -> StreamEvent? {
  guard line.hasPrefix("data:"),
        let obj = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any] else { return nil }
  switch obj["type"] as? String {
  case "content_block_delta":
    let d = obj["delta"] as? [String: Any]
    return d?["type"] as? String == "text_delta" ? (d?["text"] as? String).map(StreamEvent.text) : nil
  case "message_delta":
    return ((obj["delta"] as? [String: Any])?["stop_reason"] as? String).map(StreamEvent.finished)
  case "error":
    return .failed(((obj["error"] as? [String: Any])?["message"] as? String) ?? "error")
  default: return nil
  }
}

public enum AskError: Error, Equatable { case badKey, noCredit, busy, offline, refused, other(String) }

public let cutShortNote = "\n\n*(The answer was cut short.)*"

public let anthropicURL = URL(string: "https://api.anthropic.com")!

/// Pieces of the answer's text as they come, from `base` (the API, or a relay that speaks it). Throws AskError; a
/// stream that ends before the answer is finished throws too, so the caller keeps the partial text as incomplete.
/// `repository`: one of the relay's `repositories`, which Claude may then read.
public func ask(body: Data, key: String, base: URL = anthropicURL, repository: String? = nil, session: URLSession = .shared) -> AsyncThrowingStream<String, Error> {
  AsyncThrowingStream { cont in
    let task = Task {
      var req = URLRequest(url: base.appendingPathComponent("v1/messages"))
      req.httpMethod = "POST"
      req.httpBody = body
      req.setValue("application/json", forHTTPHeaderField: "content-type")
      req.setValue(key, forHTTPHeaderField: "x-api-key")
      req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
      req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
      if let repository { req.setValue(repository, forHTTPHeaderField: "X-Relay-Repository") }
      do {
        let (bytes, resp) = try await session.bytes(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 {
          var msg = ""
          for try await l in bytes.lines { msg += l }
          throw httpError(status, msg)
        }
        var done = false
        for try await line in bytes.lines {
          switch parse(line: line) {
          case .text(let s)?: cont.yield(s)
          case .finished(let why)?:
            if why == "refusal" { throw AskError.refused }
            if why == "max_tokens" { cont.yield(cutShortNote) }
            done = true
          case .failed(let m)?:
            throw m.lowercased().contains("overloaded") ? AskError.busy : AskError.other(m)
          case nil: break
          }
        }
        if !done { throw AskError.other("The answer stopped before the end.") }
        cont.finish()
      } catch let e as URLError where [.notConnectedToInternet, .networkConnectionLost, .timedOut,
                                       .cannotFindHost, .cannotConnectToHost, .dataNotAllowed].contains(e.code) {
        cont.finish(throwing: AskError.offline)
      } catch {
        cont.finish(throwing: error)
      }
    }
    cont.onTermination = { _ in task.cancel() }
  }
}

/// The repositories the relay lets Claude read, by name.
public func repositories(base: URL, session: URLSession = .shared) async throws -> [String] {
  struct Reply: Decodable { let repositories: [String] }
  let (data, _) = try await session.data(for: URLRequest(url: base.appendingPathComponent("v1/repositories"), timeoutInterval: 10))
  return try JSONDecoder().decode(Reply.self, from: data).repositories
}

func httpError(_ status: Int, _ body: String) -> AskError {
  switch status {
  case 401: return .badKey
  case 402: return .noCredit
  case 429, 500, 504, 529: return .busy
  default:
    let m = ((try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any])
      .flatMap { ($0["error"] as? [String: Any])?["message"] as? String }
    if status == 400, m?.contains("credit balance") == true { return .noCredit }
    return .other(m ?? "HTTP \(status)")
  }
}
