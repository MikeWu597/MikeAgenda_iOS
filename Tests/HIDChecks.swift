import Foundation

// From the project root, compile with MikeAgenda/Models/HIDChipInfo.swift and run.
@main
struct HIDChecks {
    static func main() async throws {
        let config = try plist("Info.plist")
        let identifiers = config["com.apple.developer.nfc.readersession.iso7816.select-identifiers"] as? [String]
        precondition(identifiers == [HIDChipInfo.residentCardAID])
        precondition((config["NFCReaderUsageDescription"] as? String)?.isEmpty == false)

        let formats = "com.apple.developer.nfc.readersession.formats"
        let ios = try plist("MikeAgenda/MikeAgenda.entitlements")
        let mac = try plist("MikeAgenda/MikeAgenda-Catalyst.entitlements")
        precondition(ios[formats] as? [String] == ["TAG"])
        precondition(mac[formats] == nil)

        precondition(HIDChipInfo.hex(nil) == "未返回")
        precondition(HIDChipInfo.hex(Data()) == "未返回")
        precondition(HIDChipInfo.hex(Data([0, 10, 255])) == "00 0A FF")
        precondition(!chip([]).identifierIsZero)
        precondition(!chip([0, 1, 0, 0]).identifierIsZero)
        precondition(chip([0, 0, 0, 0]).identifierIsZero)
        await checkManagementReads()
        print("HID checks passed: configuration, formatting, management file parsing and errors.")
    }

    private static func checkManagementReads() async {
        typealias Reply = HIDManagementRead.Reply
        let ok = Reply(status: 0x9000, data: Data())
        let denied = Reply(status: 0x6982, data: Data())
        let bytes = Data(1...32)
        func simulate(_ replies: [Reply], _ expected: [HIDManagementRead.Command]) async -> HIDManagementRead {
            var commands = [HIDManagementRead.Command]()
            let result = await HIDManagementRead.read { command in
                commands.append(command)
                guard commands.count <= replies.count else { throw CancellationError() }
                return replies[commands.count - 1]
            }
            precondition(commands == expected)
            return result
        }
        let selectFailure = await simulate([denied], [.selectFile])
        precondition(selectFailure.cardSerial == nil)
        let fileFailure = await simulate([ok, denied], [.selectFile, .readFile(32)])
        precondition(fileFailure.cardSerial == nil && fileFailure.diagnostics.first?.contains("9000") == true)
        let standard = await simulate([ok, Reply(status: 0x6C18, data: Data()),
                                       Reply(status: 0x9000, data: bytes.prefix(24))],
                                      [.selectFile, .readFile(32), .readFile(24)])
        precondition(!standard.isCandidate && standard.chipSerial == bytes.prefix(8))
        precondition(standard.cardSerial == bytes.subdata(in: 8..<24))
        let candidate = await simulate([ok, Reply(status: 0x9000, data: bytes),
                                        Reply(status: 0x9000, data: bytes.suffix(8))],
                                       [.selectFile, .readFile(32), .chipSerial])
        precondition(candidate.isCandidate && candidate.cardSerial == bytes.prefix(16))
        precondition(candidate.chipSerial == bytes.suffix(8))
        let interrupted = await simulate([ok, Reply(status: 0x9000, data: bytes.prefix(16))],
                                         [.selectFile, .readFile(32), .chipSerial])
        precondition(interrupted.cardSerial == bytes.prefix(16) && interrupted.chipSerial == nil)
        for invalid in [Data(), bytes.prefix(23), Data(repeating: 0, count: 24), Data(repeating: 255, count: 24)] {
            let result = await simulate([ok, Reply(status: 0x9000, data: invalid)], [.selectFile, .readFile(32)])
            precondition(result.cardSerial == nil && result.chipSerial == nil)
        }
    }

    private static func chip(_ bytes: [UInt8]) -> HIDChipInfo {
        HIDChipInfo(aid: HIDChipInfo.residentCardAID, identifier: Data(bytes),
                    applicationData: nil, historicalBytes: nil, proprietaryCoding: false, supportsPACE: nil,
                    management: HIDManagementRead())
    }

    private static func plist(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let value = try PropertyListSerialization.propertyList(from: data, format: nil)
        guard let dictionary = value as? [String: Any] else { fatalError("Invalid plist: \(path)") }
        return dictionary
    }
}
