import AVFAudio
import Speech
import UIKit

/// Hears the microphone and gives words, on the device: nothing of the sound leaves it. Used by dictation and by the call.
@MainActor final class Ear {
  /// The phrase so far; `done` once it is final and the next phrase begins: about 2 seconds into a pause, or at the stop. A
  /// phrase may begin with the full stop of the one before it (". The next one"): it joins that one without a space.
  var heard: ((_ words: String, _ done: Bool) -> Void)?
  /// It stopped by itself (a phone call, the microphone gone), with a sentence for the reader.
  var ended: ((String) -> Void)?

  /// Off on a system without Apple's transcriber, and in an app that does not say what it wants the microphone for: iOS
  /// ends such an app when it asks.
  static let works: Bool = {
    guard #available(iOS 26, *) else { return false }
    return Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil
  }()
  static let languages = ["en-US": "English", "he-IL": "Hebrew"]
  /// What is spoken, chosen on the microphone button and kept: one choice for dictation and the call.
  static var language: String {
    get { UserDefaults.standard.string(forKey: "earLanguage").flatMap { languages[$0] == nil ? nil : $0 } ?? "en-US" }
    set { UserDefaults.standard.set(newValue, forKey: "earLanguage") }
  }

  private var engine: AVAudioEngine?
  private var watching: [any NSObjectProtocol] = []
  private var finish: (() async -> Void)?   // hears the rest of what was said, then lets go of the transcriber
  private var turn = 0                      // a stop during a start wins

  /// Throws with a sentence for the reader when the microphone is refused or the language can't be had. `echo`: cancel what
  /// the app itself says (the call). The first time a language is used the system fetches its model, which can take a while.
  func start(language: String, echo: Bool) async throws {
    await stop()
    turn += 1
    let mine = turn
    #if DEBUG
    if let i = CommandLine.arguments.firstIndex(of: "-ear"), i + 1 < CommandLine.arguments.count {
      return pretend(CommandLine.arguments[i + 1].components(separatedBy: "|"))
    }
    #endif
    guard #available(iOS 26, *) else { throw EarError("Dictation needs iPadOS 26 or macOS 26.") }
    #if DEBUG
    let file = CommandLine.arguments.firstIndex(of: "-earFile").map { URL(fileURLWithPath: CommandLine.arguments[$0 + 1]) }
    #else
    let file: URL? = nil
    #endif
    if file == nil {
      guard await AVAudioApplication.requestRecordPermission() else {
        let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "This app"
        throw EarError("\(app) may not use the microphone. Allow it in Settings > Privacy & Security > Microphone.")
      }
    }
    let feed = try await transcribe(Self.languages[language] ?? language, Locale(identifier: language))
    guard mine == turn else { return await quit() }   // stopped meanwhile
    do {
      if let file { try play(file, into: feed) } else { try listen(echo: echo, into: feed) }
    } catch {
      await quit()
      throw EarError("The microphone could not be started: \(error.localizedDescription)")
    }
  }

  /// Returns once the last words have been given.
  func stop() async {
    turn += 1
    await quit()
  }

  private func quit() async {
    watching.forEach(NotificationCenter.default.removeObserver)
    watching = []
    if let engine {
      engine.inputNode.removeTap(onBus: 0)
      engine.stop()
      self.engine = nil
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    let f = finish
    finish = nil
    await f?()
  }

  // MARK: the transcriber

  /// Where sound goes in; the words come out through `heard`.
  @available(iOS 26, *)
  private struct Feed: Sendable {
    let input: AsyncStream<AnalyzerInput>.Continuation
    let format: AVAudioFormat

    /// Turns each buffer into the transcriber's format. Called on the audio thread, one buffer after another.
    func taking(_ from: AVAudioFormat) throws -> @Sendable (AVAudioPCMBuffer) -> Void {
      guard let converter = AVAudioConverter(from: from, to: format) else { throw EarError("its sound has an unknown format.") }
      if from.channelCount > format.channelCount { converter.channelMap = [0] }   // echo cancelling gives several channels, the first is the voice
      let ratio = format.sampleRate / from.sampleRate
      return { [input, format] buffer in
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64) else { return }
        nonisolated(unsafe) var next: AVAudioPCMBuffer? = buffer
        converter.convert(to: out, error: nil) { _, status in
          status.pointee = next == nil ? .noDataNow : .haveData
          defer { next = nil }
          return next
        }
        if out.frameLength > 0 { input.yield(AnalyzerInput(buffer: out)) }
      }
    }
  }

  @available(iOS 26, *)
  private func transcribe(_ name: String, _ wanted: Locale) async throws -> Feed {
    guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: wanted) else {
      throw EarError("This device cannot transcribe \(name).")
    }
    // Without `frequentFinalization` nothing is final before the stop. Ending phrases by hand at a pause (`finalize`) lost words.
    let transcriber = DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [.punctuation],
                                           reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [])
    do {
      try await AssetInventory.assetInstallationRequest(supporting: [transcriber])?.downloadAndInstall()
    } catch {
      throw EarError("The system could not get its model for \(name). Connect to the internet and try again.")
    }
    guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
      throw EarError("The system's model for \(name) is not ready yet. Try again in a minute.")
    }
    let (sound, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
    let analyzer = SpeechAnalyzer(modules: [transcriber])
    let words = Task { [weak self] in
      do {
        for try await r in transcriber.results {
          let words = String(r.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
          if words.contains(where: { $0.isLetter || $0.isNumber }) { self?.heard?(words, r.isFinal) }   // a full stop also comes alone
        }
      } catch is CancellationError {
      } catch { self?.ended?("The transcription stopped: \(error.localizedDescription)") }
    }
    try await analyzer.start(inputSequence: sound)
    finish = {
      input.finish()
      do { try await analyzer.finalizeAndFinishThroughEndOfInput() } catch { await analyzer.cancelAndFinishNow() }
      await words.value
    }
    return Feed(input: input, format: format)
  }

  // MARK: the microphone

  @available(iOS 26, *)
  private func listen(echo: Bool, into feed: Feed) throws {
    let session = AVAudioSession.sharedInstance()
    if echo {
      try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
    } else {
      try session.setCategory(.record)
    }
    try session.setActive(true)
    let engine = AVAudioEngine()
    self.engine = engine
    if echo {
      try engine.inputNode.setVoiceProcessingEnabled(true)
      // Claude's voice does not come out of this engine, so it would be turned down as another app's music is
      engine.inputNode.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
    }
    func run() throws {
      let format = engine.inputNode.outputFormat(forBus: 0)
      guard format.sampleRate > 0, format.channelCount > 0 else { throw EarError("no microphone was found.") }
      let take = try feed.taking(format)
      engine.inputNode.removeTap(onBus: 0)
      // `@Sendable`: called on the audio thread. In Swift 6 a block tied to the main actor would end the app there.
      engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { @Sendable buffer, _ in take(buffer) }
      engine.prepare()
      try engine.start()
    }
    // headphones put in or taken out: the engine stops, and goes on with the new microphone
    watching.append(NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, self.engine === engine, !engine.isRunning else { return }
        do { try run() } catch { self.fail("The microphone went away.") }
      }
    })
    watching.append(NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
      guard n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
      MainActor.assumeIsolated { self?.fail("Another app took the microphone.") }
    })
    try run()   // after them, or a change during the start would be missed
  }

  private func fail(_ why: String) {
    Task { await stop(); ended?(why) }
  }

  // MARK: without a microphone

  /// A sound file in the microphone's place, at the pace it was spoken (`-earFile`, for checks from the command line).
  @available(iOS 26, *)
  private func play(_ url: URL, into feed: Feed) throws {
    #if DEBUG
    let file = try AVAudioFile(forReading: url)
    let take = try feed.taking(file.processingFormat)
    let mine = turn
    Task {
      while turn == mine, let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096),
            (try? file.read(into: b)) != nil, b.frameLength > 0 {
        take(b)
        try? await Task.sleep(for: .seconds(Double(b.frameLength) / file.processingFormat.sampleRate))
      }
    }
    #endif
  }

  #if DEBUG
  /// Debug `-ear "first phrase|second phrase"`: these are heard, word by word (UI tests: the simulator has no transcriber).
  private func pretend(_ phrases: [String]) {
    let mine = turn
    var open = ""
    Task {
      for p in phrases {
        let words = p.split(separator: " ")
        for n in words.indices {
          try? await Task.sleep(for: .milliseconds(100))
          guard mine == turn else { return }
          open = words[...n].joined(separator: " ")
          heard?(open, false)
        }
        try? await Task.sleep(for: .milliseconds(100))
        guard mine == turn else { return }
        open = ""
        heard?(p, true)
      }
    }
    finish = { [weak self] in if !open.isEmpty { self?.heard?(open, true) } }
  }
  #endif
}

/// What went wrong, as a sentence for the reader.
struct EarError: LocalizedError {
  let errorDescription: String?
  init(_ s: String) { errorDescription = s }
}
