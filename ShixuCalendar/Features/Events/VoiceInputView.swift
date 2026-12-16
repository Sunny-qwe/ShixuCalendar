import SwiftUI

struct VoiceInputView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var voice = VoiceInputService()
    @State private var text = ""
    var apply: (String) -> Void
    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Image(systemName: voice.isRecording ? "waveform" : "mic").font(.system(size: 50, weight: .light)).foregroundStyle(Palette.blue).symbolEffect(.pulse, isActive: voice.isRecording).frame(height: 80)
                Text(voice.isRecording ? "我在听，说出你的安排" : "一句话，记录一个安排").font(.system(size: 21, weight: .semibold))
                Text("例如：明天下午三点和产品经理开会，提前十五分钟提醒。").font(.system(size: 13)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                TextField("识别结果，可手动修改…", text: $text, axis: .vertical).lineLimit(3...6).padding(16).appCard(padding: 0)
                if let error = voice.errorMessage { ErrorBanner(message: error) }
                PrimaryButton(title: voice.isRecording ? "结束听写" : "开始听写") { if voice.isRecording { voice.stop() } else { Task { await voice.start() } } }
                Text("语音识别只在本设备完成。填入日程表单后，你可以检查时间、重复和提醒；点击保存才会创建。").font(.system(size: 11)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                Spacer()
            }.padding(24).pageBackground().navigationTitle("语音记录").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { voice.stop(); dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("填入表单") { voice.stop(); apply(text.trimmed); dismiss() }.disabled(text.trimmed.isEmpty) } }
        }.onChange(of: voice.transcript) { _, transcript in text = transcript }.onDisappear { voice.stop() }.onChange(of: scenePhase) { _, phase in if phase != .active { voice.stop() } }
    }
}
