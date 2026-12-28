#!/usr/bin/env python3
"""Windows 上可运行的协议回归校验（与 Sources/VivoPodsKit/VivoProtocol.swift 逻辑一一对应）。

用途：在没有 Mac / iPhone 的阶段，先验证帧编解码、电量解析、置灰缓存、时间同步应答、
FastPair 广播解析是否正确。真机抓包后，把新样本加进 SAMPLES 即可继续回归。

运行：python tools/vivo_protocol_check.py
"""

from __future__ import annotations

import json
import unittest
from dataclasses import dataclass, field

VENDOR_GAIA = 0x000A
VENDOR_VIVO = 0x001B

CMD_HANDSHAKE = 0x0300
CMD_HANDSHAKE_REPORT = 0x8300
CMD_QUERY_BATTERY = 0x0207
CMD_REPORT_BATTERY = 0x8207
CMD_REPLY_PHONE_TIME = 0x0509
CMD_REQUEST_PHONE_TIME = 0x8509
CMD_REPORT_TRACKING = 0x8224

SERVICE_UUID = "00001100-D102-11E1-9B23-00025B00A5A5"
WRITE_UUID = "00001101-D102-11E1-9B23-00025B00A5A5"
NOTIFY_UUID = "00001102-D102-11E1-9B23-00025B00A5A5"

HANDSHAKE_BYTES = bytes([0x00, 0x0A, 0x03, 0x00])
QUERY_BATTERY_BYTES = bytes([0x00, 0x1B, 0x02, 0x07])


@dataclass(frozen=True)
class Frame:
    vendor: int
    command: int
    payload: bytes = b""

    def encode_gatt(self) -> bytes:
        return self.vendor.to_bytes(2, "big") + self.command.to_bytes(2, "big") + self.payload

    @classmethod
    def parse_gatt(cls, data: bytes) -> "Frame | None":
        if len(data) < 4:
            return None
        return cls(
            vendor=int.from_bytes(data[0:2], "big"),
            command=int.from_bytes(data[2:4], "big"),
            payload=data[4:],
        )

    @property
    def is_report(self) -> bool:
        return (self.command & 0x8000) != 0


@dataclass
class Reading:
    level: int | None = None
    is_charging: bool = False
    is_stale: bool = True


@dataclass
class BatteryState:
    status: int
    left: Reading
    right: Reading
    case_box: Reading

    @classmethod
    def parse(cls, frame: Frame | None) -> "BatteryState | None":
        if frame is None or frame.vendor != VENDOR_VIVO or frame.command != CMD_REPORT_BATTERY:
            return None
        p = frame.payload
        if len(p) < 5:
            return None
        flags = p[4]
        return cls(
            status=p[0],
            left=Reading(valid_level(p[1]), (flags & 0x01) != 0, valid_level(p[1]) is None),
            right=Reading(valid_level(p[2]), (flags & 0x02) != 0, valid_level(p[2]) is None),
            case_box=Reading(valid_level(p[3]), (flags & 0x04) != 0, valid_level(p[3]) is None),
        )


@dataclass
class BatteryCache:
    left: Reading = field(default_factory=Reading)
    right: Reading = field(default_factory=Reading)
    case_box: Reading = field(default_factory=Reading)

    def update(self, state: BatteryState) -> None:
        for incoming, slot_name in ((state.left, "left"), (state.right, "right"), (state.case_box, "case_box")):
            slot: Reading = getattr(self, slot_name)
            if incoming.level is not None:
                setattr(self, slot_name, Reading(incoming.level, incoming.is_charging, False))
            else:
                slot.is_stale = True

    def mark_all_stale(self) -> None:
        for r in (self.left, self.right, self.case_box):
            r.is_stale = True

    def reset(self) -> None:
        self.left = Reading()
        self.right = Reading()
        self.case_box = Reading()

    @property
    def lowest_fresh_level(self) -> int | None:
        values = [r.level for r in (self.left, self.right, self.case_box) if not r.is_stale and r.level is not None]
        return min(values) if values else None


def valid_level(byte: int) -> int | None:
    return byte if byte <= 100 else None


def encode_phone_time_reply(year: int, month: int, day: int, hour: int, minute: int, second: int) -> bytes:
    """7 字节纯二进制，不是 BCD：世纪 = year // 100，年 = year % 100"""
    payload = bytes([year // 100, year % 100, month, day, hour, minute, second])
    return Frame(VENDOR_VIVO, CMD_REPLY_PHONE_TIME, payload).encode_gatt()


def parse_fast_pair(data: bytes):
    if len(data) < 4:
        return None
    uuid = int.from_bytes(data[0:2], "little")
    if uuid not in (0x0837, 0x8486) or data[2] != 0x08:
        return None
    version = data[3]
    if version not in (0x01, 0x02):
        return None
    model_id = None
    if len(data) > 15:
        marker = data[15]
        if version == 0x02 and marker == 0xFF and len(data) > 19:
            model_id = int.from_bytes(data[18:20], "little")
        else:
            model_id = marker
    mac = ":".join(f"{b:02X}" for b in data[4:10]) if len(data) >= 10 else None
    return {"uuid": uuid, "ble_type": data[2], "version": version, "model_id": model_id, "mac": mac}


def telemetry_cross_check(frame: Frame | None):
    if frame is None or frame.vendor != VENDOR_VIVO or frame.command != CMD_REPORT_TRACKING:
        return None
    text = frame.payload.decode("utf-8", errors="replace")
    marker = '"C":"'
    if marker not in text:
        return None
    chunk = text.split(marker, 1)[1].split('"', 1)[0]
    parts = chunk.split("_")
    if len(parts) != 2 or not all(p.isdigit() for p in parts):
        return None
    left, right = int(parts[0]), int(parts[1])
    if not (0 <= left <= 100 and 0 <= right <= 100):
        return None
    return (left, right)


class ProtocolChecks(unittest.TestCase):
    def test_handshake_and_query_bytes(self):
        self.assertEqual(HANDSHAKE_BYTES, bytes.fromhex("00 0A 03 00"))
        self.assertEqual(QUERY_BATTERY_BYTES, bytes.fromhex("00 1B 02 07"))
        self.assertEqual(Frame(VENDOR_VIVO, CMD_QUERY_BATTERY).encode_gatt(), QUERY_BATTERY_BYTES)

    def test_real_battery_report(self):
        # 真机抓包样本：00 1B 82 07 00 55 5E FF 00
        frame = Frame.parse_gatt(bytes.fromhex("00 1B 82 07 00 55 5E FF 00"))
        self.assertTrue(frame.is_report)
        state = BatteryState.parse(frame)
        self.assertEqual((state.left.level, state.right.level, state.case_box.level), (85, 94, None))
        self.assertTrue(state.case_box.is_stale)
        self.assertFalse(state.left.is_charging)

    def test_charging_flags(self):
        frame = Frame.parse_gatt(bytes.fromhex("00 1B 82 07 00 55 5E 3C 07"))
        state = BatteryState.parse(frame)
        self.assertEqual(state.case_box.level, 60)
        self.assertTrue(all((state.left.is_charging, state.right.is_charging, state.case_box.is_charging)))

    def test_cache_stale_policy(self):
        cache = BatteryCache()
        cache.update(BatteryState.parse(Frame.parse_gatt(bytes.fromhex("00 1B 82 07 00 55 5E 3C 01"))))
        self.assertEqual(cache.left.level, 85)
        self.assertEqual(cache.lowest_fresh_level, 60)
        cache.update(BatteryState.parse(Frame.parse_gatt(bytes.fromhex("00 1B 82 07 00 FF 5E FF 00"))))
        self.assertEqual(cache.left.level, 85)
        self.assertTrue(cache.left.is_stale)
        self.assertEqual(cache.lowest_fresh_level, 94)
        cache.mark_all_stale()
        self.assertIsNone(cache.lowest_fresh_level)

    def test_phone_time_reply_matches_official_capture(self):
        # 官方 App 实际发送：001b0509141a08060b0c1d（2026-08-06 11:12:29）
        self.assertEqual(
            encode_phone_time_reply(2026, 8, 6, 11, 12, 29).hex(" ").upper(),
            "00 1B 05 09 14 1A 08 06 0B 0C 1D",
        )

    def test_fast_pair(self):
        info = parse_fast_pair(bytes.fromhex("37 08 08 01 AA BB CC 11 22 33"))
        self.assertEqual(info["uuid"], 0x0837)
        self.assertEqual(info["mac"], "AA:BB:CC:11:22:33")
        self.assertEqual(info["version"], 1)

    def test_telemetry_cross_check(self):
        # 真机埋点 payload 是紧凑 JSON（无多余空格）
        payload = json.dumps({"eventId": "x", "C": "85_94", "V": "2.11.1_2.11.1"},
                             separators=(",", ":")).encode()
        self.assertEqual(telemetry_cross_check(Frame(VENDOR_VIVO, CMD_REPORT_TRACKING, payload)), (85, 94))


if __name__ == "__main__":
    unittest.main(verbosity=2)
