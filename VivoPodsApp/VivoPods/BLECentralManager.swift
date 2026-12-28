import Foundation
import CoreBluetooth
import VivoPodsKit

/// CoreBluetooth 中心角色：扫描 → 连接 → 发现特征 → 订阅通知 → 握手 → 查询电量 → 轮询 / 处理主动上报。
/// 所有 UI 状态更新都回到主队列；bleManager 由 SwiftUI @StateObject 持有。
final class VivoBLEManager: NSObject, ObservableObject {

    struct DiscoveredDevice: Identifiable, Equatable {
        let id: UUID
        let name: String
        let modelID: Int?
        let macAddress: String?
        let peripheral: CBPeripheral

        static func == (lhs: DiscoveredDevice, rhs: DiscoveredDevice) -> Bool {
            lhs.id == rhs.id
        }
    }

    enum ConnectionState: Equatable {
        case idle
        case scanning
        case connecting(String)
        case ready(String)
        case failed(String)

        var label: String {
            switch self {
            case .idle: return "未连接"
            case .scanning: return "搜索 vivo TWS 5..."
            case .connecting(let name): return "正在连接 \(name)..."
            case .ready(let name): return "已连接 · \(name)"
            case .failed(let message): return "连接失败：\(message)"
            }
        }
    }

    @Published private(set) var state: ConnectionState = .idle
    @Published private(set) var bluetoothReady = false
    @Published private(set) var discovered: [DiscoveredDevice] = []
    @Published private(set) var cache = BatteryCache()
    @Published private(set) var logs: [String] = []
    @Published private(set) var connectedName: String?

    private let serviceUUID = CBUUID(string: VivoGaia.serviceUUIDString)
    private let writeUUID = CBUUID(string: VivoGaia.writeUUIDString)
    private let notifyUUID = CBUUID(string: VivoGaia.notifyUUIDString)
    private let savedPeripheralKey = "VivoPods.LastPeripheralIdentifier"

    private var central: CBCentralManager!
    private var connectedPeripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?
    private var pollTask: Task<Void, Never>?
    private var handshakeTask: Task<Void, Never>?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    deinit {
        pollTask?.cancel()
        handshakeTask?.cancel()
    }

    // MARK: - 公开操作

    func startScanning() {
        guard central.state == .poweredOn else { return }
        pollTask?.cancel()
        if let peripheral = connectedPeripheral, peripheral.state == .connected {
            central.cancelPeripheralConnection(peripheral)
        }
        connectedPeripheral = nil
        writeCharacteristic = nil
        notifyCharacteristic = nil
        connectedName = nil
        cache.markAllStale()
        discovered.removeAll()
        state = .scanning
        // serviceUUIDs 传 nil：vivo TWS 5 的 FastPair 广播只在厂商数据里带 0x0837，
        // 不保证把 00001100-... 放进广播服务列表，因此先全量扫描再按名称/厂商数据过滤。
        central.scanForPeripherals(withServices: nil, options: [
            CBCentralManagerScanOptionAllowDuplicatesKey: false,
        ])
        log("▶ 开始扫描 BLE 广播")
    }

    func connect(_ device: DiscoveredDevice) {
        central.stopScan()
        state = .connecting(device.name)
        connectedPeripheral = device.peripheral
        device.peripheral.delegate = self
        central.connect(device.peripheral, options: nil)
        UserDefaults.standard.set(device.id.uuidString, forKey: savedPeripheralKey)
        log("▶ 连接 \(device.name)")
    }

    func refreshBattery() {
        guard connectedPeripheral?.state == .connected, writeCharacteristic != nil else {
            log("⚠ 尚未连接，无法查询电量")
            return
        }
        send(VivoGaia.handshakeBytes, label: "握手 00 0A 03 00")
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 250_000_000)
            self.send(VivoGaia.queryBatteryBytes, label: "查询电量 00 1B 02 07")
        }
    }

    func disconnect() {
        pollTask?.cancel()
        handshakeTask?.cancel()
        if let peripheral = connectedPeripheral, peripheral.state == .connected {
            central.cancelPeripheralConnection(peripheral)
        }
        cache.markAllStale()
        connectedName = nil
        state = .idle
        log("■ 已断开")
    }

    func clearLogs() {
        logs.removeAll()
    }

    // MARK: - 帧发送

    private func send(_ bytes: [UInt8], label: String) {
        guard let peripheral = connectedPeripheral,
              peripheral.state == .connected,
              let characteristic = writeCharacteristic else {
            log("⚠ \(label)：写特征不可用")
            return
        }
        // 关键：写特征 properties = 0x04 → writeWithoutResponse。
        // 若误用 .withResponse，CoreBluetooth 会报 "Writing is not permitted."。
        peripheral.writeValue(Data(bytes), for: characteristic, type: .withoutResponse)
        log("▶ \(label)  [\(hex(bytes))]")
    }

    private func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    private func log(_ line: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let stamped = "\(formatter.string(from: Date())) \(line)"
        DispatchQueue.main.async {
            self.logs.append(stamped)
            if self.logs.count > 100 { self.logs.removeFirst(self.logs.count - 100) }
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension VivoBLEManager: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        DispatchQueue.main.async {
            self.bluetoothReady = (central.state == .poweredOn)
        }
        guard central.state == .poweredOn else {
            DispatchQueue.main.async {
                self.state = .failed("蓝牙未开启或不可用")
                self.log("⚠ 蓝牙状态：\(central.state.rawValue)")
            }
            return
        }
        log("✓ 蓝牙已开启")

        // 1. 优先接管系统已连接的 vivo 耳机（已配对并正在出声时，它通常不再广播）
        let knownServices = central.retrieveConnectedPeripherals(withServices: [serviceUUID])
        if let peripheral = knownServices.first {
            log("✓ 发现系统已连接的 vivo 耳机，直接接管 GATT")
            connectPeripheral(peripheral, name: peripheral.name ?? "vivo TWS 5")
            return
        }

        // 2. 尝试上次记住的设备（iOS 允许按 identifier 取回已配对设备）
        if let idString = UserDefaults.standard.string(forKey: savedPeripheralKey),
           let uuid = UUID(uuidString: idString),
           let peripheral = central.retrievePeripherals(withIdentifiers: [uuid]).first {
            log("✓ 找到上次连接的设备，尝试连接")
            connectPeripheral(peripheral, name: peripheral.name ?? "vivo TWS 5")
            return
        }

        startScanning()
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? ""
        let manufacturerData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let fastPair = manufacturerData.map { VivoFastPairAdvertisement.parse([UInt8]($0)) }
        let isVivo = fastPair != nil
            || name.localizedCaseInsensitiveContains("vivo")
            || name.localizedCaseInsensitiveContains("iQOO")

        guard isVivo else { return }
        let displayName = name.isEmpty ? "vivo TWS 5" : name

        DispatchQueue.main.async {
            let device = DiscoveredDevice(
                id: peripheral.identifier,
                name: displayName,
                modelID: fastPair?.modelID,
                macAddress: fastPair?.macAddress,
                peripheral: peripheral
            )
            if !self.discovered.contains(where: { $0.id == device.id }) {
                self.discovered.append(device)
                self.log("✓ 发现 \(displayName)  RSSI=\(RSSI)"
                    + (fastPair?.modelID.map { "  modelID=\($0)" } ?? ""))
                // 只找到一台候选时自动连接，减少用户操作
                if self.discovered.count == 1, self.connectedPeripheral == nil {
                    self.connect(device)
                }
            }
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        DispatchQueue.main.async {
            self.state = .ready(peripheral.name ?? "vivo TWS 5")
            self.connectedName = peripheral.name ?? "vivo TWS 5"
            self.cache.reset()
            self.log("✓ GATT 已连接，发现服务")
        }
        peripheral.delegate = self
        peripheral.discoverServices([serviceUUID])
    }

    func centralManager(_ central: CBCentralManager,
                        didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        DispatchQueue.main.async {
            self.state = .failed(error?.localizedDescription ?? "未知错误")
            self.log("✗ 连接失败：\(error?.localizedDescription ?? "未知错误")")
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        pollTask?.cancel()
        handshakeTask?.cancel()
        writeCharacteristic = nil
        notifyCharacteristic = nil
        DispatchQueue.main.async {
            self.cache.markAllStale()
            self.connectedName = nil
            self.state = .idle
            self.log("■ 耳机断开\(error.map { "：\($0.localizedDescription)" } ?? "")")
        }
    }

    private func connectPeripheral(_ peripheral: CBPeripheral, name: String) {
        central.stopScan()
        connectedPeripheral = peripheral
        DispatchQueue.main.async {
            self.state = .connecting(name)
            self.connectedName = name
            self.discovered = [DiscoveredDevice(
                id: peripheral.identifier, name: name, modelID: nil, macAddress: nil, peripheral: peripheral
            )]
        }
        peripheral.delegate = self
        central.connect(peripheral, options: nil)
    }
}

// MARK: - CBPeripheralDelegate

extension VivoBLEManager: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            log("✗ 发现服务失败：\(error.localizedDescription)")
            return
        }
        guard let services = peripheral.services, !services.isEmpty else {
            log("✗ 未发现 00001100 服务")
            return
        }
        for service in services where service.uuid == serviceUUID {
            log("✓ 找到服务 \(service.uuid.uuidString)")
            peripheral.discoverCharacteristics([writeUUID, notifyUUID], for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        if let error {
            log("✗ 发现特征失败：\(error.localizedDescription)")
            return
        }
        guard let characteristics = service.characteristics else { return }
        for characteristic in characteristics {
            switch characteristic.uuid {
            case writeUUID:
                writeCharacteristic = characteristic
                log("✓ 写特征 \(characteristic.uuid.uuidString) properties=\(characteristic.properties.rawValue)")
            case notifyUUID:
                notifyCharacteristic = characteristic
                peripheral.setNotifyValue(true, for: characteristic)
                log("✓ 订阅通知特征 \(characteristic.uuid.uuidString)")
            default:
                break
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let error {
            log("✗ 订阅通知失败：\(error.localizedDescription)")
            return
        }
        guard characteristic.uuid == notifyUUID, characteristic.isNotifying else { return }
        log("✓ 通知已开启，开始握手与电量查询")
        startSession()
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let error {
            log("✗ 通知接收失败：\(error.localizedDescription)")
            return
        }
        guard characteristic.uuid == notifyUUID, let data = characteristic.value else { return }
        let bytes = [UInt8](data)
        log("◀ 收到 [\(hex(bytes))]")
        handleFrame(VivoFrame.parseGATT(bytes))
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let error { log("✗ 写入失败：\(error.localizedDescription)") }
    }

    // MARK: - 会话编排

    private func startSession() {
        handshakeTask?.cancel()
        pollTask?.cancel()
        // vivo TWS 5 实测路径：不发 TWS 3e 的 0x0202~0x0206 注册通知链，
        // 直接 握手 → 查电量 → 周期查询 + 接收主动推送。
        handshakeTask = Task { @MainActor in
            self.send(VivoGaia.handshakeBytes, label: "握手 00 0A 03 00")
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self.send(VivoGaia.queryBatteryBytes, label: "查询电量 00 1B 02 07")
        }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard !Task.isCancelled, let self else { break }
                await MainActor.run {
                    self.send(VivoGaia.queryBatteryBytes, label: "定时轮询电量")
                }
            }
        }
    }

    private func handleFrame(_ frame: VivoFrame?) {
        guard let frame else {
            log("⚠ 无效帧（长度 < 4）")
            return
        }
        // 耳机会主动索要手机时间；不应答可能影响后续交互
        if frame.vendor == VivoGaia.Vendor.vivo.rawValue,
           frame.command == VivoGaia.Command.requestPhoneTime.rawValue {
            log("◀ 耳机索要手机时间，自动应答")
            if let reply = VivoTimeSync.encodePhoneTimeReply() {
                send(reply, label: "应答手机时间 0x0509")
            }
            return
        }

        if frame.vendor == VivoGaia.Vendor.gaia.rawValue,
           frame.command == VivoGaia.Command.handshakeReport.rawValue {
            log("✓ 握手响应 \(frame.hexString)")
            return
        }

        if let battery = BatteryState.parse(frame) {
            DispatchQueue.main.async {
                self.cache.update(battery)
            }
            log("✓ 电量：L=\(battery.left.level.map(String.init) ?? "—")% "
                + "R=\(battery.right.level.map(String.init) ?? "—")% "
                + "盒=\(battery.caseBox.level.map(String.init) ?? "—")% "
                + "充电位=\(String(format: "%02X", battery.status))")
            return
        }

        if let cross = VivoTelemetry.crossCheckLevels(from: frame) {
            log("✓ 埋点交叉验证左右耳：\(cross.left)% / \(cross.right)%")
            return
        }

        log("· 其他上报 vendor=\(String(format: "%04X", frame.vendor)) "
            + "cmd=\(String(format: "%04X", frame.command))")
    }
}
