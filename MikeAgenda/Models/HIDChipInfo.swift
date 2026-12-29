import Foundation

/// A snapshot of the metadata returned by Core NFC. No card or session is retained.
struct HIDChipInfo {
    static let residentCardAID = "F049442E43484E"

    let aid: String
    let identifier: Data
    let applicationData: Data?
    let historicalBytes: Data?
    let proprietaryCoding: Bool
    let supportsPACE: Bool?
    let management: HIDManagementRead

    var identifierIsZero: Bool {
        !identifier.isEmpty && identifier.allSatisfy { $0 == 0 }
    }

    static func hex(_ data: Data?) -> String {
        guard let data, !data.isEmpty else { return "未返回" }
        return data.map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}

/// Read-only resident card commands. See GA/T 490-2019 §4.6 and
/// https://nfsee.nfc.im/add-card-support/ for the different wire layout.
struct HIDManagementRead {
    enum Command: Equatable {
        case selectFile
        case readFile(UInt8)
        case chipSerial

        var bytes: Data {
            switch self {
            case .selectFile: return Data([0x00, 0xA4, 0x00, 0x00, 0x02, 0x60, 0x02])
            case .readFile(let length): return Data([0x80, 0xB0, 0x00, 0x00, length])
            case .chipSerial: return Data([0x00, 0x36, 0x00, 0x00, 0x08])
            }
        }

        var title: String {
            switch self {
            case .selectFile: return "选择管理号文件"
            case .readFile: return "读取管理号文件"
            case .chipSerial: return "读取芯片序列号"
            }
        }
    }

    struct Reply {
        let status: UInt16
        let data: Data
    }

    private(set) var cardSerial: Data?
    private(set) var chipSerial: Data?
    private(set) var isCandidate = false
    private(set) var diagnostics: [String] = []

    static func read(send: (Command) async throws -> Reply) async -> Self {
        var result = Self()
        var command = Command.selectFile
        do {
            func request(_ next: Command) async throws -> Reply {
                command = next
                let reply = try await send(next)
                let sw = String(format: "%04X", reply.status)
                result.diagnostics.append("\(next.title) · SW \(sw) · \(reply.data.count) 字节")
                switch reply.status {
                case 0x6982, 0x6985: result.diagnostics.append("卡片未允许当前操作，已停止读取。")
                case 0x6A82: result.diagnostics.append("未找到管理号文件。")
                case 0x6D00, 0x6E00: result.diagnostics.append("卡片不支持该指令。")
                default: break
                }
                return reply
            }

            guard try await request(.selectFile).status == 0x9000 else { return result }
            var file = try await request(.readFile(32))
            // Only retry a length correction requested by the card, never an access denial.
            if file.status == 0x6C18 || file.status == 0x6C10 {
                file = try await request(.readFile(UInt8(truncatingIfNeeded: file.status)))
            }
            guard file.status == 0x9000 else { return result }
            switch file.data.count {
            case 24:
                result.chipSerial = validSerial(file.data.prefix(8))
                result.cardSerial = validSerial(file.data.suffix(16))
            case 16, 32:
                result.isCandidate = true
                result.cardSerial = validSerial(file.data.prefix(16))
                let chip = try await request(.chipSerial)
                if chip.status == 0x9000, chip.data.count == 8 {
                    result.chipSerial = validSerial(chip.data)
                }
            default:
                result.diagnostics.append("返回长度无法识别，未解析序列号。")
            }
        } catch {
            result.diagnostics.append("\(command.title)时通信中断（错误码 \((error as NSError).code)）。")
        }
        return result
    }

    private static func validSerial(_ data: Data) -> Data? {
        guard !data.allSatisfy({ $0 == 0 }), !data.allSatisfy({ $0 == 0xFF }) else { return nil }
        return data
    }
}
