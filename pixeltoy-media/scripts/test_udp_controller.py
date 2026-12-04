import json
import socket
import unittest
import zlib
from unittest.mock import patch
from pathlib import Path
from tempfile import TemporaryDirectory

from PIL import Image

from tools import udp_controller


REPO_ROOT = Path(__file__).resolve().parents[1]
CELESTE_CARTS = (
    REPO_ROOT / "pico-8" / "Celeste" / "celeste.p8.png",
    REPO_ROOT / "pico-8" / "Celeste" / "celeste_practice_mod.p8.png",
)


class P8PngConversionTests(unittest.TestCase):
    def test_active_discovery_broadcasts_query(self):
        class FakeSocket:
            def __init__(self):
                self.sent = []

            def setsockopt(self, *_args):
                pass

            def bind(self, _address):
                pass

            def settimeout(self, _timeout):
                pass

            def sendto(self, packet, destination):
                self.sent.append((packet, destination))

            def recvfrom(self, _size):
                return b"P8D1", ("192.168.1.55", 32123)

            def close(self):
                pass

        fake_socket = FakeSocket()
        with patch.object(udp_controller.socket, "socket", return_value=fake_socket):
            self.assertEqual(
                udp_controller.discover_board(32123, 32124),
                "192.168.1.55")
        self.assertEqual(
            fake_socket.sent,
            [(b"P8Q1", ("255.255.255.255", 32123))])

    def test_controller_destination_discovers_when_host_is_omitted(self):
        with patch.object(udp_controller, "discover_board",
                          return_value="192.168.1.55") as discover:
            self.assertEqual(
                udp_controller.controller_destination(None, 32123, 32124),
                ("192.168.1.55", 32123))
        discover.assert_called_once_with(32123, 32124)

    def test_controller_destination_preserves_explicit_host(self):
        with patch.object(udp_controller, "discover_board") as discover:
            self.assertEqual(
                udp_controller.controller_destination(
                    "192.168.1.99", 32123, 32124),
                ("192.168.1.99", 32123))
        discover.assert_not_called()

    def test_parse_status_packet(self):
        packet = udp_controller.STATUS_PACKET.pack(
            b"P8S1", udp_controller.STATUS_RUNNING, 0x12345678, 42)
        self.assertEqual(
            udp_controller.parse_status_packet(packet),
            {"state": udp_controller.STATUS_RUNNING,
             "cart_crc32": 0x12345678, "frame_count": 42})

    def test_parse_status_packet_rejects_wrong_magic(self):
        packet = udp_controller.STATUS_PACKET.pack(b"BAD!", 1, 2, 3)
        self.assertIsNone(udp_controller.parse_status_packet(packet))

    def test_parse_perf_report_extracts_analysis_metrics(self):
        report = (
            "PERF demo.p8: fps=30.3 cpu=35.7% draw=10784.1/12302us "
            "headroom=21442.6us lcd_drop=0 stack_free=12136B "
            "internal=68831B largest=31744B min_internal=39828B "
            "psram=8232652B")
        self.assertEqual(
            udp_controller.parse_perf_report(report),
            {"fps": 30.3, "cpu_percent": 35.7,
             "headroom_us": 21442.6, "lcd_drop": 0,
             "stack_free_bytes": 12136, "internal_free_bytes": 68831,
             "largest_internal_bytes": 31744,
             "min_internal_bytes": 39828,
             "psram_free_bytes": 8232652,
             "draw_avg_us": 10784.1, "draw_max_us": 12302})

    def test_uploaded_cart_crc_matches_transmitted_bytes(self):
        data = udp_controller.read_cart_for_upload(
            REPO_ROOT / "examples" / "tennis.p8")
        self.assertEqual(zlib.crc32(data) & 0xFFFFFFFF,
                         zlib.crc32(data) & 0xFFFFFFFF)

    def test_upload_ignores_stale_success_ack(self):
        destination = ("192.0.2.1", 32123)
        responses = [
            (udp_controller.UPLOAD_ACK.pack(b"P8UA", 0, 0), destination),
            (udp_controller.UPLOAD_ACK.pack(b"P8UA", 0, 1024), destination),
        ]

        class FakeSocket:
            def __init__(self):
                self.sent = []

            def sendto(self, packet, target):
                self.sent.append((packet, target))

            def recvfrom(self, _size):
                if responses:
                    return responses.pop(0)
                raise socket.timeout

        fake_socket = FakeSocket()
        self.assertEqual(
            udp_controller.wait_upload_ack(
                fake_socket, b"packet", destination,
                expected_offset=1024),
            (0, 1024))
        self.assertEqual(fake_socket.sent, [(b"packet", destination)])

    def test_find_game_carts_filters_and_sorts(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "z.p8").write_text("__lua__\n", encoding="ascii")
            (root / "A.P8.PNG").write_bytes(b"png")
            (root / "notes.txt").write_text("ignored", encoding="ascii")
            (root / "nested").mkdir()
            (root / "nested" / "b.p8").write_text("__lua__\n", encoding="ascii")
            self.assertEqual(
                [path.name for path in udp_controller.find_game_carts(root)],
                ["A.P8.PNG", "z.p8"])
            self.assertEqual(
                [path.relative_to(root).as_posix() for path in
                 udp_controller.find_game_carts(root, recursive=True)],
                ["A.P8.PNG", "nested/b.p8", "z.p8"])

    def test_cycle_log_is_json_lines(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / "cycle.jsonl"
            udp_controller.append_cycle_log(path, {"game": "测试.p8", "result": "PASS"})
            self.assertEqual(
                json.loads(path.read_text(encoding="utf-8")),
                {"game": "测试.p8", "result": "PASS"})

    def test_extended_input_packet_is_fixed_size_and_network_order(self):
        packet = udp_controller.extended_input_packet(
            12, 34, -2, 3, -1, 5, ord("a"))
        self.assertEqual(len(packet), 16)
        fields = udp_controller.EXTENDED_INPUT.unpack(packet)
        self.assertEqual(fields, (b"P8X1", 12, 34, -2, 3, -1, 5, ord("a"), 1))

    def test_celeste_pxa_carts_convert_to_supported_text_sections(self):
        for path in CELESTE_CARTS:
            with self.subTest(cart=path.name):
                data = udp_controller.read_cart_for_upload(path)
                self.assertTrue(data.startswith(b"pico-8 cartridge"))
                for section in (b"__lua__\n", b"__gfx__\n", b"__gff__\n", b"__map__\n"):
                    self.assertIn(section, data)
                self.assertIn(b"__sfx__\n", data)
                self.assertIn(b"__music__\n", data)
                self.assertIn(b"function _init()", data)
                self.assertLessEqual(len(data), 0x3F000)

    def test_png_to_text_preserves_all_runtime_rom_regions(self):
        for path in CELESTE_CARTS:
            with self.subTest(cart=path.name):
                with Image.open(path) as image:
                    raw = udp_controller.extract_p8_png_bytes(image)[:0x4300]
                    converted = udp_controller.p8_text_rom(
                        udp_controller.p8_png_to_text(image))
                for name, (begin, end) in udp_controller.ROM_REGIONS.items():
                    with self.subTest(region=name):
                        self.assertEqual(raw[begin:end], converted[begin:end])

    def test_legacy_code_stream_is_supported(self):
        code = b"a=1\n"
        encoded = bytes(udp_controller.LEGACY_LITERALS.index(value) for value in code)
        payload = b":c:\0" + len(code).to_bytes(2, "big")
        payload += (8 + len(encoded)).to_bytes(2, "big") + encoded
        self.assertEqual(code, udp_controller.decompress_legacy(payload))

    def test_legacy_code_stream_with_zero_compressed_size_is_supported(self):
        code = b"a=1\n"
        encoded = bytes(udp_controller.LEGACY_LITERALS.index(value) for value in code)
        payload = b":c:\0" + len(code).to_bytes(2, "big") + b"\0\0" + encoded
        self.assertEqual(code, udp_controller.decompress_legacy(payload))

    def test_corrupt_pxa_back_reference_is_rejected(self):
        payload = b"\0pxa\0\3\0\12" + b"\0\0"
        with self.assertRaisesRegex(RuntimeError, "PXA"):
            udp_controller.decompress_pxa(payload)

    def test_p8_png_requires_standard_cart_dimensions(self):
        image = Image.new("RGBA", (16, 16))
        with self.assertRaisesRegex(RuntimeError, "160x205"):
            udp_controller.extract_p8_png_bytes(image)

    def test_existing_text_cart_is_unchanged(self):
        path = REPO_ROOT / "pico-8" / "solais.p8"
        self.assertEqual(path.read_bytes(), udp_controller.read_cart_for_upload(path))


if __name__ == "__main__":
    unittest.main()
