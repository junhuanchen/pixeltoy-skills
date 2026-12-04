#!/usr/bin/env python3
"""Control a PixelToy device and display its broadcast RGB565 video stream."""

import argparse
import json
from pathlib import Path
import queue
import re
import socket
import struct
import threading
import time
import tkinter as tk
import zlib


PLAYER_0_BUTTON_BITS = {
    "left": 0,
    "right": 1,
    "up": 2,
    "down": 3,
    "z": 4,
    "c": 4,
    "n": 4,
    "x": 5,
    "v": 5,
    "m": 5,
}
PLAYER_1_BUTTON_BITS = {
    "a": 0,
    "d": 1,
    "w": 2,
    "s": 3,
    "f": 4,
    "g": 5,
}
VIDEO_HEADER = struct.Struct("!4sIHHHHH")
AUDIO_HEADER = struct.Struct("<4sIHH")
UPLOAD_ACK = struct.Struct("!4sBI")
EXTENDED_INPUT = struct.Struct("!4shhhhbbBB")
STATUS_PACKET = struct.Struct("!4sBII")
STATUS_RUNNING = 1
P8_PNG_SIZE = (160, 205)
P8_CART_DATA_SIZE = 0x8020
P8_CODE_OFFSET = 0x4300
P8_CODE_END = 0x8000
LEGACY_LITERALS = b"^\n 0123456789abcdefghijklmnopqrstuvwxyz!#%(){}[]<>+=/*:;.,~_"


def button_bit(key, player=0):
    mapping = PLAYER_1_BUTTON_BITS if player == 1 else PLAYER_0_BUTTON_BITS
    return mapping.get(key.lower())


def input_packet(state, player=0):
    state &= 0x3F
    return b"P8I2" + bytes((player, state, (~state) & 0xFF))


def extended_input_packet(x, y, dx=0, dy=0, wheel=0, buttons=0, character=0):
    flags = 1 if character else 0
    return EXTENDED_INPUT.pack(
        b"P8X1", int(x), int(y), int(dx), int(dy),
        max(-128, min(127, int(wheel))), buttons & 0x07,
        character & 0xFF, flags)


def video_registration_packet():
    return b"P8V0"


def parse_status_packet(packet):
    if len(packet) != STATUS_PACKET.size:
        return None
    magic, state, cart_crc32, frame_count = STATUS_PACKET.unpack(packet)
    if magic != b"P8S1":
        return None
    return {"state": state, "cart_crc32": cart_crc32,
            "frame_count": frame_count}


def parse_perf_report(report):
    if not report or not report.startswith("PERF "):
        return {}
    metrics = {}
    patterns = {
        "fps": r"\bfps=([0-9.]+)",
        "cpu_percent": r"\bcpu=([0-9.]+)%",
        "headroom_us": r"\bheadroom=([-0-9.]+)us",
        "lcd_drop": r"\blcd_drop=(\d+)",
        "stack_free_bytes": r"\bstack_free=(\d+)B",
        "internal_free_bytes": r"\binternal=(\d+)B",
        "largest_internal_bytes": r"\blargest=(\d+)B",
        "min_internal_bytes": r"\bmin_internal=(\d+)B",
        "psram_free_bytes": r"\bpsram=(\d+)B",
    }
    for name, pattern in patterns.items():
        match = re.search(pattern, report)
        if match:
            metrics[name] = float(match.group(1)) if "." in match.group(1) \
                else int(match.group(1))
    draw = re.search(r"\bdraw=([0-9.]+)/(\d+)us", report)
    if draw:
        metrics["draw_avg_us"] = float(draw.group(1))
        metrics["draw_max_us"] = int(draw.group(2))
    return metrics


def discover_board(port, video_port, timeout=10.0):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    sock.bind(("", video_port))
    sock.settimeout(0.5)
    deadline = time.monotonic() + timeout
    next_query = 0.0
    try:
        while time.monotonic() < deadline:
            now = time.monotonic()
            if now >= next_query:
                sock.sendto(b"P8Q1", ("255.255.255.255", port))
                next_query = now + 0.5
            try:
                packet, source = sock.recvfrom(256)
            except socket.timeout:
                continue
            if packet == b"P8D1":
                return source[0]
    finally:
        sock.close()
    raise RuntimeError(
        "PixelToy discovery timed out; use --host with the board IP"
    )


def controller_destination(host, port, video_port):
    board_ip = host or discover_board(port, video_port)
    return board_ip, port


def wait_upload_ack(sock, packet, destination, retries=8,
                    expected_offset=None):
    for _ in range(retries):
        sock.sendto(packet, destination)
        while True:
            try:
                response, source = sock.recvfrom(64)
            except socket.timeout:
                break
            if source[0] != destination[0] or len(response) != UPLOAD_ACK.size:
                continue
            magic, status, next_offset = UPLOAD_ACK.unpack(response)
            if magic != b"P8UA":
                continue
            if status != 0 or expected_offset is None \
                    or next_offset == expected_offset:
                return status, next_offset
    raise RuntimeError("cart upload timed out waiting for ESP32 acknowledgement")


class PxaBitReader:
    def __init__(self, data, compressed_size):
        self.data = data
        self.limit = min(compressed_size, len(data))
        self.byte = 0
        self.bit = 1

    def get_bit(self):
        if self.byte >= self.limit:
            raise RuntimeError("truncated PXA code stream")
        value = 1 if self.data[self.byte] & self.bit else 0
        self.bit <<= 1
        if self.bit == 256:
            self.bit = 1
            self.byte += 1
        return value

    def get_value(self, bit_count):
        value = 0
        for index in range(bit_count):
            value |= self.get_bit() << index
        return value

    def get_chain(self, link_bits, max_bits):
        maximum = (1 << link_bits) - 1
        value = 0
        bits_read = 0
        link = maximum
        while link == maximum:
            link = self.get_value(link_bits)
            value += link
            bits_read += link_bits
            if bits_read >= max_bits:
                return value
        return value

    def get_number(self):
        bits = (3 - self.get_chain(1, 2)) * 5
        value = self.get_value(bits)
        return -1 if value == 0 and bits == 10 else value


def decompress_pxa(data):
    if len(data) < 8 or data[:4] != b"\0pxa":
        raise RuntimeError("invalid PXA code header")
    raw_size = int.from_bytes(data[4:6], "big")
    compressed_size = int.from_bytes(data[6:8], "big")
    if raw_size > 0xFFFF or compressed_size < 8 or compressed_size > len(data):
        raise RuntimeError("invalid PXA code sizes")

    reader = PxaBitReader(data, compressed_size)
    reader.byte = 8
    literals = list(range(256))
    output = bytearray()
    while reader.byte < compressed_size and len(output) < raw_size:
        if reader.get_bit() == 0:
            offset = reader.get_number() + 1
            if offset == 0:
                while len(output) < raw_size:
                    value = reader.get_value(8)
                    if value == 0:
                        break
                    output.append(value)
            else:
                length = reader.get_chain(3, 100000) + 3
                if offset > len(output) or len(output) + length > raw_size:
                    raise RuntimeError("invalid PXA back-reference")
                for _ in range(length):
                    output.append(output[-offset])
        else:
            position = 0
            extra_bits = 0
            while reader.get_bit() == 1:
                if extra_bits >= 16:
                    raise RuntimeError("invalid PXA literal category")
                position += 1 << (4 + extra_bits)
                extra_bits += 1
            position += reader.get_value(4 + extra_bits)
            if position >= len(literals):
                raise RuntimeError("invalid PXA literal index")
            value = literals.pop(position)
            literals.insert(0, value)
            output.append(value)

    if len(output) != raw_size:
        raise RuntimeError(
            f"PXA code length mismatch: expected {raw_size}, decoded {len(output)}"
        )
    return bytes(output).rstrip(b"\0")


def decompress_legacy(data):
    if len(data) < 8 or data[:4] != b":c:\0":
        raise RuntimeError("invalid legacy code header")
    raw_size = int.from_bytes(data[4:6], "big")
    stored_compressed_size = int.from_bytes(data[6:8], "big")
    compressed_size = len(data) if stored_compressed_size == 0 else stored_compressed_size
    if raw_size > 0xFFFF or compressed_size < 8 or compressed_size > len(data):
        raise RuntimeError("invalid legacy code sizes")

    source = 8
    output = bytearray()
    while len(output) < raw_size:
        if source >= compressed_size:
            raise RuntimeError("truncated legacy code stream")
        value = data[source]
        source += 1
        if value < 60:
            if value == 0:
                if source >= compressed_size:
                    raise RuntimeError("truncated legacy literal")
                output.append(data[source])
                source += 1
            else:
                output.append(LEGACY_LITERALS[value])
        else:
            if source >= compressed_size:
                raise RuntimeError("truncated legacy back-reference")
            next_value = data[source]
            source += 1
            offset = (value - 60) * 16 + next_value % 16
            length = next_value // 16 + 2
            if offset == 0 or offset > len(output) or len(output) + length > raw_size:
                raise RuntimeError("invalid legacy back-reference")
            for _ in range(length):
                output.append(output[-offset])

    future_suffixes = (
        b"if(_update60)_update=function()_update60()_update60()end",
        b"if(_update60)_update=function()_update60()_update_buttons()_update60()end",
    )
    for suffix in future_suffixes:
        if output.endswith(suffix):
            del output[-len(suffix):]
            break
    return bytes(output).rstrip(b"\0")


def extract_p8_png_bytes(image):
    if image.size != P8_PNG_SIZE:
        raise RuntimeError(
            f"P8.PNG must be 160x205 pixels, got {image.width}x{image.height}"
        )
    rgba = image.convert("RGBA").tobytes()
    cart = bytes(
        (rgba[index + 2] & 3)
        | ((rgba[index + 1] & 3) << 2)
        | ((rgba[index] & 3) << 4)
        | ((rgba[index + 3] & 3) << 6)
        for index in range(0, len(rgba), 4)
    )
    if len(cart) != P8_CART_DATA_SIZE:
        raise RuntimeError("P8.PNG did not contain a complete cart payload")
    return cart


def decode_p8_png_code(cart):
    code = cart[P8_CODE_OFFSET:P8_CODE_END]
    if code.startswith(b"\0pxa"):
        return decompress_pxa(code)
    if code.startswith(b":c:\0"):
        return decompress_legacy(code)
    return code.split(b"\0", 1)[0]


def p8_png_to_text(image):
    cart = extract_p8_png_bytes(image)
    code = decode_p8_png_code(cart)
    if not code:
        raise RuntimeError("P8.PNG contains no Lua code")

    version = cart[0x8000]
    lines = [
        b"pico-8 cartridge // http://www.pico-8.com",
        f"version {version}".encode("ascii"),
        b"__lua__",
        code,
        b"__gfx__",
    ]
    gfx = cart[0x0000:0x2000]
    for row in range(128):
        packed = gfx[row * 64:(row + 1) * 64]
        lines.append("".join(f"{value & 15:x}{value >> 4:x}" for value in packed).encode())

    lines.append(b"__gff__")
    flags = cart[0x3000:0x3100]
    for row in range(2):
        lines.append(flags[row * 128:(row + 1) * 128].hex().encode())

    lines.append(b"__map__")
    map_data = cart[0x2000:0x3000]
    for row in range(32):
        lines.append(map_data[row * 128:(row + 1) * 128].hex().encode())

    lines.append(b"__sfx__")
    for index in range(64):
        entry = cart[0x3200 + index * 68:0x3200 + (index + 1) * 68]
        encoded = bytearray(entry[64:68].hex().encode())
        for note in range(32):
            value = entry[note * 2] | (entry[note * 2 + 1] << 8)
            pitch = value & 0x3F
            waveform = ((value >> 6) & 7) | ((value >> 12) & 8)
            volume = (value >> 9) & 7
            effect = (value >> 12) & 7
            encoded.extend(f"{pitch:02x}{waveform:x}{volume:x}{effect:x}".encode())
        lines.append(bytes(encoded))

    lines.append(b"__music__")
    for index in range(64):
        channels = cart[0x3100 + index * 4:0x3100 + (index + 1) * 4]
        flags = sum(((value >> 7) & 1) << channel
                    for channel, value in enumerate(channels))
        lines.append(
            f"{flags:02x} ".encode() +
            bytes(value & 0x7F for value in channels).hex().encode())
    return b"\n".join(lines) + b"\n"


def p8_text_rom(data):
    rom = bytearray(0x4300)
    sections = {}
    current = None
    for raw_line in data.splitlines():
        if raw_line.startswith(b"__") and raw_line.endswith(b"__"):
            current = raw_line[2:-2].decode("ascii", errors="ignore")
            sections.setdefault(current, [])
        elif current is not None:
            sections[current].append(raw_line.strip())

    for row, line in enumerate(sections.get("gfx", [])[:128]):
        if len(line) < 128:
            continue
        for column in range(64):
            low = int(chr(line[column * 2]), 16)
            high = int(chr(line[column * 2 + 1]), 16)
            rom[row * 64 + column] = low | (high << 4)

    for row, line in enumerate(sections.get("map", [])[:32]):
        if len(line) >= 256:
            rom[0x2000 + row * 128:0x2000 + (row + 1) * 128] = bytes.fromhex(
                line[:256].decode("ascii"))

    flags = b"".join(sections.get("gff", []))
    if len(flags) >= 512:
        rom[0x3000:0x3100] = bytes.fromhex(flags[:512].decode("ascii"))

    for index, line in enumerate(sections.get("music", [])[:64]):
        if len(line) != 11 or line[2:3] != b" ":
            continue
        flags = int(line[:2], 16)
        for channel in range(4):
            value = int(line[3 + channel * 2:5 + channel * 2], 16) & 0x7F
            rom[0x3100 + index * 4 + channel] = value | (((flags >> channel) & 1) << 7)

    for index, line in enumerate(sections.get("sfx", [])[:64]):
        if len(line) != 168:
            continue
        base = 0x3200 + index * 68
        rom[base + 64:base + 68] = bytes.fromhex(line[:8].decode("ascii"))
        for note in range(32):
            encoded = line[8 + note * 5:13 + note * 5]
            pitch = int(encoded[:2], 16) & 0x3F
            waveform = int(encoded[2:3], 16) & 0x0F
            volume = int(encoded[3:4], 16) & 7
            effect = int(encoded[4:5], 16) & 7
            value = (pitch | ((waveform & 7) << 6) | (volume << 9) |
                     (effect << 12) | ((waveform & 8) << 12))
            rom[base + note * 2:base + note * 2 + 2] = value.to_bytes(2, "little")
    return bytes(rom)


ROM_REGIONS = {
    "gfx": (0x0000, 0x2000),
    "map": (0x2000, 0x3000),
    "gff": (0x3000, 0x3100),
    "music": (0x3100, 0x3200),
    "sfx": (0x3200, 0x4300),
}


def read_cart_rom(path):
    cart_path = Path(path)
    if cart_path.name.lower().endswith(".p8.png"):
        try:
            from PIL import Image
        except ImportError as exc:
            raise RuntimeError("ROM comparison requires Pillow") from exc
        with Image.open(cart_path) as image:
            return extract_p8_png_bytes(image)[:0x4300]
    if cart_path.suffix.lower() == ".p8":
        return p8_text_rom(cart_path.read_bytes())
    raise RuntimeError("ROM comparison requires .p8 or .p8.png files")


def compare_cart_rom(left_path, right_path):
    left = read_cart_rom(left_path)
    right = read_cart_rom(right_path)
    differences = []
    for name, (begin, end) in ROM_REGIONS.items():
        left_crc = zlib.crc32(left[begin:end]) & 0xFFFFFFFF
        right_crc = zlib.crc32(right[begin:end]) & 0xFFFFFFFF
        print(f"{name:5s}: {left_crc:08x} {right_crc:08x} "
              f"{'OK' if left_crc == right_crc else 'DIFF'}")
        if left_crc != right_crc:
            differences.append(name)
    return differences


def read_cart_for_upload(path):
    cart_path = Path(path)
    if cart_path.name.lower().endswith(".p8.png"):
        try:
            from PIL import Image
        except ImportError as exc:
            raise RuntimeError(
                ".p8.png upload requires Pillow: python -m pip install Pillow"
            ) from exc
        try:
            with Image.open(cart_path) as image:
                data = p8_png_to_text(image)
        except RuntimeError:
            raise
        except (OSError, ValueError) as exc:
            raise RuntimeError(f"cannot decode P8.PNG: {exc}") from exc
    elif cart_path.suffix.lower() == ".p8":
        data = cart_path.read_bytes()
    else:
        raise RuntimeError("external cart must be a .p8 or .p8.png file")

    if not data or len(data) > 0x3F000:
        raise RuntimeError("cart is empty or exceeds the 258048-byte upload limit")
    if b"__lua__" not in data:
        raise RuntimeError("cart does not contain a __lua__ section")
    return data


def upload_cart(path, host, port, video_port, library=False):
    cart_path = Path(path)
    data = read_cart_for_upload(cart_path)

    board_ip = host or discover_board(port, video_port)
    destination = (board_ip, port)
    destination_name = cart_path.name
    if library and destination_name.lower().endswith(".p8.png"):
        destination_name = destination_name[:-4]
    name = destination_name.encode("utf-8")
    if len(name) > 47:
        name = name[:47].decode("utf-8", errors="ignore").encode("utf-8")
    crc32 = zlib.crc32(data) & 0xFFFFFFFF
    begin_magic, data_magic, commit_magic = (
        (b"P8LB", b"P8LD", b"P8LC") if library
        else (b"P8UB", b"P8UD", b"P8UC"))
    begin = struct.pack("!4sIIH", begin_magic, len(data), crc32, len(name)) + name
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(0.75)
    try:
        print(f"Uploading {cart_path.name} ({len(data)} bytes) to {board_ip}:{port}")
        status, next_offset = wait_upload_ack(
            sock, begin, destination, expected_offset=0)
        if status != 0:
            raise RuntimeError(f"ESP32 rejected upload begin, status={status}")

        offset = next_offset
        while offset < len(data):
            payload = data[offset:offset + 1024]
            packet = struct.pack("!4sI", data_magic, offset) + payload
            expected_offset = offset + len(payload)
            status, acknowledged = wait_upload_ack(
                sock, packet, destination, expected_offset=expected_offset)
            if status != 0:
                raise RuntimeError(
                    f"ESP32 rejected upload data at {offset}, status={status}, "
                    f"next={acknowledged}"
                )
            if acknowledged <= offset or acknowledged > len(data):
                raise RuntimeError(f"invalid upload acknowledgement {acknowledged}")
            offset = acknowledged
            print(f"\rUploaded {offset}/{len(data)} bytes", end="", flush=True)

        status, _ = wait_upload_ack(
            sock, commit_magic, destination, expected_offset=0)
        if status != 0:
            raise RuntimeError(f"ESP32 failed to commit upload, status={status}")
        if library:
            print("\nUpload committed to ROM library; current game keeps running")
        else:
            print("\nUpload committed; ESP32 is rebooting")
    finally:
        sock.close()
    return board_ip


def fs_exchange(sock, packet, destination, magic, retries=8):
    for _ in range(retries):
        sock.sendto(packet, destination)
        try:
            response, source = sock.recvfrom(1400)
        except socket.timeout:
            continue
        if source[0] == destination[0] and response.startswith(magic):
            return response
    raise RuntimeError("filesystem command timed out")


def fs_command(arguments, host, port, video_port):
    if not arguments:
        raise RuntimeError("FS requires LS, FORMAT, PUT or GET")
    command = arguments[0].upper()
    if command == "PUT":
        if len(arguments) != 2:
            raise RuntimeError("usage: --fs PUT GAME.P8[.PNG]")
        return upload_cart(arguments[1], host, port, video_port, library=True)
    board_ip = host or discover_board(port, video_port)
    destination = (board_ip, port)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(0.75)
    try:
        if command == "LS":
            if len(arguments) != 1:
                raise RuntimeError("usage: --fs LS")
            start = 0
            names = []
            while True:
                response = fs_exchange(
                    sock, struct.pack("!4sI", b"P8FL", start), destination, b"P8FS")
                if len(response) < 11 or response[4] != 0:
                    raise RuntimeError("ESP32 failed to list ROM files")
                next_start, length = struct.unpack("!IH", response[5:11])
                if len(response) != 11 + length:
                    raise RuntimeError("invalid LS response")
                if length == 0:
                    break
                names.extend(response[11:].decode("utf-8", errors="replace").splitlines())
                if next_start <= start:
                    raise RuntimeError("invalid LS pagination")
                start = next_start
            print("\n".join(names) if names else "<empty>")
            return names
        if command == "FORMAT":
            if len(arguments) != 1:
                raise RuntimeError("usage: --fs FORMAT")
            response = fs_exchange(sock, b"P8FF", destination, b"P8FS")
            if len(response) < 5 or response[4] != 0:
                raise RuntimeError("ESP32 failed to format ROM filesystem")
            print("ROM filesystem formatted")
            return board_ip
        if command == "GET":
            if len(arguments) not in (2, 3):
                raise RuntimeError("usage: --fs GET REMOTE.P8 [LOCAL.P8]")
            remote = arguments[1]
            remote_bytes = remote.encode("utf-8")
            if not remote_bytes or len(remote_bytes) >= 64:
                raise RuntimeError("remote filename must be 1..63 UTF-8 bytes")
            output = Path(arguments[2] if len(arguments) == 3 else Path(remote).name)
            data = bytearray()
            total = None
            while total is None or len(data) < total:
                request = struct.pack("!4sIH", b"P8FG", len(data), len(remote_bytes))
                response = fs_exchange(sock, request + remote_bytes,
                                       destination, b"P8FD")
                if len(response) < 13 or response[4] != 0:
                    status = response[4] if len(response) >= 5 else -1
                    raise RuntimeError(f"ESP32 failed to read {remote}, status={status}")
                response_total, offset = struct.unpack("!II", response[5:13])
                if offset != len(data) or (total is not None and response_total != total):
                    raise RuntimeError("invalid GET response offset or size")
                total = response_total
                chunk = response[13:]
                if not chunk and len(data) < total:
                    raise RuntimeError("GET returned an empty chunk")
                data.extend(chunk)
            output.write_bytes(data)
            print(f"Downloaded {remote} -> {output} ({len(data)} bytes)")
            return output
        raise RuntimeError("FS command must be LS, FORMAT, PUT or GET")
    finally:
        sock.close()


def request_rom_menu(host, port, video_port):
    board_ip = host or discover_board(port, video_port)
    destination = (board_ip, port)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(0.75)
    try:
        response = fs_exchange(sock, b"P8BM", destination, b"P8BA")
        if len(response) != 5 or response[4] != 0:
            raise RuntimeError("ESP32 rejected ROM menu request")
        print("ROM menu accepted; ESP32 is rebooting into the built-in menu")
    finally:
        sock.close()
    return board_ip


def find_game_carts(directory, recursive=False):
    root = Path(directory)
    if not root.is_dir():
        raise RuntimeError(f"game directory does not exist: {root}")
    iterator = root.rglob("*") if recursive else root.iterdir()
    carts = [path for path in iterator
             if path.is_file() and path.name.lower().endswith((".p8", ".p8.png"))]
    return sorted(carts, key=lambda path: str(path.relative_to(root)).casefold())


def wait_for_cycle_result(host, port, video_port, reconnect_timeout, runtime,
                          expected_crc32, allow_ip_change=False):
    destination = ("255.255.255.255" if allow_ip_change else host, port)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    sock.bind(("", video_port))
    sock.settimeout(0.25)
    started = time.monotonic()
    reconnect_deadline = started + reconnect_timeout
    online_at = None
    next_registration = 0.0
    frames = 0
    current_id = None
    chunks = []
    received = 0
    status_frames = 0
    perf_report = None
    try:
        while True:
            now = time.monotonic()
            if now >= next_registration:
                sock.sendto(b"P8Q1", destination)
                sock.sendto(video_registration_packet(), destination)
                sock.sendto(b"P8PQ", destination)
                next_registration = now + 0.5
            if online_at is None and now >= reconnect_deadline:
                return {
                    "result": "RECONNECT_TIMEOUT", "reconnect_seconds": None,
                    "runtime_seconds": 0.0, "video_frames": 0, "host": host,
                }
            if online_at is not None and now >= online_at + runtime:
                return {
                    "result": "PASS" if status_frames else "STATUS_MISMATCH",
                    "reconnect_seconds": online_at - started,
                    "runtime_seconds": now - online_at,
                    "video_frames": frames, "status_frames": status_frames,
                    "perf_report": perf_report,
                    "perf_metrics": parse_perf_report(perf_report),
                    "host": host,
                }
            try:
                packet, source = sock.recvfrom(2048)
            except socket.timeout:
                continue
            if not allow_ip_change and source[0] != host:
                continue
            if packet == b"P8D1":
                host = source[0]
                continue
            if packet.startswith(b"P8PT"):
                if len(packet) >= 7:
                    status = packet[4]
                    report_length = struct.unpack("!H", packet[5:7])[0]
                    if status == 0 and len(packet) == 7 + report_length:
                        perf_report = packet[7:].decode(
                            "utf-8", errors="replace")
                continue
            status = parse_status_packet(packet)
            if status is not None:
                if (status["state"] == STATUS_RUNNING and
                        status["cart_crc32"] == expected_crc32):
                    if online_at is None:
                        host = source[0]
                        online_at = time.monotonic()
                    status_frames = max(status_frames, status["frame_count"])
                continue
            if len(packet) < VIDEO_HEADER.size:
                continue
            magic, frame_id, chunk_index, chunk_count, payload_length, width, height = \
                VIDEO_HEADER.unpack_from(packet)
            payload = packet[VIDEO_HEADER.size:]
            if (magic != b"P8V1" or payload_length != len(payload) or
                    chunk_count == 0 or chunk_index >= chunk_count):
                continue
            if online_at is None:
                host = source[0]
                online_at = time.monotonic()
            if frame_id != current_id:
                current_id = frame_id
                chunks = [False] * chunk_count
                received = 0
            if chunk_count != len(chunks):
                continue
            if not chunks[chunk_index]:
                chunks[chunk_index] = True
                received += 1
            if received == chunk_count:
                frames += 1
                current_id = None
    finally:
        sock.close()


def append_cycle_log(path, record):
    if path is None:
        return
    with Path(path).open("a", encoding="utf-8") as output:
        output.write(json.dumps(record, ensure_ascii=False) + "\n")


def cycle_games(paths, host, port, video_port, runtime, cycle_count,
                reconnect_timeout, stop_on_error=False, log_path=None):
    auto_discovery = host is None
    board_ip = host or discover_board(port, video_port,
                                      timeout=reconnect_timeout)
    completed = []
    cycle = 0
    try:
        while cycle_count == 0 or cycle < cycle_count:
            cycle += 1
            cycle_label = str(cycle) if cycle_count == 0 else f"{cycle}/{cycle_count}"
            print(f"\n=== Game cycle {cycle_label} ===")
            for index, path in enumerate(paths, 1):
                print(f"\n[{index}/{len(paths)}] {path}")
                record = {
                    "cycle": cycle, "index": index, "game": str(path),
                    "result": "UPLOAD_FAIL", "video_frames": 0,
                }
                try:
                    expected_crc32 = zlib.crc32(
                        read_cart_for_upload(path)) & 0xFFFFFFFF
                    board_ip = upload_cart(path, board_ip, port, video_port)
                    result = wait_for_cycle_result(
                        board_ip, port, video_port, reconnect_timeout, runtime,
                        expected_crc32, auto_discovery)
                    board_ip = result.get("host", board_ip)
                    record.update(result)
                except (OSError, RuntimeError, ValueError) as exc:
                    record["error"] = str(exc)
                completed.append(record)
                append_cycle_log(log_path, record)
                reconnect = record.get("reconnect_seconds")
                reconnect_text = "-" if reconnect is None else f"{reconnect:.1f}s"
                print(f"Result: {record['result']} reconnect={reconnect_text} "
                      f"frames={record.get('video_frames', 0)}")
                if "error" in record:
                    print(f"Error: {record['error']}")
                if stop_on_error and record["result"] != "PASS":
                    return completed
    except KeyboardInterrupt:
        print("\nCycle test stopped by user")
    return completed


def describe_buttons(state):
    names = ("LEFT", "RIGHT", "UP", "DOWN", "A", "B")
    active = [name for bit, name in enumerate(names) if state & (1 << bit)]
    return "+".join(active) if active else "released"


def rgb565_to_ppm(frame, width, height):
    rgb = bytearray(width * height * 3)
    output = 0
    for offset in range(0, len(frame), 2):
        value = (frame[offset] << 8) | frame[offset + 1]
        red = (value >> 11) & 0x1F
        green = (value >> 5) & 0x3F
        blue = value & 0x1F
        rgb[output] = (red << 3) | (red >> 2)
        rgb[output + 1] = (green << 2) | (green >> 4)
        rgb[output + 2] = (blue << 3) | (blue >> 2)
        output += 3
    return f"P6\n{width} {height}\n255\n".encode("ascii") + rgb


def video_receiver(port, frames, discoveries, stop_event):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.bind(("", port))
    sock.settimeout(0.25)
    current_id = None
    chunks = []
    received = 0
    dimensions = (0, 0)
    try:
        while not stop_event.is_set():
            try:
                packet, source = sock.recvfrom(2048)
            except socket.timeout:
                continue
            if packet == b"P8D1":
                try:
                    discoveries.put_nowait(source[0])
                except queue.Full:
                    try:
                        discoveries.get_nowait()
                    except queue.Empty:
                        pass
                    discoveries.put_nowait(source[0])
                continue
            if len(packet) < VIDEO_HEADER.size:
                continue
            fields = VIDEO_HEADER.unpack_from(packet)
            magic, frame_id, chunk_index, chunk_count, payload_length, width, height = fields
            payload = packet[VIDEO_HEADER.size:]
            if (magic != b"P8V1" or payload_length != len(payload) or
                    chunk_count == 0 or chunk_index >= chunk_count):
                continue
            if frame_id != current_id:
                current_id = frame_id
                chunks = [None] * chunk_count
                received = 0
                dimensions = (width, height)
            if chunk_count != len(chunks) or dimensions != (width, height):
                continue
            if chunks[chunk_index] is None:
                chunks[chunk_index] = payload
                received += 1
            if received == chunk_count:
                frame = b"".join(chunks)
                if len(frame) == width * height * 2:
                    item = (frame, width, height, frame_id)
                    try:
                        frames.put_nowait(item)
                    except queue.Full:
                        try:
                            frames.get_nowait()
                        except queue.Empty:
                            pass
                        frames.put_nowait(item)
                current_id = None
    finally:
        sock.close()


def audio_receiver(port, stop_event):
    try:
        import sounddevice as sd
    except ImportError:
        print("UDP audio disabled: install sounddevice with 'python -m pip install sounddevice'")
        return

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.bind(("", port))
    sock.settimeout(0.25)
    stream = None
    sample_rate = None
    expected_sequence = None
    received = 0
    lost = 0
    stats_started = time.monotonic()
    print(f"Waiting for UDP PCM audio on port {port}...")
    try:
        while not stop_event.is_set():
            try:
                packet, _ = sock.recvfrom(2048)
            except socket.timeout:
                continue
            if len(packet) < AUDIO_HEADER.size:
                continue
            magic, sequence, rate, sample_count = AUDIO_HEADER.unpack_from(packet)
            payload = packet[AUDIO_HEADER.size:]
            if (magic != b"P8A1" or rate == 0 or sample_count == 0 or
                    len(payload) != sample_count * 2):
                continue
            if stream is None or sample_rate != rate:
                if stream is not None:
                    stream.close()
                stream = sd.RawOutputStream(
                    samplerate=rate, channels=1, dtype="int16",
                    blocksize=sample_count, latency="high")
                stream.start()
                sample_rate = rate
                expected_sequence = sequence
                print(f"UDP audio started: {rate} Hz, mono, signed 16-bit PCM")
            if expected_sequence is not None and sequence != expected_sequence:
                gap = (sequence - expected_sequence) & 0xFFFFFFFF
                if gap < 0x80000000:
                    lost += gap
            expected_sequence = (sequence + 1) & 0xFFFFFFFF
            stream.write(payload)
            received += 1
            now = time.monotonic()
            if now - stats_started >= 5.0:
                print(f"UDP audio: received={received} lost={lost} over {now - stats_started:.1f}s")
                received = 0
                lost = 0
                stats_started = now
    except sd.PortAudioError as exc:
        print(f"UDP audio playback stopped: {exc}")
    finally:
        if stream is not None:
            stream.close()
        sock.close()


def main():
    parser = argparse.ArgumentParser(description="PixelToy UDP controller and video viewer")
    parser.add_argument("--host", help="board address; omit for automatic discovery")
    parser.add_argument("--port", type=int, default=32123, help="controller destination port")
    parser.add_argument("--video-port", type=int, default=32124, help="video listening port")
    parser.add_argument("--audio-port", type=int, default=32125, help="PCM audio listening port")
    parser.add_argument("--rate", type=float, default=30.0, help="controller packets per second")
    parser.add_argument("--player", type=int, choices=range(8), default=0,
                        metavar="0-7", help="PICO-8 player number (default: 0)")
    parser.add_argument("--scale", type=int, default=4, help="integer video window scale")
    parser.add_argument("--no-video", action="store_true", help="run keyboard controller without Tk video")
    parser.add_argument("--no-audio", action="store_true", help="disable UDP PCM playback")
    parser.add_argument("--upload", metavar="GAME.P8[.PNG]", help="upload a .p8 or .p8.png cart and reboot the board")
    parser.add_argument("--upload-library", metavar="GAME.P8[.PNG]",
                        help="upload a cart to the ROM library without rebooting")
    parser.add_argument("--fs", nargs="+", metavar="ARG",
                        help="ROM filesystem command: LS, FORMAT, PUT file, or GET remote [local]")
    parser.add_argument("--menu", action="store_true",
                        help="reboot once into the built-in ROM menu")
    parser.add_argument("--compare-rom", nargs=2, metavar=("CART_A", "CART_B"),
                        help="compare normalized GFX/Map/GFF/Music/SFX regions")
    parser.add_argument("--cycle-games", metavar="DIR",
                        help="upload and test every .p8/.p8.png in a directory")
    parser.add_argument("--cycle-seconds", type=float, default=20.0,
                        help="seconds to observe each running game (default: 20)")
    parser.add_argument("--cycle-count", type=int, default=1,
                        help="number of complete cycles; 0 means infinite (default: 1)")
    parser.add_argument("--cycle-recursive", action="store_true",
                        help="include games in subdirectories")
    parser.add_argument("--cycle-reconnect-timeout", type=float, default=20.0,
                        help="seconds to wait for the board after reboot (default: 20)")
    parser.add_argument("--cycle-stop-on-error", action="store_true",
                        help="stop instead of continuing after the first failure")
    parser.add_argument("--cycle-log", metavar="FILE",
                        help="append one JSON result per game to FILE")
    args = parser.parse_args()

    if args.menu:
        try:
            request_rom_menu(args.host, args.port, args.video_port)
        except (OSError, RuntimeError) as exc:
            raise SystemExit(f"ROM menu request failed: {exc}") from exc
        return

    if args.fs:
        try:
            fs_command(args.fs, args.host, args.port, args.video_port)
        except (OSError, RuntimeError) as exc:
            raise SystemExit(f"Filesystem command failed: {exc}") from exc
        return

    if args.compare_rom:
        try:
            differences = compare_cart_rom(*args.compare_rom)
        except (OSError, RuntimeError, ValueError) as exc:
            raise SystemExit(f"ROM comparison failed: {exc}") from exc
        if differences:
            raise SystemExit("ROM regions differ: " + ", ".join(differences))
        return

    if args.cycle_games:
        if args.cycle_seconds <= 0 or args.cycle_reconnect_timeout <= 0:
            raise SystemExit("Cycle durations must be greater than zero")
        if args.cycle_count < 0:
            raise SystemExit("--cycle-count must be zero or greater")
        try:
            carts = find_game_carts(args.cycle_games, args.cycle_recursive)
            if not carts:
                raise RuntimeError("no .p8 or .p8.png games found")
            results = cycle_games(
                carts, args.host, args.port, args.video_port,
                args.cycle_seconds, args.cycle_count,
                args.cycle_reconnect_timeout, args.cycle_stop_on_error,
                args.cycle_log)
        except (OSError, RuntimeError, ValueError) as exc:
            raise SystemExit(f"Cycle test failed: {exc}") from exc
        passed = sum(result["result"] == "PASS" for result in results)
        print(f"\nCycle summary: passed={passed} failed={len(results) - passed} "
              f"total={len(results)}")
        if results and passed != len(results):
            raise SystemExit(1)
        return

    if args.upload:
        try:
            upload_cart(args.upload, args.host, args.port, args.video_port)
        except (OSError, RuntimeError) as exc:
            raise SystemExit(f"Upload failed: {exc}") from exc
        return

    if args.upload_library:
        try:
            upload_cart(args.upload_library, args.host, args.port,
                        args.video_port, library=True)
        except (OSError, RuntimeError) as exc:
            raise SystemExit(f"Library upload failed: {exc}") from exc
        return

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    auto_discovery = args.host is None
    try:
        destination = controller_destination(
            args.host, args.port, args.video_port)
    except (OSError, RuntimeError) as exc:
        raise SystemExit(f"Controller discovery failed: {exc}") from exc
    if auto_discovery:
        print(f"Discovered PixelToy at {destination[0]}; controller using unicast")
    lock = threading.Lock()
    stop_event = threading.Event()
    pressed = 0
    pointer_x = 0
    pointer_y = 0
    pointer_dx = 0
    pointer_dy = 0
    pointer_wheel = 0
    pointer_buttons = 0
    pending_chars = queue.Queue(maxsize=16)

    listener = None
    if not args.no_audio:
        threading.Thread(
            target=audio_receiver,
            args=(args.audio_port, stop_event),
            name="udp-audio",
            daemon=True,
        ).start()
    if args.player == 1:
        print("Controller active for player 1: W/S/A/D=up/down/left/right, F=A, G=B, Esc=quit")
    else:
        print(f"Controller active for player {args.player}: arrows=direction, Z=A, X=B, Esc=quit")
    next_send = 0.0
    next_registration = 0.0
    registration_logged = False
    last_logged_state = None

    def send_controller():
        nonlocal next_send, next_registration, registration_logged, last_logged_state
        nonlocal pointer_dx, pointer_dy, pointer_wheel
        now = time.monotonic()
        if not args.no_video and now >= next_registration:
            sock.sendto(video_registration_packet(), destination)
            if not registration_logged:
                print(f"Registering video receiver with {destination[0]}:{destination[1]}")
                registration_logged = True
            next_registration = now + 1.0
        if now >= next_send:
            with lock:
                state = pressed
            sock.sendto(input_packet(state, args.player), destination)
            try:
                character = pending_chars.get_nowait()
            except queue.Empty:
                character = 0
            with lock:
                x, y = pointer_x, pointer_y
                dx, dy = pointer_dx, pointer_dy
                wheel, mouse_buttons = pointer_wheel, pointer_buttons
                pointer_dx = pointer_dy = pointer_wheel = 0
            sock.sendto(extended_input_packet(
                x, y, dx, dy, wheel, mouse_buttons, character), destination)
            if state != last_logged_state:
                print(
                    f"TX buttons to {destination[0]}:{destination[1]} "
                    f"player={args.player} state=0x{state:02x} {describe_buttons(state)}"
                )
                last_logged_state = state
            next_send = now + 1.0 / args.rate

    try:
        if args.no_video:
            try:
                from pynput import keyboard
            except ImportError as exc:
                raise SystemExit(
                    "--no-video requires pynput: python -m pip install pynput"
                ) from exc

            def on_press(key):
                nonlocal pressed
                if key == keyboard.Key.esc:
                    stop_event.set()
                    return False
                name = key.name if hasattr(key, "name") else getattr(key, "char", "")
                bit = button_bit(name or "", args.player)
                if bit is not None:
                    with lock:
                        pressed |= 1 << bit
                character = getattr(key, "char", None)
                if character and ord(character[0]) <= 0xFF:
                    try:
                        pending_chars.put_nowait(ord(character[0]))
                    except queue.Full:
                        pass

            def on_release(key):
                nonlocal pressed
                name = key.name if hasattr(key, "name") else getattr(key, "char", "")
                bit = button_bit(name or "", args.player)
                if bit is not None:
                    with lock:
                        pressed &= ~(1 << bit)

            listener = keyboard.Listener(on_press=on_press, on_release=on_release)
            listener.start()
            while not stop_event.is_set():
                send_controller()
                time.sleep(min(0.01, 1.0 / args.rate))
        else:
            frames = queue.Queue(maxsize=1)
            discoveries = queue.Queue(maxsize=4)
            receiver = threading.Thread(
                target=video_receiver,
                args=(args.video_port, frames, discoveries, stop_event),
                name="udp-video",
                daemon=True,
            )
            receiver.start()
            root = tk.Tk()
            root.title("PixelToy UDP Video")
            label = tk.Label(root, text=f"Waiting for UDP video on port {args.video_port}...")
            label.pack()

            def key_press(event):
                nonlocal pressed
                if event.keysym == "Escape":
                    stop_event.set()
                    return
                bit = button_bit(event.keysym, args.player)
                if bit is not None:
                    with lock:
                        pressed |= 1 << bit
                if event.char and ord(event.char[0]) <= 0xFF:
                    try:
                        pending_chars.put_nowait(ord(event.char[0]))
                    except queue.Full:
                        pass

            def key_release(event):
                nonlocal pressed
                bit = button_bit(event.keysym, args.player)
                if bit is not None:
                    with lock:
                        pressed &= ~(1 << bit)

            root.bind("<KeyPress>", key_press)
            root.bind("<KeyRelease>", key_release)

            def pointer_motion(event):
                nonlocal pointer_x, pointer_y, pointer_dx, pointer_dy
                x = max(0, min(127, event.x // max(1, args.scale)))
                y = max(0, min(127, event.y // max(1, args.scale)))
                with lock:
                    pointer_dx += x - pointer_x
                    pointer_dy += y - pointer_y
                    pointer_x, pointer_y = x, y

            def pointer_button(event, pressed_state):
                nonlocal pointer_buttons
                bit = {1: 0, 3: 1, 2: 2}.get(event.num)
                if bit is None:
                    return
                with lock:
                    if pressed_state:
                        pointer_buttons |= 1 << bit
                    else:
                        pointer_buttons &= ~(1 << bit)

            def pointer_scroll(event):
                nonlocal pointer_wheel
                delta = 1 if event.delta > 0 else -1 if event.delta < 0 else 0
                with lock:
                    pointer_wheel += delta

            root.bind("<Motion>", pointer_motion)
            root.bind("<ButtonPress>", lambda event: pointer_button(event, True))
            root.bind("<ButtonRelease>", lambda event: pointer_button(event, False))
            root.bind("<MouseWheel>", pointer_scroll)
            root.focus_force()

            def close_window():
                stop_event.set()
                root.destroy()

            def update_window():
                nonlocal destination, next_registration, registration_logged
                if stop_event.is_set():
                    close_window()
                    return
                discovered_ip = None
                try:
                    while True:
                        discovered_ip = discoveries.get_nowait()
                except queue.Empty:
                    pass
                if (auto_discovery and discovered_ip is not None and
                        destination[0] != discovered_ip):
                    destination = (discovered_ip, args.port)
                    next_registration = 0.0
                    registration_logged = False
                    print(f"Discovered PixelToy at {discovered_ip}; switching to unicast")
                send_controller()
                latest = None
                try:
                    while True:
                        latest = frames.get_nowait()
                except queue.Empty:
                    pass
                if latest is not None:
                    frame, width, height, frame_id = latest
                    ppm = rgb565_to_ppm(frame, width, height)
                    image = tk.PhotoImage(data=ppm, format="PPM")
                    if args.scale > 1:
                        image = image.zoom(args.scale, args.scale)
                    label.configure(image=image, text="")
                    label.image = image
                    root.title(f"PixelToy UDP Video - frame {frame_id}")
                root.after(10, update_window)

            root.protocol("WM_DELETE_WINDOW", close_window)
            root.after(0, update_window)
            root.mainloop()
    except KeyboardInterrupt:
        stop_event.set()
    finally:
        try:
            sock.sendto(input_packet(0, args.player), destination)
        except OSError:
            pass
        if listener is not None:
            listener.stop()
        sock.close()


if __name__ == "__main__":
    main()
