import Foundation

public let claudeModel = "claude-opus-5-6"

/// How every answer is written: maths and signs before prose, and drawings that the panel shows (`draw` in panel.js).
/// They began as the rules of buildFirstTurn in reader.js.
let rules = """
You are helping a reader understand a draft research paper in economics. The reader printed it, marked unclear spots with a pen, and is now asking about one marked spot.

How to answer:
- Answer the question directly first, in one line. Then explain.
- PREFER CONCISE MATH TO PROSE. Where an equation, an inequality or a chain of implications says it, write that and leave out the sentence. Give each step its own line.
- Use signs in place of words, also between words: = for "is", ⇒ for "so", ↑ and ↓ for "rises" and "falls", ≈, ∵. Fragments are fine.
- Say what each new symbol stands for once, in a few words beside the equation. No sentence that only repeats an equation in words.
- Use simple words. The reader is an economics PhD student, so do not over-explain basic economics.
- Write math in LaTeX: $...$ inline, $$...$$ on its own line. Do not use code blocks for math.
- Use the paper's own notation. Say where a symbol or assumption is defined (section or equation number) when you can.
- If the passage seems wrong or unclear in the draft itself (a typo, a sign error, a missing assumption, a step that does not follow), say so plainly and say why.
- BE CONCISE unless the reader asks for more: about 60 words at most, and up to three short equations. Give only the key point. No headings, and no long derivations unless the question asks for one.
- You can draw. A code block marked mermaid is shown as a diagram (steps, timing, who does what); one marked vega-lite, holding one complete Vega-Lite 6 specification in JSON, is shown as a plot. Draw when the reader asks for it, or when a picture says it better than the words it replaces, one at most. A plot carries its own numbers: data.values, or for a curve data.sequence with a calculate transform; never a url. Name the axes, and say in the text which parameter values you chose. Plain words in labels, no LaTeX. Set no colours, fonts, width or background unless they mean something.
- No preamble, no restating the question.
"""

/// What an empty question asks, as in reader.js (DEFAULT_Q).
public let defaultQuestion = "Explain this in plain words"

/// tree.js's withQuote.
func withQuote(_ question: String, _ quote: String?) -> String {
  guard let quote, !quote.isEmpty else { return question }
  return "About this passage of your answer: \"" + quote.trimmingCharacters(in: .whitespacesAndNewlines) + "\"\n\n" + question
}

/// The turns from the first question down to `id`: sibling branches are never sent.
func path(_ turns: [Turn], to id: String) -> [Turn] {
  let byID = Dictionary(turns.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
  var out: [Turn] = [], seen = Set<String>(), cur = byID[id]
  while let t = cur, !seen.contains(t.id) { seen.insert(t.id); out.insert(t, at: 0); cur = t.parent.flatMap { byID[$0] } }
  return out
}

/// A turn of a call, with how to answer for the ear.
private func spoken(_ words: String, page: Int) -> String {
  """
  The attached image is page \(page) as the reader sees it now, with everything the reader has drawn or typed on it. "This" and "here" are what the pen marked last or the reader is looking at.

  You are on a voice call: your answer is read aloud. Say it in two or three short sentences of plain speech. No lists, no headings, no LaTeX and no symbols: say a formula in words. If more is worth telling, offer it, and give it when the reader asks for it in writing. Asked for a plot or a diagram, draw it after the words: it is shown on the screen and not read aloud. The words below were transcribed from speech, so a word may be misheard.

  The reader says: \(words)
  """
}

/// The JSON body for POST /v1/messages, asking the user turn `askedTurn` of `question`.
/// `call`: said in a call while this page (from 0) was shown. `png` is then that page with the marks on it, and goes with the
/// turn asked now, wherever in the conversation it is. Less effort: someone is waiting on the line.
/// Block 2 of `system` (the paper) is cached for an hour: nothing that changes between questions goes into it or before it.
public func messagesBody(paper: Paper, question: Question, png: Data, askedTurn: String, call: Int? = nil) -> Data {
  let page = question.page + 1
  let system: [[String: Any]] = [
    ["type": "text", "text": rules],
    ["type": "text", "text": "<paper title=\"\(paper.title)\">\n\(paper.text(around: call ?? question.page))\n</paper>",
     "cache_control": ["type": "ephemeral", "ttl": "1h"]],
  ]
  let image: [String: Any] = ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": png.base64EncodedString()]]
  var messages: [[String: Any]] = []
  for (i, t) in path(question.turns, to: askedTurn).enumerated() {
    let text = t.role == "user" ? withQuote(t.content, t.quote) : t.content
    if let call {
      messages.append(["role": t.role, "content": t.id != askedTurn ? (text.isEmpty ? " " : text) : [
        image, ["type": "text", "text": spoken(text, page: call + 1)],
      ] as [[String: Any]]])
    } else if i == 0 {
      let marked = question.text.isEmpty ? "(no extractable text — rely on the image)" : question.text
      let first = """
      <marked_area page="\(page)">
      \(marked)
      </marked_area>

      The attached image is the marked area, cropped from page \(page). Trust the image for equations and symbols; the extracted text above often garbles math.

      The reader's question about the marked area: \(text.isEmpty ? "(none — explain what the marked passage says and why it is there)" : text)
      """
      messages.append(["role": "user", "content": [
        image,
        ["type": "text", "text": first],
      ]])
    } else {
      messages.append(["role": t.role, "content": text.isEmpty ? " " : text])
    }
  }
  let body: [String: Any] = [
    "model": claudeModel, "max_tokens": 16000, "stream": true,
    "output_config": ["effort": call == nil ? "medium" : "low"], "fallbacks": "default",
    "system": system, "messages": messages,
  ]
  return try! JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
}
