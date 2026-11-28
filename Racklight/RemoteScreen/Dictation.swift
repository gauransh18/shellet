import AVFoundation
import Observation
import Speech
import UIKit

/// Speech to text for typing on the Mac. Listens through the microphone, shows what
/// it heard as it goes, and leaves the text for the person to check (or fix with the
/// keyboard) before Racklight types it. Nothing is typed while listening: partial
/// results keep changing, and typed keys can't be taken back.
///
/// Uses on-device recognition when the language supports it, so speech stays on the
/// phone.
@MainActor @Observable
final class Dictation {
    enum Phase: Equatable {
        case idle
        case starting
        case listening
        /// Paused or finished; the text stays until it's sent or cleared.
        case stopped
        case unavailable(String)
    }

    private(set) var phase: Phase = .idle
    /// Everything heard so far, editable.
    var text = ""
    /// 0…1 microphone level, for the meter.
    private(set) var level: Float = 0

    var isListening: Bool { phase == .listening || phase == .starting }

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    /// Text from before this run (an earlier run, or what was typed in): the new
    /// run's words go after it.
    private var before = ""
    /// The recognizer's transcript for the current stretch of speech.
    private var segment = ""
    /// Bumped per run, so a late result from a cancelled run is ignored.
    private var run = 0

    // MARK: Listening

    func start() async {
        guard !isListening else { return }
        phase = .starting
        let thisRun = run + 1
        run = thisRun

        #if DEBUG
        if UserDefaults.standard.bool(forKey: "rlMockDictation") {
            text = Self.join(text, "Can you send me the deck before Thursday's meeting? Thanks")
            phase = .listening
            level = 0.4
            return
        }
        #endif

        guard await Self.speechAllowed() else {
            return fail("Speech recognition is off for Racklight. Turn it on in Settings › Privacy & Security › Speech Recognition.", run: thisRun)
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            return fail("Racklight can't use the microphone. Turn it on in Settings › Privacy & Security › Microphone.", run: thisRun)
        }
        // Cancelled while the permission prompts were up.
        guard run == thisRun, phase == .starting else { return }
        guard let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(), recognizer.isAvailable else {
            return fail("Speech recognition isn't available right now. Check your connection, or try again in a moment.", run: thisRun)
        }

        do {
            try begin(with: recognizer, run: thisRun)
            phase = .listening
            Haptics.open()
        } catch {
            teardown()
            fail("The microphone didn't start. Try again.", run: thisRun)
        }
    }

    /// Stops listening and keeps the text.
    func stop() {
        guard isListening else { return }
        // Ending the audio lets the recognizer finish the last words; its final
        // result still lands in `text`.
        request?.endAudio()
        teardown()
        phase = .stopped
    }

    /// Stops and throws the text away.
    func clear() {
        run += 1
        task?.cancel()
        teardown()
        text = ""
        before = ""
        segment = ""
        phase = .idle
    }

    private func fail(_ message: String, run thisRun: Int) {
        guard run == thisRun else { return }
        phase = .unavailable(message)
    }

    private func begin(with recognizer: SFSpeechRecognizer, run thisRun: Int) throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .measurement, options: .duckOthers)
        try audio.setActive(true, options: .notifyOthersOnDeactivation)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw DictationError.noMicrophone }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format,
                         block: Self.tap(feeding: request) { [weak self] level in
                             Task { @MainActor in self?.level = level }
                         })
        engine.prepare()
        try engine.start()

        before = text.trimmingCharacters(in: .whitespacesAndNewlines)
        segment = ""
        self.request = request
        task = recognizer.recognitionTask(with: request, resultHandler: Self.results { [weak self] heard, finished in
            Task { @MainActor in self?.heard(heard, finished: finished, run: thisRun) }
        })
    }

    private func heard(_ heard: String?, finished: Bool, run thisRun: Int) {
        guard run == thisRun else { return }
        if let heard, !heard.isEmpty {
            // After a pause the recognizer can start its transcript over, dropping
            // what it said before; keep those words and add the new ones after them.
            if Self.startedOver(from: segment, to: heard) {
                before = Self.join(before, segment)
            }
            segment = heard
            text = Self.join(before, heard)
        }
        if finished {
            // The recognizer ended the run (a long pause, its time limit, an error).
            teardown()
            if phase == .listening || phase == .starting { phase = .stopped }
        }
    }

    private func teardown() {
        level = 0
        // Never started (or already torn down): leave the audio session alone.
        guard request != nil || engine.isRunning else { return }
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request = nil
        task = nil
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Off the main actor

    /// The microphone tap: runs on the audio thread, so it's built outside the main
    /// actor and only hands the level back.
    private nonisolated static func tap(feeding request: SFSpeechAudioBufferRecognitionRequest,
                                        level: @escaping @Sendable (Float) -> Void) -> AVAudioNodeTapBlock {
        { buffer, _ in
            request.append(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            let count = Int(buffer.frameLength)
            var sum: Float = 0
            for i in 0..<count { sum += samples[i] * samples[i] }
            let rms = (sum / Float(count)).squareRoot()
            // Roughly -50 dB (silence) to -10 dB (speaking up) mapped to 0…1.
            let db = 20 * log10(max(rms, 0.000_01))
            level(min(max((db + 50) / 40, 0), 1))
        }
    }

    private nonisolated static func results(_ deliver: @escaping @Sendable (String?, Bool) -> Void)
        -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            deliver(result?.bestTranscription.formattedString, (result?.isFinal ?? false) || error != nil)
        }
    }

    private nonisolated static func speechAllowed() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .denied, .restricted: return false
        case .notDetermined:
            return await withCheckedContinuation { done in
                SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
            }
        @unknown default: return false
        }
    }

    // MARK: Text

    /// A new transcript that is shorter and begins with a different word isn't a
    /// revision of the old one (those keep the start and grow): it's a fresh start.
    static func startedOver(from old: String, to new: String) -> Bool {
        guard old.count >= 6, new.count < old.count else { return false }
        func firstWord(_ s: String) -> String {
            s.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).first.map { $0.lowercased() } ?? ""
        }
        return firstWord(old) != firstWord(new)
    }

    private static func join(_ first: String, _ second: String) -> String {
        first.isEmpty ? second : first + " " + second
    }

    /// The text as keys the Mac's VNC server can type: RoyalVNCKit sends each
    /// character's code point as its keysym, which only matches for Latin-1, so
    /// typographic punctuation becomes its plain form.
    static func typeable(_ text: String) -> String {
        var out = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let swaps: [(String, String)] = [
            ("\u{2018}", "'"), ("\u{2019}", "'"), ("\u{201C}", "\""), ("\u{201D}", "\""),
            ("\u{2013}", "-"), ("\u{2014}", "-"), ("\u{2026}", "..."), ("\u{00A0}", " "),
        ]
        for (from, to) in swaps { out = out.replacingOccurrences(of: from, with: to) }
        return out
    }

    private enum DictationError: Error { case noMicrophone }
}
