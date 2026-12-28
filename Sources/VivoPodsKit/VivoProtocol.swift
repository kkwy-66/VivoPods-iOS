import Foundation

// MARK: - 常量与命令空间
//
// 协议事实来自社区公开逆向与真机验证：
// - Zhaoyi-ya/TWS-Pods-PC (vivo/PROTOCOL.md, GPL-3.0-only)
// - FxRayHughes/vivopods-mac (VivoPodsKit, GPL-3.0-only)
//
// iOS 官方 App 走 BLE GATT，帧封装为「裸 content」：
//   vendor(2, big-endian) | command(2, big-endian) | payload
// 没有 RFCOMM/SPP 那条通道的 FF 前导、version、flags、length 字段。
// GATT 写特征 properties = 0x04，即 writeWithoutResponse（0x08 才是带响应写）。
public enum VivoGaia {
    public enum Vendor: UInt16 {
        /// Qualcomm GAIA 通用握手 vendor
        case gaia = 0x000A
        /// vivo 私有命令空间
        case vivo = 0x001B
    }

    public enum Command: UInt16 {
        case handshake = 0x0300
        case handshakeReport = 0x8300
        case queryBattery = 0x0207
        case reportBattery = 0x8207
        case queryNoiseMode = 0x0230
        case reportNoiseMode = 0x8230
        case requestPhoneTime = 0x8509
        case replyPhoneTime = 0x0509
        case reportTracking = 0x8224
    }

    /// GATT 服务 UUID
    public static let serviceUUIDString = "00001100-D102-11E1-9B23-00025B00A5A5"
    /// 写特征 UUID（properties = 0x04 → writeWithoutResponse）
    public static let writeUUIDString = "00001101-D102-11E1-9B23-00025B00A5A5"
    /// 通知特征 UUID（properties = 0x12 → notify）
    public static let notifyUUIDString = "00001102-D102-11E1-9B23-00025B00A5A5"
    /// 其他特征（官方 App 忽略）
    public static let auxiliaryUUIDString = "00001103-D102-11E1-9B23-00025B00A5A5"

    /// 握手帧：00 0A 03 00
    public static let handshakeBytes: [UInt8] = [0x00, 0x0A, 0x03, 0x00]
    /// 查询电量：00 1B 02 07
    public static let queryBatteryBytes: [UInt8] = [0x00, 0x1B, 0x02, 0x07]
    /// 查询降噪模式：00 1B 02 30（v0.1 只读，可选）
    public static let queryNoiseModeBytes: [UInt8] = [0x00, 0x1B, 0x02, 0x30]

    public static func frame(_ vendor: Vendor, _ command: Command, payload: [UInt8] = []) -> VivoFrame {
        VivoFrame(vendor: vendor.rawValue, command: command.rawValue, payload: payload)
    }
}

// MARK: - GATT 裸帧

public struct VivoFrame: Equatable, Sendable {
    public let vendor: UInt16
    public let command: UInt16
    public let payload: [UInt8]

    public init(vendor: UInt16, command: UInt16, payload: [UInt8] = []) {
        self.vendor = vendor
        self.command = command
        self.payload = payload
    }

    public var hexString: String {
        (Self.encodeGATT(self) ?? []).map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    /// 编码为 GATT 裸 content，大端序
    public static func encodeGATT(_ frame: VivoFrame) -> [UInt8]? {
        guard frame.vendor <= UInt16.max, frame.command <= UInt16.max else { return nil }
        var bytes: [UInt8] = [
            UInt8(frame.vendor >> 8), UInt8(frame.vendor & 0xFF),
            UInt8(frame.command >> 8), UInt8(frame.command & 0xFF),
        ]
        bytes.append(contentsOf: frame.payload)
        return bytes
    }

    /// 解析 CoreBluetooth 通知回调给出的一整帧
    public static func parseGATT(_ bytes: [UInt8]) -> VivoFrame? {
        guard bytes.count >= 4 else { return nil }
        let vendor = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
        let command = (UInt16(bytes[2]) << 8) | UInt16(bytes[3])
        return VivoFrame(vendor: vendor, command: command, payload: Array(bytes[4...]))
    }

    /// 响应命令 = 请求命令 | 0x8000
    public var isReport: Bool { (command & 0x8000) != 0 }
}

// MARK: - 电量

/// 单个部件的电量读数。`level == nil` 表示耳机上报 0xFF 等无效值。
public struct BatteryReading: Equatable, Sendable {
    public var level: Int?
    public var isCharging: Bool
    /// true 时 UI 应置灰，而不是显示旧数值或 0%
    public var isStale: Bool

    public init(level: Int? = nil, isCharging: Bool = false, isStale: Bool = false) {
        self.level = level
        self.isCharging = isCharging
        self.isStale = isStale
    }

    /// 0...100 为有效；>100（常见 0xFF）表示该项无效，例如耳机不在盒中时仓电量
    public static func validLevel(_ byte: UInt8) -> Int? {
        byte <= 100 ? Int(byte) : nil
    }
}

public struct BatteryState: Equatable, Sendable {
    public let status: UInt8
    public let left: BatteryReading
    public let right: BatteryReading
    public let caseBox: BatteryReading

    public init(status: UInt8, left: BatteryReading, right: BatteryReading, caseBox: BatteryReading) {
        self.status = status
        self.left = left
        self.right = right
        self.caseBox = caseBox
    }

    /// 0x001B 8207 → payload: [status][左%][右%][仓%][充电位]
    /// 充电位 bit0=左、bit1=右、bit2=充电盒
    public static func parse(_ frame: VivoFrame) -> BatteryState? {
        guard frame.vendor == VivoGaia.Vendor.vivo.rawValue,
              frame.command == VivoGaia.Command.reportBattery.rawValue,
              frame.payload.count >= 5 else { return nil }
        let p = frame.payload
        let flags = p[4]
        let leftLevel = BatteryReading.validLevel(p[1])
        let rightLevel = BatteryReading.validLevel(p[2])
        let caseLevel = BatteryReading.validLevel(p[3])
        return BatteryState(
            status: p[0],
            left: BatteryReading(level: leftLevel, isCharging: (flags & 0x01) != 0, isStale: leftLevel == nil),
            right: BatteryReading(level: rightLevel, isCharging: (flags & 0x02) != 0, isStale: rightLevel == nil),
            caseBox: BatteryReading(level: caseLevel, isCharging: (flags & 0x04) != 0, isStale: caseLevel == nil)
        )
    }
}

/// 电量缓存策略：0xFF 时保留上次有效读数但置灰；断连全部置灰；换设备清空。
public struct BatteryCache: Equatable, Sendable {
    public private(set) var left = BatteryReading(isStale: true)
    public private(set) var right = BatteryReading(isStale: true)
    public private(set) var caseBox = BatteryReading(isStale: true)

    public init() {}

    public mutating func update(_ state: BatteryState) {
        apply(state.left, to: &left)
        apply(state.right, to: &right)
        apply(state.caseBox, to: &caseBox)
    }

    private func apply(_ incoming: BatteryReading, to slot: inout BatteryReading) {
        if let level = incoming.level {
            slot = BatteryReading(level: level, isCharging: incoming.isCharging, isStale: false)
        } else {
            slot.isStale = true
        }
    }

    public mutating func markAllStale() {
        left.isStale = true
        right.isStale = true
        caseBox.isStale = true
    }

    public mutating func reset() {
        left = BatteryReading(isStale: true)
        right = BatteryReading(isStale: true)
        caseBox = BatteryReading(isStale: true)
    }

    /// 所有「有效且未过期」部件中的最低电量，用于简洁摘要
    public var lowestFreshLevel: Int? {
        [left, right, caseBox].compactMap { $0.isStale ? nil : $0.level }.min()
    }
}

// MARK: - 耳机主动请求：手机时间同步

public enum VivoTimeSync {
    /// 耳机索要手机时间（0x001B 8509）时，用 0x001B 0509 应答。
    /// payload 为 7 字节纯二进制（不是 BCD）：[世纪, 年, 月, 日, 时, 分, 秒]
    /// 例：14 1A 08 06 0B 0C 1D → 2026-08-06 11:12:29
    public static func encodePhoneTimeReply(at date: Date = Date(), timeZone: TimeZone = .current) -> [UInt8]? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        guard let year = c.year, let month = c.month, let day = c.day,
              let hour = c.hour, let minute = c.minute, let second = c.second else { return nil }
        let frame = VivoGaia.frame(.vivo, .replyPhoneTime, payload: [
            UInt8(year / 100),
            UInt8(year % 100),
            UInt8(month),
            UInt8(day),
            UInt8(hour),
            UInt8(minute),
            UInt8(second),
        ])
        return VivoFrame.encodeGATT(frame)
    }
}

// MARK: - 埋点交叉验证

public enum VivoTelemetry {
    /// 0x8224 的 payload 内嵌 JSON，其中 "C":"85_94" 是左右耳电量，用于核对 0x8207
    public static func crossCheckLevels(from frame: VivoFrame) -> (left: Int, right: Int)? {
        guard frame.vendor == VivoGaia.Vendor.vivo.rawValue,
              frame.command == VivoGaia.Command.reportTracking.rawValue else { return nil }
        guard let text = String(bytes: frame.payload, encoding: .utf8),
              let range = text.range(of: "\"C\":\"") else { return nil }
        let rest = text[range.upperBound...]
        let digits = rest.prefix(while: { $0.isNumber || $0 == "_" })
        let parts = digits.split(separator: "_", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let l = Int(parts[0]), let r = Int(parts[1]),
              (0...100).contains(l), (0...100).contains(r) else { return nil }
        return (l, r)
    }
}

// MARK: - FastPair 广播解析

public struct VivoFastPairIdentity: Equatable, Sendable {
    public let uuid: UInt16
    public let bleType: UInt8
    public let protocolVersion: UInt8
    public let modelID: Int?
    public let macAddress: String?
}

/// 解析 CoreBluetooth 的 CBAdvertisementDataManufacturerDataKey（不含 AD type/length）
/// 布局（小端）：[0:2] 厂商ID 0x0837/0x8486, [2] bleType 0x08, [3] 版本 0x01/0x02,
/// [4:10] MAC, [15] 型号ID（V2 且为 0xFF 时取 [18:20] 小端 16 位）
public enum VivoFastPairAdvertisement {
    public static let uuidNew: UInt16 = 0x0837
    public static let uuidLegacy: UInt16 = 0x8486
    /// vivo TWS 5 实测：内部型号 id 192 (DPD2523_BASE)
    public static let tws5ModelID = 192

    public static func parse(_ bytes: [UInt8]) -> VivoFastPairIdentity? {
        guard bytes.count >= 4 else { return nil }
        let uuid = UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
        guard uuid == uuidNew || uuid == uuidLegacy else { return nil }
        guard bytes[2] == 0x08 else { return nil }
        let version = bytes[3]
        guard version == 0x01 || version == 0x02 else { return nil }

        var modelID: Int?
        if bytes.count > 15 {
            let marker = bytes[15]
            if version == 0x02, marker == 0xFF, bytes.count > 19 {
                modelID = Int(bytes[18]) | (Int(bytes[19]) << 8)
            } else {
                modelID = Int(marker)
            }
        }

        var mac: String?
        if bytes.count >= 10 {
            mac = bytes[4..<10].map { String(format: "%02X", $0) }.joined(separator: ":")
        }
        return VivoFastPairIdentity(
            uuid: uuid,
            bleType: bytes[2],
            protocolVersion: version,
            modelID: modelID,
            macAddress: mac
        )
    }
}
