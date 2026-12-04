#!/usr/bin/env python3
"""Encode and decode PixelToy v1 2-FSK Wi-Fi provisioning audio."""

import argparse
import math
import struct
import wave
from pathlib import Path

SAMPLE_RATE = 16000
BIT_SECONDS = 0.020
WINDOW_SECONDS = 0.005
ZERO_HZ = 1200.0
ONE_HZ = 2200.0
PREAMBLE = bytes((0xAA, 0xAA, 0xAA, 0xAA, 0xDD, 0xAA))
SYNC = int.from_bytes(PREAMBLE, "big")
SYNC_BITS = len(PREAMBLE) * 8
MAX_PACKET = 104


def crc16(data: bytes) -> int:
    value = 0xFFFF
    for byte in data:
        value ^= byte << 8
        for _ in range(8):
            value = ((value << 1) ^ 0x1021) & 0xFFFF if value & 0x8000 else (value << 1) & 0xFFFF
    return value


def encode_packet(ssid: str, password: str) -> bytes:
    ssid_bytes = ssid.encode("utf-8")
    password_bytes = password.encode("utf-8")
    if not 1 <= len(ssid_bytes) <= 32:
        raise ValueError("SSID must be 1-32 UTF-8 bytes")
    if len(password_bytes) and not 8 <= len(password_bytes) <= 63:
        raise ValueError("password must be empty or 8-63 UTF-8 bytes")
    payload = bytes((len(ssid_bytes),)) + ssid_bytes + bytes((len(password_bytes),)) + password_bytes
    packet = b"PX\x01" + len(payload).to_bytes(2, "big") + payload
    return packet + crc16(packet).to_bytes(2, "big")


def decode_packet(packet: bytes) -> tuple[str, str]:
    if len(packet) < 9 or packet[:3] != b"PX\x01":
        raise ValueError("invalid magic or version")
    if int.from_bytes(packet[3:5], "big") + 7 != len(packet):
        raise ValueError("invalid packet length")
    if crc16(packet[:-2]) != int.from_bytes(packet[-2:], "big"):
        raise ValueError("CRC mismatch")
    ssid_length = packet[5]
    password_offset = 6 + ssid_length
    if not 1 <= ssid_length <= 32 or password_offset >= len(packet) - 2:
        raise ValueError("invalid SSID length")
    password_length = packet[password_offset]
    if password_length and not 8 <= password_length <= 63:
        raise ValueError("invalid password length")
    if password_offset + 1 + password_length != len(packet) - 2:
        raise ValueError("invalid password boundary")
    return (packet[6:password_offset].decode("utf-8"),
            packet[password_offset + 1:-2].decode("utf-8"))


def bytes_to_bits(data: bytes) -> list[int]:
    return [(byte >> shift) & 1 for byte in data for shift in range(7, -1, -1)]


def encode_samples(packet: bytes, amplitude: float = 0.35) -> list[int]:
    frame = bytes_to_bits(PREAMBLE + packet)
    bits = frame + [0] * 15 + frame
    samples_per_bit = round(SAMPLE_RATE * BIT_SECONDS)
    phase = 0.0
    output = []
    for bit in bits:
        frequency = ONE_HZ if bit else ZERO_HZ
        step = 2.0 * math.pi * frequency / SAMPLE_RATE
        for _ in range(samples_per_bit):
            output.append(round(math.sin(phase) * amplitude * 32767))
            phase = (phase + step) % (2.0 * math.pi)
    return output


def write_wav(path: Path, packet: bytes) -> None:
    samples = encode_samples(packet)
    with wave.open(str(path), "wb") as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(SAMPLE_RATE)
        output.writeframes(struct.pack(f"<{len(samples)}h", *samples))


def write_pcm(path: Path, packet: bytes) -> None:
    samples = encode_samples(packet)
    path.write_bytes(struct.pack(f"<{len(samples)}h", *samples))


def read_wav(path: Path) -> list[int]:
    with wave.open(str(path), "rb") as source:
        if source.getframerate() != SAMPLE_RATE or source.getsampwidth() != 2:
            raise ValueError("WAV must be 16-bit PCM at 16000 Hz")
        channels = source.getnchannels()
        raw = source.readframes(source.getnframes())
    values = struct.unpack(f"<{len(raw) // 2}h", raw)
    if channels == 1:
        return list(values)
    return [values[index] for index in range(0, len(values), channels)]


def read_pcm(path: Path) -> list[int]:
    raw = path.read_bytes()
    if len(raw) % 2:
        raise ValueError("raw PCM length must be a multiple of 2 bytes")
    return list(struct.unpack(f"<{len(raw) // 2}h", raw))


def is_raw_pcm(path: Path) -> bool:
    return path.suffix.lower() in (".pcm", ".raw")


def goertzel(samples: list[int], frequency: float) -> float:
    coefficient = 2.0 * math.cos(2.0 * math.pi * frequency / SAMPLE_RATE)
    previous = previous2 = 0.0
    for sample in samples:
        current = sample + coefficient * previous - previous2
        previous2, previous = previous, current
    return previous2 * previous2 + previous * previous - coefficient * previous * previous2


class BitParser:
    def __init__(self) -> None:
        self.sync = 0
        self.packet = bytearray()
        self.current = 0
        self.bit_count = 0
        self.expected = 0
        self.receiving = False

    def reset_packet(self) -> None:
        self.packet.clear()
        self.current = self.bit_count = self.expected = 0
        self.receiving = False

    def feed(self, bit: int):
        if not self.receiving:
            self.sync = ((self.sync << 1) | bit) & ((1 << SYNC_BITS) - 1)
            if self.sync == SYNC:
                self.reset_packet()
                self.receiving = True
            return None
        self.current = (self.current << 1) | bit
        self.bit_count += 1
        if self.bit_count != 8:
            return None
        self.packet.append(self.current)
        self.current = self.bit_count = 0
        if len(self.packet) == 5:
            self.expected = int.from_bytes(self.packet[3:5], "big") + 7
            if not 9 <= self.expected <= MAX_PACKET:
                self.reset_packet()
                return None
        if not self.expected or len(self.packet) != self.expected:
            return None
        packet = bytes(self.packet)
        self.reset_packet()
        try:
            return decode_packet(packet)
        except (ValueError, UnicodeDecodeError):
            return None


def decode_samples(samples: list[int]) -> list[tuple[str, str]]:
    window_size = round(SAMPLE_RATE * WINDOW_SECONDS)
    parsers = [BitParser() for _ in range(round(BIT_SECONDS / WINDOW_SECONDS))]
    found = []
    for index, offset in enumerate(range(0, len(samples) - window_size + 1, window_size)):
        window = samples[offset:offset + window_size]
        bit = int(goertzel(window, ONE_HZ) > goertzel(window, ZERO_HZ))
        result = parsers[index % len(parsers)].feed(bit)
        if result is not None and result not in found:
            found.append(result)
    return found


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    encode = commands.add_parser("encode")
    encode.add_argument("--ssid", required=True)
    encode.add_argument("--password", default="")
    encode.add_argument("--output", required=True, type=Path)
    decode = commands.add_parser("decode")
    decode.add_argument("input", type=Path)
    args = parser.parse_args()
    if args.command == "encode":
        packet = encode_packet(args.ssid, args.password)
        (write_pcm if is_raw_pcm(args.output) else write_wav)(args.output, packet)
        print(f"wrote {args.output} packet={packet.hex()}")
    else:
        samples = read_pcm(args.input) if is_raw_pcm(args.input) else read_wav(args.input)
        results = decode_samples(samples)
        if not results:
            raise SystemExit("no valid provisioning packet found")
        for ssid, password in results:
            print(f"ssid={ssid!r} password_length={len(password.encode('utf-8'))}")


if __name__ == "__main__":
    main()
