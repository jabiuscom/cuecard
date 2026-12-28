import AVFoundation
import CueCore
import NaturalLanguage
import Speech

/// 마이크로 들은 말을 글로 바꿔 AppState 에 넘긴다. 글로 바꾸는 일은 모두 이 맥 안에서 하고(macOS 의 SpeechAnalyzer),
/// 소리도 글도 저장하거나 내보내지 않는다. 처음 쓰는 언어면 인식 파일만 애플에서 한 번 받는다.
/// 마이크를 혼자 차지하지 않으므로 OBS 와 함께 쓸 수 있다.
@MainActor final class VoiceListener {
    enum Event {
        case downloading
        /// 듣기 시작했다. 마이크 이름.
        case ready(String)
        /// 더 고쳐지지 않는 글. 앞의 것 뒤에 이어진다.
        case settled(String)
        /// 아직 고쳐질 수 있는, 그 뒤의 글.
        case draft(String)
        /// 목소리가 멈춘 지 몇 초. 말하는 중이면 0.
        case quiet(Double)
        /// 듣기가 끊겼다(쓰던 마이크가 바뀌거나 빠졌다).
        case interrupted
        case failed(String)
    }

    private let onEvent: (Event) -> Void
    private var work: Task<Void, Never>?
    private var engine: AVAudioEngine?
    private var observer: NSObjectProtocol?
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var stopped = false

    init(onEvent: @escaping (Event) -> Void) { self.onEvent = onEvent }

    func start(script: Script) {
        work = Task { [weak self] in
            do { try await self?.run(script) } catch {
                DebugLog.write("voice error \(error)")
                self?.send(.failed((error as? Problem)?.text ?? tr("음성 인식을 시작하지 못했습니다: %1", error.localizedDescription)))
            }
        }
    }

    func stop() {
        stopped = true
        work?.cancel(); work = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        input?.finish(); input = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
    }

    private struct Problem: Error { let text: String }

    private func send(_ event: Event) { if !stopped { onEvent(event) } }

    private func run(_ script: Script) async throws {
        // 시험용: CUECARD_VOICE_FILE=<소리 파일> 이면 마이크 대신 그 파일을 제 속도로 들려준다.
        let file = ProcessInfo.processInfo.environment["CUECARD_VOICE_FILE"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        if file == nil {
            guard AVCaptureDevice.default(for: .audio) != nil else { throw Problem(text: tr("마이크가 없습니다.")) }
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                throw Problem(text: tr("마이크를 쓸 수 없습니다. 시스템 설정 > 개인정보 보호 및 보안 > 마이크에서 큐카드를 켜 주세요."))
            }
        }
        guard SpeechTranscriber.isAvailable, let locale = await Self.locale(for: script) else {
            throw Problem(text: tr("이 대본의 언어로는 음성 넘김을 쓸 수 없습니다."))
        }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            send(.downloading)
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw Problem(text: tr("이 대본의 언어로는 음성 넘김을 쓸 수 없습니다."))
        }
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyzer.prepareToAnalyze(in: format)
        guard !stopped else { return }
        self.input = input
        self.analyzer = analyzer
        try await analyzer.start(inputSequence: stream)
        guard !stopped else { return }
        DebugLog.write("voice locale=\(locale.identifier) file=\(file != nil) t=\(String(format: "%.2f", Date().timeIntervalSince1970))")

        let onQuiet: @Sendable (Double) -> Void = { [weak self] seconds in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.send(.quiet(seconds)) } }
        }
        if let file {
            try VoicePipe.play(file, to: format, input: input, onQuiet: onQuiet)
            send(.ready(file.lastPathComponent))
        } else {
            let engine = AVAudioEngine()
            let natural = engine.inputNode.outputFormat(forBus: 0)
            guard natural.sampleRate > 0, natural.channelCount > 0, let pipe = VoicePipe(from: natural, to: format, input: input, onQuiet: onQuiet) else {
                throw Problem(text: tr("마이크가 없습니다."))
            }
            pipe.tap(engine.inputNode, format: natural)
            engine.prepare()
            try engine.start()
            self.engine = engine
            observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                // 켜자마자 한 번 오기도 한다. 듣기가 실제로 멈췄을 때만 다시 시작한다.
                MainActor.assumeIsolated { if self?.engine?.isRunning == false { self?.send(.interrupted) } }
            }
            send(.ready(AVCaptureDevice.default(for: .audio)?.localizedName ?? ""))
        }
        for try await result in transcriber.results {
            guard !stopped else { return }
            let text = String(result.text.characters)
            send(result.isFinal ? .settled(text) : .draft(text))
        }
        if !Task.isCancelled { send(.interrupted) }              // 끝날 까닭이 없는데 끝났다. 켜진 척하고 있지 않게 알린다
    }

    /// 대본이 어느 말로 쓰였는지 보고, 그 말을 알아듣는 인식기를 고른다.
    private static func locale(for script: Script) async -> Locale? {
        let text = script.cues.map(\.spokenText).joined(separator: "\n")
        let scalars = text.unicodeScalars
        let hangul = scalars.filter { (0xAC00...0xD7A3).contains($0.value) }.count
        let kana = scalars.filter { (0x3041...0x30FF).contains($0.value) }.count
        let letters = max(scalars.filter(\.properties.isAlphabetic).count, 1)
        let code: String
        // 한국어·일본어 대본에는 영어 낱말이 많이 섞인다. 글자만으로 뚜렷하므로 추측에 맡기지 않는다.
        if hangul * 5 >= letters { code = "ko" } else if kana * 10 >= letters { code = "ja" } else {
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            guard let language = recognizer.dominantLanguage else { return nil }
            code = language.rawValue
        }
        // 같은 말이라도 사용자가 고른 지역(en-GB 등)이 있으면 그쪽을 쓴다.
        let short = String(code.prefix { $0 != "-" })
        let preferred = Locale.preferredLanguages.first { $0.hasPrefix(short + "-") || $0 == short }
        return await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: preferred ?? code))
    }
}

/// 소리 줄(오디오 스레드)에서 하는 일: 형식을 바꿔 인식기에 넣고, 목소리가 멈춘 시간을 잰다. 한 번에 한 줄에서만 부른다.
private final class VoicePipe: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let format: AVAudioFormat
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let onQuiet: @Sendable (Double) -> Void
    private var gate = VoiceGate()

    init?(from natural: AVAudioFormat, to format: AVAudioFormat, input: AsyncStream<AnalyzerInput>.Continuation, onQuiet: @escaping @Sendable (Double) -> Void) {
        guard let converter = AVAudioConverter(from: natural, to: format) else { return nil }
        self.converter = converter; self.format = format; self.input = input; self.onQuiet = onQuiet
    }

    func tap(_ node: AVAudioInputNode, format natural: AVAudioFormat) {
        node.installTap(onBus: 0, bufferSize: AVAudioFrameCount(natural.sampleRate / 10), format: natural) { buffer, _ in self.feed(buffer) }
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0 else { return }
        let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
        let room = AVAudioFrameCount(seconds * format.sampleRate) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return }
        var used = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if used { status.pointee = .noDataNow; return nil }
            used = true
            status.pointee = .haveData
            return buffer
        }
        if error == nil, out.frameLength > 0 { input.yield(AnalyzerInput(buffer: out)) }
        onQuiet(gate.add(level: Self.level(buffer), seconds: seconds))
    }

    /// 소리 크기(dB). 마이크가 여러 줄이면 가장 큰 줄.
    private static func level(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let channels = buffer.floatChannelData else { return -80 }
        let count = Int(buffer.frameLength), step = buffer.stride
        var loudest = 0.0
        for c in 0..<Int(buffer.format.channelCount) {
            // 줄이 섞여 있는 형식(interleaved)이면 첫 포인터에서 c 만큼 밀려 있다.
            let p = buffer.format.isInterleaved ? channels[0] + c : channels[c]
            var sum = 0.0
            for i in 0..<count { let v = Double(p[i * step]); sum += v * v }
            loudest = max(loudest, sum / Double(count))
        }
        return 10 * log10(max(loudest, 1e-8))
    }

    /// 시험용: 파일을 0.1초씩 제 속도로 들려주고, 끝나면 조용한 소리를 이어서 넣는다.
    static func play(_ url: URL, to format: AVAudioFormat, input: AsyncStream<AnalyzerInput>.Continuation, onQuiet: @escaping @Sendable (Double) -> Void) throws {
        let file = try AVAudioFile(forReading: url)
        let natural = file.processingFormat
        guard let pipe = VoicePipe(from: natural, to: format, input: input, onQuiet: onQuiet) else { return }
        let frames = AVAudioFrameCount(natural.sampleRate / 10)
        let start = Date()
        var n = 0.0
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "voice-file"))
        timer.schedule(deadline: .now(), repeating: 0.1)
        input.onTermination = { _ in timer.cancel() }
        timer.setEventHandler {
            guard Date().timeIntervalSince(start) >= n / 10, let buffer = AVAudioPCMBuffer(pcmFormat: natural, frameCapacity: frames) else { return }
            n += 1
            if file.framePosition < file.length { try? file.read(into: buffer, frameCount: frames) } else {
                buffer.frameLength = frames          // 새로 만든 버퍼는 0으로 차 있다
            }
            pipe.feed(buffer)
        }
        timer.resume()
    }
}
