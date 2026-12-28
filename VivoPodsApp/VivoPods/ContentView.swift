import SwiftUI
import VivoPodsKit

struct ContentView: View {
    @EnvironmentObject private var ble: VivoBLEManager
    @State private var showDebugLog = false
    @State private var demoMode = false

    // 演示模式：没带耳机时也能先核对 AirPods 风格界面
    private var demoLeft: BatteryReading { BatteryReading(level: 85, isCharging: false, isStale: false) }
    private var demoRight: BatteryReading { BatteryReading(level: 94, isCharging: true, isStale: false) }
    private var demoCase: BatteryReading { BatteryReading(level: 60, isCharging: false, isStale: false) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    statusHeader
                    BatteryPopupCard(
                        left: demoMode ? demoLeft : ble.cache.left,
                        right: demoMode ? demoRight : ble.cache.right,
                        caseBox: demoMode ? demoCase : ble.cache.caseBox,
                        deviceName: demoMode ? "vivo TWS 5（演示）" : (ble.connectedName ?? "vivo TWS 5"),
                        isConnected: demoMode || ble.connectedName != nil
                    )

                    if !demoMode {
                        controls
                        deviceList
                    }

                    Text("v0.1 为应用内电量卡片。开盖系统级弹窗属第二阶段：iOS 允许声明蓝牙后台模式，但系统仍可能暂停或终止应用。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("VivoPods")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        Button {
                            demoMode.toggle()
                        } label: {
                            Image(systemName: demoMode ? "sparkles" : "sparkles")
                                .foregroundStyle(demoMode ? .orange : .secondary)
                        }
                        .accessibilityLabel("界面预览")
                        Button {
                            showDebugLog = true
                        } label: {
                            Image(systemName: "terminal")
                        }
                        .accessibilityLabel("协议调试日志")
                    }
                }
            }
            .sheet(isPresented: $showDebugLog) { debugLogView }
        }
    }

    private var statusHeader: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(statusColor)
                .frame(width: 10, height: 10)
            Text(demoMode ? "演示数据预览" : ble.state.label)
                .font(.subheadline.weight(.medium))
            Spacer()
            if let lowest = ble.cache.lowestFreshLevel, !demoMode {
                Text("最低 \(lowest)%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 6)
    }

    private var statusColor: Color {
        if demoMode { return .orange }
        switch ble.state {
        case .ready: return .green
        case .scanning, .connecting: return .orange
        case .failed: return .red
        case .idle: return .secondary
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button {
                ble.refreshBattery()
            } label: {
                Label("刷新电量", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(ble.connectedName == nil)

            Button {
                ble.startScanning()
            } label: {
                Label("重新搜索", systemImage: "radiowaves.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(!ble.bluetoothReady)
        }
    }

    private var deviceList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("附近设备")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if ble.discovered.isEmpty {
                Text("尚未发现 vivo / iQOO 耳机。请确认耳机已开机、靠近 iPhone，并已开启蓝牙。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            } else {
                ForEach(ble.discovered) { device in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.name).font(.subheadline.weight(.medium))
                            if let mac = device.macAddress {
                                Text("MAC \(mac)" + (device.modelID.map { " · modelID \($0)" } ?? ""))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button(ble.connectedName == device.name ? "已连接" : "连接") {
                            ble.connect(device)
                        }
                        .buttonStyle(.bordered)
                        .disabled(ble.connectedName == device.name)
                    }
                    .padding(12)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private var debugLogView: some View {
        NavigationStack {
            VStack {
                HStack {
                    Text("原始帧调试台 · 真机联调时请截图反馈")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("清空") { ble.clearLogs() }
                }
                .padding(.horizontal)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(ble.logs.enumerated()), id: \.offset) { index, line in
                                Text(line)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.primary)
                                    .id(index)
                            }
                        }
                        .padding()
                    }
                    .onChange(of: ble.logs.count) { _ in
                        withAnimation { proxy.scrollTo(ble.logs.count - 1, anchor: .bottom) }
                    }
                }
            }
            .navigationTitle("协议日志")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showDebugLog = false }
                }
            }
        }
    }
}
