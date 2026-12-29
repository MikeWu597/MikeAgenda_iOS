import SwiftUI
import PhotosUI
import AVKit
import AVFoundation
import CoreImage
import UniformTypeIdentifiers

// MARK: - 水印样式参数

struct WatermarkStyle {
    var text: String = "仅供验证使用"
    var fontSize: Double = 30
    var spacing: Double = 110
    var angle: Double = -30
    var opacity: Double = 0.4
    var color: Color = .white

    var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isValid: Bool { !trimmedText.isEmpty }
}

// MARK: - 平铺水印遮罩（预览与图片导出共用）

struct WatermarkTiledOverlay: View {
    let style: WatermarkStyle

    var body: some View {
        Canvas { ctx, size in
            let text = style.trimmedText
            guard !text.isEmpty else { return }

            // 多行水印：逐行 resolve，手动垂直堆叠并居中
            let font = Font.system(size: CGFloat(style.fontSize), weight: .medium)
            let lines = text.components(separatedBy: "\n")
            let resolvedLines = lines.map {
                ctx.resolve(Text($0).font(font).foregroundStyle(style.color.opacity(style.opacity)))
            }
            let maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            let lineSizes = resolvedLines.map { $0.measure(in: maxSize) }
            let lineHeight = lineSizes.map(\.height).max() ?? 0
            let lineSpacing = lineHeight * 0.25
            let blockW = lineSizes.map(\.width).max() ?? 0
            let blockH = lineHeight * CGFloat(resolvedLines.count)
                + lineSpacing * CGFloat(max(resolvedLines.count - 1, 0))
            let stepX = blockW + CGFloat(style.spacing)
            let stepY = blockH + CGFloat(style.spacing)
            guard stepX > 1, stepY > 1 else { return }
            let extent = hypot(size.width, size.height) + max(stepX, stepY)

            var layer = ctx
            layer.translateBy(x: size.width / 2, y: size.height / 2)
            layer.rotate(by: .degrees(style.angle))

            var y = -extent / 2
            while y <= extent / 2 {
                var x = -extent / 2
                while x <= extent / 2 {
                    for (i, line) in resolvedLines.enumerated() where !lines[i].isEmpty {
                        let offsetY = -blockH / 2 + lineHeight / 2
                            + CGFloat(i) * (lineHeight + lineSpacing)
                        layer.draw(line, at: CGPoint(x: x, y: y + offsetY), anchor: .center)
                    }
                    x += stepX
                }
                y += stepY
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 水印工具

struct WatermarkToolView: View {
    @State private var pickedItem: PhotosPickerItem?
    private enum Media {
        case photo(UIImage)
        case video(PickedVideoFile, CGFloat)
    }
    @State private var media: Media?
    @State private var generation = UUID()
    @State private var loading: Task<Void, Never>?
    @State private var exporting: Task<Void, Never>?
    @State private var previewWidth: CGFloat = 0

    @State private var style = WatermarkStyle()

    @State private var isLoadingMedia = false
    @State private var isExporting = false
    @State private var exportProgress: Double?
    @State private var exportedFile: ExportedMediaFile?
    @State private var errorMessage: String?
    @State private var saveNotice: String?

    private var hasMedia: Bool { media != nil }
    private var canExport: Bool { hasMedia && previewWidth > 0 && style.isValid && !isLoadingMedia && !isExporting }

    var body: some View {
        List {
            Section("素材") {
                PhotosPicker(selection: $pickedItem, matching: .any(of: [.images, .videos])) {
                    HStack(spacing: 12) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .foregroundStyle(.blue)
                            .frame(width: 24)
                        Text(hasMedia ? "重新选择" : "选择图片或视频")
                            .foregroundStyle(.primary)
                    }
                }

                if isLoadingMedia {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                } else if case .photo(let image) = media {
                    mediaPreview(aspect: image.size.width / max(image.size.height, 1)) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                    }
                } else if case .video(let file, let videoAspect) = media {
                    mediaPreview(aspect: videoAspect) {
                        VideoPlayer(player: AVPlayer(url: file.url))
                    }
                }
            }

            Section {
                TextField("水印内容", text: $style.text, axis: .vertical)
                    .lineLimit(1...6)
                labeledSlider("字号", value: $style.fontSize, range: 14...96) { "\(Int($0))" }
                labeledSlider("间距", value: $style.spacing, range: 24...320) { "\(Int($0))" }
                labeledSlider("倾斜", value: $style.angle, range: -75...75) { "\(Int($0))°" }
                labeledSlider("透明度", value: $style.opacity, range: 0.05...1) { "\(Int($0 * 100))%" }
                ColorPicker("颜色", selection: $style.color, supportsOpacity: false)
            } header: {
                Text("水印设置")
            } footer: {
                Text("水印会以平铺方式铺满整个画面，导出尺寸与原素材一致。")
            }

            Section {
                Button {
                    exportCurrent()
                } label: {
                    HStack(spacing: 8) {
                        Spacer()
                        if isExporting {
                            if let progress = exportProgress {
                                ProgressView(value: progress)
                                    .frame(width: 100)
                            } else {
                                ProgressView()
                            }
                            Text("正在导出…")
                        } else {
                            Label("导出", systemImage: "square.and.arrow.up")
                        }
                        Spacer()
                    }
                }
                .disabled(!canExport)
            }
        }
        .navigationTitle("水印")
        .onChange(of: pickedItem) { _, item in loadMedia(item) }
        .onDisappear {
            loading?.cancel()
            exporting?.cancel()
        }
        .sheet(item: $exportedFile) { file in
            ActivityView(items: [file.url], isVideo: file.isVideo) { success, error in
                saveNotice = success ? "已保存到相册" : (error ?? "保存到相册失败")
            }
        }
        .alert("提示", isPresented: Binding(
            get: { saveNotice != nil },
            set: { if !$0 { saveNotice = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(saveNotice ?? "")
        }
        .alert("导出失败", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: - 预览

    @ViewBuilder
    private func mediaPreview<Content: View>(aspect: CGFloat, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .overlay(WatermarkTiledOverlay(style: style))
            .aspectRatio(aspect, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: 320)
            .clipped()
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { previewWidth = geo.size.width }
                        .onChange(of: geo.size.width) { _, w in previewWidth = w }
                }
            )
    }

    private func labeledSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: @escaping (Double) -> String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value.wrappedValue))
                    .font(.callout)
                    .foregroundColor(.secondary)
            }
            Slider(value: value, in: range)
        }
    }

    // MARK: - 素材载入

    private func loadMedia(_ item: PhotosPickerItem?) {
        loading?.cancel()
        exporting?.cancel()
        let id = UUID()
        generation = id
        media = nil
        isLoadingMedia = item != nil
        isExporting = false
        exportProgress = nil
        exportedFile = nil
        errorMessage = nil
        guard let item else { return }
        loading = Task {
            defer {
                if generation == id { isLoadingMedia = false; loading = nil }
            }
            do {
                if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                    let video = try await item.loadTransferable(type: PickedVideoFile.self)
                    guard !Task.isCancelled, generation == id, pickedItem == item else { return }
                    guard let video else { errorMessage = "无法读取所选视频"; return }
                    let aspect = try await loadVideoAspect(video.url)
                    guard !Task.isCancelled, generation == id, pickedItem == item else { return }
                    media = .video(video, aspect)
                } else {
                    let data = try await item.loadTransferable(type: Data.self)
                    guard !Task.isCancelled, generation == id, pickedItem == item else { return }
                    guard let data, let image = UIImage(data: data) else { errorMessage = "无法读取所选图片"; return }
                    media = .photo(image)
                }
            } catch {
                guard !Task.isCancelled, generation == id else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    private func loadVideoAspect(_ url: URL) async throws -> CGFloat {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw WatermarkExportError.noVideoTrack }
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let s = size.applying(transform)
        guard abs(s.width) > 0, abs(s.height) > 0 else { throw WatermarkExportError.noVideoTrack }
        return abs(s.width / s.height)
    }

    // MARK: - 导出

    private func exportCurrent() {
        guard canExport, let media else { return }
        let id = generation, width = previewWidth, watermark = style
        isExporting = true
        exporting = Task {
            defer {
                if generation == id { isExporting = false; exportProgress = nil; exporting = nil }
            }
            do {
                try Task.checkCancellation()
                let url: URL
                switch media {
                case .photo(let image):
                    url = try exportImage(image, scale: image.size.width / width, style: watermark)
                case .video(let file, _):
                    url = try await exportVideo(file.url, width: width, style: watermark, id: id)
                }
                guard !Task.isCancelled, generation == id else {
                    try? FileManager.default.removeItem(at: url)
                    return
                }
                exportedFile = ExportedMediaFile(url: url)
            } catch {
                if generation == id && !Task.isCancelled { errorMessage = error.localizedDescription }
            }
        }
    }

    private func exportImage(_ image: UIImage, scale k: CGFloat, style: WatermarkStyle) throws -> URL {
        var s = style
        s.fontSize *= Double(k)
        s.spacing *= Double(k)

        let view = ZStack {
            Image(uiImage: image).resizable()
            WatermarkTiledOverlay(style: s)
        }
        .frame(width: image.size.width, height: image.size.height)

        let renderer = ImageRenderer(content: view)
        renderer.scale = image.scale
        guard let out = renderer.uiImage, let data = out.pngData() else {
            throw WatermarkExportError.renderFailed
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("watermark_\(UUID().uuidString).png")
        try data.write(to: url)
        return url
    }

    private func exportVideo(_ url: URL, width: CGFloat, style: WatermarkStyle, id: UUID) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw WatermarkExportError.noVideoTrack
        }
        let naturalSize = try await videoTrack.load(.naturalSize)
        let transform = try await videoTrack.load(.preferredTransform)
        let hasAudio = try await !asset.loadTracks(withMediaType: .audio).isEmpty
        let transformed = naturalSize.applying(transform)
        let renderSize = CGSize(width: abs(transformed.width), height: abs(transformed.height))
        guard width > 0, renderSize.width > 0, renderSize.height > 0 else { throw WatermarkExportError.renderFailed }
        try Task.checkCancellation()

        // Render the very same transparent overlay used by the preview once.
        // Filtering the original asset keeps track timing, orientation and audio.
        let content = WatermarkTiledOverlay(style: style)
            .frame(width: width, height: width * renderSize.height / renderSize.width)
        let renderer = ImageRenderer(content: content)
        renderer.scale = renderSize.width / width
        guard let mask = renderer.cgImage else { throw WatermarkExportError.renderFailed }
        let overlay = CIImage(cgImage: mask)
        let videoComposition = try await AVVideoComposition.videoComposition(
            with: asset, applyingCIFiltersWithHandler: { request in
                let frame = request.sourceImage
                let position = CGAffineTransform(translationX: frame.extent.minX, y: frame.extent.minY)
                let result = overlay.transformed(by: position).composited(over: frame)
                request.finish(with: result.cropped(to: frame.extent), context: nil)
            })
        try Task.checkCancellation()

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("watermark_\(UUID().uuidString).mp4")
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw WatermarkExportError.exportFailed
        }
        exporter.videoComposition = videoComposition

        guard generation == id else { throw CancellationError() }
        exportProgress = 0
        let progressTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled, generation == id else { return }
                exportProgress = Double(exporter.progress)
            }
        }
        defer { progressTask.cancel() }

        do {
            try await exporter.export(to: outURL, as: .mp4)
            try Task.checkCancellation()
            if hasAudio, try await AVURLAsset(url: outURL).loadTracks(withMediaType: .audio).isEmpty {
                throw WatermarkExportError.exportFailed
            }
        } catch {
            try? FileManager.default.removeItem(at: outURL)
            throw error
        }
        if generation == id { exportProgress = 1 }
        return outURL
    }
}

// MARK: - 导出结果包装（URL 在 iOS 26 SDK 下不再遵循 Identifiable）

struct ExportedMediaFile: Identifiable {
    let id = UUID()
    let url: URL
    var isVideo: Bool { UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true }
}

// MARK: - 相册视频导入（复制到临时目录，避免大文件读入内存）

nonisolated final class PickedVideoFile: Transferable, Sendable {
    let url: URL
    private init(url: URL) { self.url = url }
    deinit { try? FileManager.default.removeItem(at: url) }

    nonisolated static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let ext = received.file.pathExtension.isEmpty ? "mp4" : received.file.pathExtension
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("wm_src_\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: tmp)
            return PickedVideoFile(url: tmp)
        }
    }
}

private enum WatermarkExportError: LocalizedError {
    case renderFailed
    case noVideoTrack
    case exportFailed

    var errorDescription: String? {
        switch self {
        case .renderFailed: return "图片渲染失败"
        case .noVideoTrack: return "未找到视频轨道"
        case .exportFailed: return "视频导出失败"
        }
    }
}

#Preview {
    NavigationStack { WatermarkToolView() }
}
