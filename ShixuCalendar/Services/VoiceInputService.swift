import Foundation
import Speech
import AVFoundation
import Combine

@MainActor final class VoiceInputService: ObservableObject {
    @Published private(set) var transcript = ""
    @Published private(set) var isRecording = false
    @Published private(set) var errorMessage: String?
    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var tapInstalled = false
    private var timeout: Task<Void, Never>?

    func start() async {
        stop()
        transcript = ""; errorMessage = nil
        let speech = await withCheckedContinuation { continuation in SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) } }
        guard speech == .authorized else { errorMessage = "请在系统设置允许语音识别，或直接输入文字。"; return }
        let mic = await withCheckedContinuation { continuation in AVAudioSession.sharedInstance().requestRecordPermission { continuation.resume(returning: $0) } }
        guard mic else { errorMessage = "请在系统设置允许麦克风访问，或直接输入文字。"; return }
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else { errorMessage = "当前设备未提供中文离线语音识别。你可以使用键盘听写或输入文字。"; return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = true
            self.request = request
            let node = engine.inputNode
            let format = node.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw VoiceError.noInput }
            node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
            tapInstalled = true
            recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    if let result { self?.transcript = result.bestTranscription.formattedString; if result.isFinal { self?.stop() } }
                    if let error, self?.isRecording == true { self?.errorMessage = error.localizedDescription; self?.stop() }
                }
            }
            engine.prepare(); try engine.start(); isRecording = true
            timeout = Task { try? await Task.sleep(for: .seconds(55)); guard !Task.isCancelled else { return }; stop() }
        } catch { errorMessage = error.localizedDescription; stop() }
    }
    func stop() {
        timeout?.cancel(); timeout = nil
        engine.stop()
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        request?.endAudio(); recognition?.cancel(); request = nil; recognition = nil; isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    enum VoiceError: LocalizedError { case noInput; var errorDescription: String? { "当前麦克风不可用，请检查音频设备。" } }
}
