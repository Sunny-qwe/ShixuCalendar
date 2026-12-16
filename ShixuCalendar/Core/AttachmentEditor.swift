import SwiftUI
import QuickLook
import UniformTypeIdentifiers

struct AttachmentEditor: View {
    @Binding var paths: [String]
    @Binding var importedPaths: [String]
    @State private var importing = false
    @State private var preview: AttachmentPreview?
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(paths, id: \.self) { path in
                HStack(spacing: 12) {
                    Button { if let url = AttachmentStore.url(for: path) { preview = AttachmentPreview(url: url) } else { error = "附件文件已不可用，可移除后重新导入。" } } label: { Label(AttachmentStore.name(for: path), systemImage: "doc").font(.system(size: 12)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading) }
                    Button { paths.removeAll { $0 == path } } label: { Image(systemName: "minus.circle").foregroundStyle(Palette.danger) }.accessibilityLabel("移除附件")
                }.buttonStyle(.plain)
            }
            Button { importing = true } label: { Label("添加图片或文件", systemImage: "paperclip").font(.system(size: 13)) }.disabled(paths.count >= AttachmentStore.maximumCount)
            Text("最多 10 个文件，单个不超过 20 MB。点文件名预览；保存后确认附件变更。").font(.caption2).foregroundStyle(.secondary)
            if let error { ErrorBanner(message: error) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image, .pdf, .plainText, .data], allowsMultipleSelection: true) { result in
            do { let added = try AttachmentStore.importFiles(result.get(), existingCount: paths.count); paths.append(contentsOf: added); importedPaths.append(contentsOf: added); error = nil }
            catch { self.error = error.localizedDescription }
        }
        .sheet(item: $preview) { selected in AttachmentPreviewView(url: selected.url).ignoresSafeArea(edges: .bottom) }
    }
}

struct AttachmentPreview: Identifiable { let url: URL; var id: String { url.path } }
struct AttachmentPreviewView: UIViewControllerRepresentable {
    let url: URL
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }
    func makeUIViewController(context: Context) -> QLPreviewController { let controller = QLPreviewController(); controller.dataSource = context.coordinator; return controller }
    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}
    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
}
