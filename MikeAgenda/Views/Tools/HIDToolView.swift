import SwiftUI

struct HIDToolView: View {
    #if canImport(CoreNFC) && !targetEnvironment(macCatalyst)
    @StateObject private var reader = HIDReader()
    @Environment(\.scenePhase) private var scenePhase
    #endif

    var body: some View {
        Group {
            #if canImport(CoreNFC) && !targetEnvironment(macCatalyst)
            List {
                Section {
                    switch reader.state {
                    case .unsupported:
                        unavailable
                    case .scanning:
                        ProgressView("请将 iPhone 顶部贴近居民身份证")
                    case .ready:
                        scanButton("开始扫描")
                    case .failed(let message):
                        Label(message, systemImage: "exclamationmark.triangle")
                        scanButton("重试")
                    case .result:
                        scanButton("重新扫描")
                        Button("清除结果", role: .destructive) { reader.clear() }
                    }
                } header: {
                    Text("中国居民身份证")
                } footer: {
                    Text("尝试读取卡体管理号和芯片信息，不读取姓名、身份证号、住址或照片。结果不上传、不保存，离开页面或进入后台时清除。")
                }

                if case .result(let info) = reader.state {
                    managementDetails(info.management)
                        .privacySensitive()
                    chipDetails(info)
                        .privacySensitive()
                }
            }
            .task { reader.start() }
            .onDisappear { reader.clear() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { reader.clear() }
            }
            #else
            unavailable
            #endif
        }
        .navigationTitle("HID")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var unavailable: some View {
        ContentUnavailableView("NFC 不可用", systemImage: "wave.3.right.circle",
                               description: Text("请使用支持 NFC 读卡的 iPhone。"))
    }

    #if canImport(CoreNFC) && !targetEnvironment(macCatalyst)
    private func scanButton(_ title: String) -> some View {
        Button(action: reader.start) {
            Label(title, systemImage: "wave.3.right.circle")
        }
    }

    private func managementDetails(_ result: HIDManagementRead) -> some View {
        Section {
            if let serial = result.cardSerial {
                field(result.isCandidate ? "候选管理号（16 字节）" : "证卡序列号（16 字节）", HIDChipInfo.hex(serial))
            } else {
                Label("未读到有效的证卡序列号", systemImage: "exclamationmark.circle")
            }
            if let serial = result.chipSerial {
                field("芯片序列号（8 字节）", HIDChipInfo.hex(serial))
            }
            ForEach(result.diagnostics.indices, id: \.self) { index in
                Text(result.diagnostics[index])
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("卡体管理号")
        } footer: {
            if result.isCandidate && result.cardSerial != nil {
                Text("返回格式与 24 字节标准结构不同。这里只显示前 16 字节作为候选值，无法确认其唯一性。")
            }
        }
    }

    private func chipDetails(_ info: HIDChipInfo) -> some View {
        Section {
            field("应用标识（AID）", info.aid)
            field("标签标识（Identifier）", HIDChipInfo.hex(info.identifier))
            if info.identifierIsZero {
                Text("系统返回的标识全为零，无法用它区分卡片。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            field("应用数据（ATQB）", HIDChipInfo.hex(info.applicationData))
            if let data = info.applicationData, !data.isEmpty {
                LabeledContent("数据编码", value: info.proprietaryCoding ? "专有格式" : "ISO 14443-3")
            }
            field("历史字节（ATS）", HIDChipInfo.hex(info.historicalBytes))
            if let pace = info.supportsPACE {
                LabeledContent("PACE 支持标记", value: pace ? "是" : "否")
            }
        } header: {
            Text("芯片信息 · ISO 7816")
        } footer: {
            Text("应用标识用于选择卡片应用。标签标识与公民身份号码不同，读到这些数据也无法验证证件真伪。")
        }
    }

    private func field(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.body.monospaced())
        }
    }
    #endif
}
