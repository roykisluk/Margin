import AVFAudio
import MarginCore

/// Says sentences one after another: English in the relay's natural voice (`POST /v1/speech`) where it has one, the rest in the
/// system's. One for the app: it outlives a call, whose last sentence it says.
@MainActor final class Voice: NSObject, AVSpeechSynthesizerDelegate {
  static let shared = Voice()
  /// The sentence it begins; nil: all is said.
  var saying: ((String?) -> Void)?
  private var queue: [(text: String, sound: Task<Data?, Never>)] = []
  private var worker: Task<Void, Never>?
  private var natural = Task<Bool, Never> { false }   // the relay has a voice
  private var player: AVAudioPlayer?
  private let system = AVSpeechSynthesizer()
  private var over = true   // the system's voice has said its sentence

  override init() {
    super.init()
    system.delegate = self
  }

  var busy: Bool { !queue.isEmpty }

  /// Asks the relay for its voice as a call begins: the first word takes it a few seconds, while its model loads.
  func wake() {
    natural = Task { await !Self.fetch("Ready.", patience: 20).none }
    #if DEBUG
    Self.said = []
    #endif
  }

  func say(_ s: String) {
    let natural = natural, before = queue.last?.sound
    // Fetched while the sentence before is being said, so there is no gap; but one at a time, as the relay makes them: asked for
    // together, the later ones ran out of time waiting for their turn. A long sentence takes it longer (about 50 characters a second).
    queue.append((s, Task {
      _ = await before?.value
      guard !isRightToLeft(s), await natural.value, !Task.isCancelled else { return nil }
      return await Self.fetch(s, patience: 8 + Double(s.count) / 25).sound
    }))
    guard worker == nil else { return }
    worker = Task {
      while !Task.isCancelled, let next = queue.first {
        let sound = await next.sound.value
        if Task.isCancelled { return }
        saying?(next.text)
        await speak(next.text, sound)
        if Task.isCancelled { return }
        queue.removeFirst()
      }
      worker = nil
      saying?(nil)
    }
  }

  func stop() {
    worker?.cancel()
    worker = nil
    queue.forEach { $0.sound.cancel() }
    queue = []
    player?.stop()
    system.stopSpeaking(at: .immediate)
  }

  #if DEBUG
  static var said: [String] = []   // for the UI tests: whose voice said each sentence
  #endif

  private func speak(_ text: String, _ sound: Data?) async {
    #if DEBUG
    Self.said.append(sound == nil ? "system" : "relay")
    #endif
    if let sound, let p = try? AVAudioPlayer(data: sound) {
      if Self.mute { p.volume = 0 }
      player = p
      p.play()
      while p.isPlaying, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(30)) }
    } else {
      over = false
      system.speak(Self.utterance(text))
      while !over, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(30)) }
    }
  }

  private static var mute: Bool {   // no voice out of the UI tests
    #if DEBUG
    CommandLine.arguments.contains("-ear")
    #else
    false
    #endif
  }

  private static func utterance(_ s: String) -> AVSpeechUtterance {
    let u = AVSpeechUtterance(string: s), language = isRightToLeft(s) ? "he-IL" : "en-US"
    // a better voice than the system's own choice only if one was downloaded; the plain ones have the joke voices among them
    u.voice = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == language && $0.quality != .default }.max { $0.quality.rawValue < $1.quality.rawValue }
      ?? AVSpeechSynthesisVoice(language: language)
    if mute { u.volume = 0 }
    return u
  }

  /// The sentence as a WAV file; nil when the relay has no voice (`none`) or is too slow: then the system's voice says it.
  private static func fetch(_ text: String, patience: TimeInterval) async -> (sound: Data?, none: Bool) {
    guard let relay = ReaderController.relay else { return (nil, true) }
    var r = URLRequest(url: relay.appendingPathComponent("v1/speech"), timeoutInterval: patience)
    r.httpMethod = "POST"
    r.setValue("application/json", forHTTPHeaderField: "content-type")
    r.httpBody = try? JSONEncoder().encode(["text": text])
    guard let (data, answer) = try? await ReaderController.session.data(for: r), let status = (answer as? HTTPURLResponse)?.statusCode else { return (nil, false) }
    return (status == 200 ? data : nil, status == 404)
  }

  // Apple does not say on which thread these come.
  nonisolated func speechSynthesizer(_ v: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { DispatchQueue.main.async { self.over = true } }
  nonisolated func speechSynthesizer(_ v: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {}   // `stop` has cancelled the worker
}
