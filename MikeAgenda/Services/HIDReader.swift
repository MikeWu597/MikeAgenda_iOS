#if canImport(CoreNFC) && !targetEnvironment(macCatalyst)
import Combine
import CoreNFC
import Foundation

@MainActor
final class HIDReader: NSObject, ObservableObject, @preconcurrency NFCTagReaderSessionDelegate {
    enum State {
        case ready, scanning, unsupported
        case failed(String)
        case result(HIDChipInfo)
    }

    @Published private(set) var state: State = .ready
    private var session: NFCTagReaderSession?

    func start() {
        guard session == nil else { return }
        guard NFCTagReaderSession.readingAvailable else {
            state = .unsupported
            return
        }

        // All delegate callbacks are delivered on the main queue.
        if #available(iOS 26.4, *) {
            let config = NFCTagReaderSession.Configuration(
                pollingOption: .iso14443,
                iso7816SelectIdentifiers: [HIDChipInfo.residentCardAID]
            )
            session = NFCTagReaderSession(configuration: config, delegate: self, queue: .main)
        } else {
            session = NFCTagReaderSession(pollingOption: .iso14443, delegate: self, queue: .main)
        }
        guard let session else {
            state = .failed("无法启动 NFC，请稍后重试。")
            return
        }
        state = .scanning
        session.alertMessage = "请将 iPhone 顶部贴近居民身份证，保持不动。"
        session.begin()
    }

    func clear() {
        let previous = session
        session = nil
        previous?.invalidate()
        state = .ready
    }

    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        guard self.session === session else { return }
        self.session = nil
        switch (error as? NFCReaderError)?.code {
        case .readerSessionInvalidationErrorUserCanceled:
            state = .ready
        case .readerSessionInvalidationErrorSessionTimeout:
            state = .failed("扫描超时。请取下较厚的手机壳，将 iPhone 顶部贴近身份证后重试。")
        case .readerSessionInvalidationErrorSystemIsBusy:
            state = .failed("NFC 正忙，请稍后重试。")
        case .readerErrorSecurityViolation:
            state = .failed("当前安装包缺少 NFC 读卡权限，请检查签名和描述文件。")
        case .readerErrorUnsupportedFeature:
            state = .unsupported
        default:
            state = .failed("NFC 扫描中断，请重新扫描。")
        }
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard self.session === session else { return }
        guard tags.count == 1, let tag = tags.first else {
            fail(session, "请移开其他卡片，每次只读取一张身份证。")
            return
        }
        guard case .iso7816(let chip) = tag,
              chip.initialSelectedAID.uppercased() == HIDChipInfo.residentCardAID else {
            fail(session, "未匹配居民身份证应用，请检查卡片后重试。")
            return
        }

        Task {
            do {
                try await session.connect(to: tag)
            } catch {
                fail(session, "卡片连接失败，请保持身份证紧贴手机后重试。")
                return
            }
            guard self.session === session else { return }
            var pace: Bool?
            if #available(iOS 26.4, *) {
                pace = chip.supportsPACE
            }
            session.alertMessage = "正在读取卡体管理号，请保持不动。"
            let management = await HIDManagementRead.read { command in
                guard self.session === session, let apdu = NFCISO7816APDU(data: command.bytes) else {
                    throw CancellationError()
                }
                let reply: NFCISO7816ResponseAPDU = try await chip.sendCommand(apdu: apdu)
                return HIDManagementRead.Reply(
                    status: UInt16(reply.statusWord1) << 8 | UInt16(reply.statusWord2),
                    data: reply.payload ?? Data()
                )
            }
            guard self.session === session else { return }
            let info = HIDChipInfo(
                aid: chip.initialSelectedAID,
                identifier: chip.identifier,
                applicationData: chip.applicationData,
                historicalBytes: chip.historicalBytes,
                proprietaryCoding: chip.proprietaryApplicationDataCoding,
                supportsPACE: pace,
                management: management
            )
            self.session = nil
            if management.cardSerial == nil {
                session.alertMessage = "已连接芯片，未读到卡体管理号。"
            } else {
                session.alertMessage = management.isCandidate ? "已读取候选管理号" : "已读取卡体管理号"
            }
            session.invalidate()
            state = .result(info)
        }
    }

    private func fail(_ session: NFCTagReaderSession, _ message: String) {
        guard self.session === session else { return }
        self.session = nil
        session.invalidate(errorMessage: message)
        state = .failed(message)
    }
}
#endif
