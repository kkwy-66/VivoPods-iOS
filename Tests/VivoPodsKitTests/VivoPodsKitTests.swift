import XCTest
@testable import VivoPodsKit

final class VivoPodsKitTests: XCTestCase {

    func testHandshakeAndBatteryQueryBytes() {
        XCTAssertEqual(VivoGaia.handshakeBytes, [0x00, 0x0A, 0x03, 0x00])
        XCTAssertEqual(VivoGaia.queryBatteryBytes, [0x00, 0x1B, 0x02, 0x07])
        XCTAssertEqual(
            VivoFrame.encodeGATT(VivoGaia.frame(.vivo, .queryBattery)),
            [0x00, 0x1B, 0x02, 0x07]
        )
    }

    func testParseRealBatteryReport() throws {
        // 真机抓包样本：00 1B 82 07 00 55 5E FF 00 → 左 85%、右 94%、仓无效、均未充电
        let bytes: [UInt8] = [0x00, 0x1B, 0x82, 0x07, 0x00, 0x55, 0x5E, 0xFF, 0x00]
        let frame = try XCTUnwrap(VivoFrame.parseGATT(bytes))
        XCTAssertEqual(frame.vendor, 0x001B)
        XCTAssertEqual(frame.command, 0x8207)
        XCTAssertTrue(frame.isReport)

        let state = try XCTUnwrap(BatteryState.parse(frame))
        XCTAssertEqual(state.left.level, 85)
        XCTAssertEqual(state.right.level, 94)
        XCTAssertNil(state.caseBox.level)
        XCTAssertTrue(state.caseBox.isStale)
        XCTAssertFalse(state.left.isCharging)
        XCTAssertFalse(state.right.isCharging)
    }

    func testChargingFlags() throws {
        let bytes: [UInt8] = [0x00, 0x1B, 0x82, 0x07, 0x00, 0x55, 0x5E, 0x3C, 0x07]
        let frame = try XCTUnwrap(VivoFrame.parseGATT(bytes))
        let state = try XCTUnwrap(BatteryState.parse(frame))
        XCTAssertEqual(state.caseBox.level, 60)
        XCTAssertTrue(state.left.isCharging)
        XCTAssertTrue(state.right.isCharging)
        XCTAssertTrue(state.caseBox.isCharging)
    }

    func testBatteryCacheKeepsOldLevelButMarksStale() throws {
        var cache = BatteryCache()
        let first = try XCTUnwrap(BatteryState.parse(
            VivoFrame.parseGATT([0x00, 0x1B, 0x82, 0x07, 0x00, 0x55, 0x5E, 0x3C, 0x01])!
        ))
        cache.update(first)
        XCTAssertEqual(cache.left.level, 85)
        XCTAssertFalse(cache.left.isStale)
        XCTAssertEqual(cache.lowestFreshLevel, 60)

        let second = try XCTUnwrap(BatteryState.parse(
            VivoFrame.parseGATT([0x00, 0x1B, 0x82, 0x07, 0x00, 0xFF, 0x5E, 0xFF, 0x00])!
        ))
        cache.update(second)
        XCTAssertEqual(cache.left.level, 85)   // 保留旧读数
        XCTAssertTrue(cache.left.isStale)      // 但置灰
        XCTAssertEqual(cache.lowestFreshLevel, 94)

        cache.markAllStale()
        XCTAssertNil(cache.lowestFreshLevel)
        cache.reset()
        XCTAssertNil(cache.left.level)
    }

    func testPhoneTimeReplyMatchesOfficialCapture() {
        // 上游真机逐字节比对的官方 App 应答：001b0509141a08060b0c1d
        // = 2026-08-06 11:12:29（东八区）
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let date = calendar.date(from: DateComponents(
            year: 2026, month: 8, day: 6, hour: 11, minute: 12, second: 29
        ))!
        let bytes = VivoTimeSync.encodePhoneTimeReply(at: date, timeZone: calendar.timeZone)
        XCTAssertEqual(bytes, [0x00, 0x1B, 0x05, 0x09, 0x14, 0x1A, 0x08, 0x06, 0x0B, 0x0C, 0x1D])
    }

    func testFastPairAdvertisement() throws {
        let bytes: [UInt8] = [0x37, 0x08, 0x08, 0x01, 0xAA, 0xBB, 0xCC, 0x11, 0x22, 0x33]
        let identity = try XCTUnwrap(VivoFastPairAdvertisement.parse(bytes))
        XCTAssertEqual(identity.uuid, 0x0837)
        XCTAssertEqual(identity.protocolVersion, 1)
        XCTAssertEqual(identity.macAddress, "AA:BB:CC:11:22:33")
        XCTAssertNil(VivoFastPairAdvertisement.parse([0x11, 0x22, 0x08, 0x01]))
    }

    func testTelemetryCrossCheck() throws {
        let json = "{\"eventId\":\"x\",\"C\":\"85_94\",\"V\":\"2.11.1_2.11.1\"}"
        let frame = VivoFrame(vendor: 0x001B, command: 0x8224, payload: Array(json.utf8))
        let pair = try XCTUnwrap(VivoTelemetry.crossCheckLevels(from: frame))
        XCTAssertEqual(pair.left, 85)
        XCTAssertEqual(pair.right, 94)
    }
}
