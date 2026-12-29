import SwiftUI
import MapKit
import Photos
import CoreLocation

// MARK: - 系统相机包装

private struct CameraPicker: UIViewControllerRepresentable {
    var onCapture: (UIImage, CheckInCapture) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let vc = UIImagePickerController()
        vc.sourceType = .camera
        vc.cameraCaptureMode = .photo
        vc.delegate = context.coordinator
        context.coordinator.start()
        return vc
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    static func dismantleUIViewController(_ controller: UIImagePickerController, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate, CLLocationManagerDelegate {
        private let manager = CLLocationManager()
        private var samples: [CLLocation] = []

        func start() {
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyBest
            if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
            locationManagerDidChangeAuthorization(manager)
        }

        func stop() {
            manager.stopUpdatingLocation()
            manager.delegate = nil
            samples.removeAll()
        }

        func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
            if manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse {
                manager.startUpdatingLocation()
            } else {
                manager.stopUpdatingLocation()
                samples.removeAll()
            }
        }

        func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
            samples.append(contentsOf: locations)
        }

        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                let capture = CheckInCapture(metadata: info[.mediaMetadata] as? [String: Any],
                                             samples: samples, confirmedAt: Date())
                stop()
                parent.onCapture(image, capture)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - 打卡合成图（预览与导出共用，所有尺寸按画布宽度等比缩放）

struct CheckInComposedView: View {
    let image: UIImage
    let capturedAt: Date
    let address: String?
    let width: CGFloat

    private var height: CGFloat { width * image.size.height / max(image.size.width, 1) }

    private var timeText: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: capturedAt)
    }

    private var dateText: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy.MM.dd"
        return f.string(from: capturedAt)
    }

    var body: some View {
        let timeFont = width * 0.058
        let dateFont = width * 0.020
        let titleFont = width * 0.024
        let addrFont = width * 0.021

        ZStack(alignment: .bottom) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()

            HStack(alignment: .center, spacing: width * 0.022) {
                VStack(alignment: .leading, spacing: width * 0.004) {
                    Text(timeText)
                        .font(.system(size: timeFont, weight: .bold))
                    Text(dateText)
                        .font(.system(size: dateFont, weight: .medium))
                }

                Rectangle()
                    .fill(.white.opacity(0.9))
                    .frame(width: max(width * 0.0015, 1.5), height: timeFont * 1.25)

                VStack(alignment: .leading, spacing: width * 0.008) {
                    Text("签到打卡")
                        .font(.system(size: titleFont, weight: .semibold))
                    HStack(alignment: .top, spacing: width * 0.006) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: addrFont))
                        Text(address ?? "定位中…")
                            .font(.system(size: addrFont, weight: .medium))
                            .lineLimit(3)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.45), radius: width * 0.002, y: width * 0.001)
            .padding(.horizontal, width * 0.045)
            .padding(.bottom, width * 0.05)
        }
        .frame(width: width, height: height)
        .clipped()
    }
}

// MARK: - 打卡工具

struct CheckInToolView: View {
    @State private var photo: UIImage?
    @State private var capturedAt = Date()
    @State private var address: String?
    @State private var captureID = UUID()
    @State private var captureLocation: CLLocation?
    @State private var showCamera = false
    @State private var cameraUnavailable = false
    @State private var autoPresented = false
    @State private var isSaving = false
    @State private var saveNotice: String?
    @State private var exportedFile: ExportedMediaFile?

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let photo {
                    GeometryReader { geo in
                        CheckInComposedView(
                            image: photo,
                            capturedAt: capturedAt,
                            address: address,
                            width: geo.size.width
                        )
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                } else {
                    ContentUnavailableView(
                        "还没有打卡照片",
                        systemImage: "camera",
                        description: Text("拍摄后将自动叠加时间与地点水印")
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.opacity(0.05))

            HStack(spacing: 12) {
                Button { openCamera() } label: {
                    Label(photo == nil ? "拍照" : "重拍", systemImage: "camera")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button { saveToPhotos() } label: {
                    if isSaving {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        Label("保存到相册", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(photo == nil || address == nil || isSaving)

                Button { sharePhoto() } label: {
                    Label("分享", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(photo == nil || address == nil || isSaving)
            }
            .padding()
            .background(.bar)
        }
        .navigationTitle("打卡")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if photo == nil && !autoPresented {
                autoPresented = true
                openCamera()
            }
        }
        .task(id: captureID) {
            guard photo != nil, address == nil, let location = captureLocation else { return }
            let id = captureID
            let resolved = await reverseGeocode(location)
            guard !Task.isCancelled, captureID == id else { return }
            address = resolved
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image, capture in
                photo = image
                capturedAt = capture.time
                captureLocation = capture.location
                // No permission or no sufficiently recent fix: leave the location blank.
                address = capture.location == nil ? "" : nil
                captureID = UUID()
            }
            .ignoresSafeArea()
        }
        .sheet(item: $exportedFile) { file in
            ActivityView(items: [file.url], isVideo: false) { success, error in
                saveNotice = success ? "已保存到相册" : (error ?? "保存到相册失败")
            }
        }
        .alert("提示", isPresented: Binding(
            get: { cameraUnavailable },
            set: { if !$0 { cameraUnavailable = false } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text("此设备不支持相机，请在真机上使用打卡功能")
        }
        .alert("提示", isPresented: Binding(
            get: { saveNotice != nil },
            set: { if !$0 { saveNotice = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(saveNotice ?? "")
        }
    }

    // MARK: - 相机

    private func openCamera() {
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            showCamera = true
        } else {
            cameraUnavailable = true
        }
    }

    // MARK: - MapKit 逆地理编码

    private func reverseGeocode(_ location: CLLocation) async -> String {
        let fallback = String(format: "%.5f, %.5f", location.coordinate.latitude, location.coordinate.longitude)
        guard let request = MKReverseGeocodingRequest(location: location) else { return fallback }
        request.preferredLocale = Locale(identifier: "zh_CN")
        let timeout = Task {
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { request.cancel() }
        }
        defer { timeout.cancel() }
        guard let item = try? await request.mapItems.first else { return fallback }
        let full = item.addressRepresentations?.fullAddress(includingRegion: true, singleLine: true) ?? ""
        if let poi = item.name, !poi.isEmpty, !full.contains(poi) {
            return full.isEmpty ? poi : "\(full) · \(poi)"
        }
        return full.isEmpty ? fallback : full
    }

    // MARK: - 导出

    private func renderImage() -> Data? {
        guard let photo, let address else { return nil }
        let view = CheckInComposedView(
            image: photo,
            capturedAt: capturedAt,
            address: address,
            width: photo.size.width
        )
        let renderer = ImageRenderer(content: view)
        renderer.scale = photo.scale
        return renderer.uiImage?.pngData()
    }

    private func saveToPhotos() {
        guard let data = renderImage() else { return }
        isSaving = true
        PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
        } completionHandler: { success, error in
            Task { @MainActor in
                isSaving = false
                saveNotice = success ? "已保存到相册" : (error?.localizedDescription ?? "保存失败")
            }
        }
    }

    private func sharePhoto() {
        guard let data = renderImage() else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("checkin_\(UUID().uuidString).png")
        do {
            try data.write(to: url)
            exportedFile = ExportedMediaFile(url: url)
        } catch {
            saveNotice = error.localizedDescription
        }
    }
}

#Preview {
    NavigationStack { CheckInToolView() }
}
