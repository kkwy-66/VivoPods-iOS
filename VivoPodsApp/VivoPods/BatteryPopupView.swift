import SwiftUI
import VivoPodsKit

/// AirPods 风格电量弹窗卡片（v0.1：应用内展示；系统级后台自动弹窗为第二阶段）
struct BatteryPopupCard: View {
    let left: BatteryReading
    let right: BatteryReading
    let caseBox: BatteryReading
    let deviceName: String
    let isConnected: Bool

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(deviceName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(isConnected ? "已连接" : "未连接")
                        .font(.caption)
                        .foregroundStyle(isConnected ? Color.green : Color.secondary)
                }
                Spacer()
                Image(systemName: "airpodspro")
                    .font(.system(size: 26))
                    .foregroundStyle(.primary)
            }

            HStack(alignment: .center, spacing: 12) {
                EarbudGlyph(side: .left, reading: left)
                CaseGlyph(reading: caseBox)
                EarbudGlyph(side: .right, reading: right)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)

            Divider()

            HStack(spacing: 0) {
                BatteryColumn(title: "左耳", reading: left)
                Spacer()
                BatteryColumn(title: "充电盒", reading: caseBox)
                Spacer()
                BatteryColumn(title: "右耳", reading: right)
            }
        }
        .padding(22)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 24, y: 10)
    }
}

private struct BatteryColumn: View {
    let title: String
    let reading: BatteryReading

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 3) {
                if reading.isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.caption2)
                        .foregroundStyle(.green)
                }
                Text(reading.isStale || reading.level == nil ? "—" : "\(reading.level!)%")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(color)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.2))
                    Capsule()
                        .fill(color)
                        .frame(width: max(0, (reading.isStale ? 0 : Double(reading.level ?? 0) / 100.0) * geo.size.width))
                }
            }
            .frame(height: 5)
            .padding(.horizontal, 2)
        }
        .frame(minWidth: 72)
        .opacity(reading.isStale ? 0.45 : 1.0)
    }

    private var color: Color {
        guard !reading.isStale, let level = reading.level else { return .secondary }
        if reading.isCharging { return .green }
        if level <= 20 { return .red }
        return .primary
    }
}

private enum EarbudSide { case left, right }

private struct EarbudGlyph: View {
    let side: EarbudSide
    let reading: BatteryReading

    var body: some View {
        ZStack(alignment: .top) {
            // 耳头
            Circle()
                .fill(.primary.opacity(0.88))
                .frame(width: 30, height: 30)
            // 耳柄
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.primary.opacity(0.88))
                .frame(width: 14, height: 40)
                .offset(y: 24)
            // 充电指示
            if reading.isCharging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.green)
                    .offset(x: side == .left ? -10 : 10, y: -8)
            }
        }
        .frame(width: 58, height: 74)
        .opacity(reading.isStale ? 0.35 : 1.0)
    }
}

private struct CaseGlyph: View {
    let reading: BatteryReading

    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.primary.opacity(0.88))
                .frame(width: 74, height: 54)
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(.systemBackground).opacity(0.55))
                .frame(width: 30, height: 3)
                .offset(y: -12)
            if reading.isCharging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.green)
                    .offset(y: -28)
            }
        }
        .frame(width: 84, height: 74)
        .opacity(reading.isStale ? 0.35 : 1.0)
    }
}
