import tempfile
import unittest
from pathlib import Path

from tools.audio_provision import (
    decode_packet, decode_samples, encode_packet, read_pcm, read_wav, write_pcm, write_wav
)


class AudioProvisionTest(unittest.TestCase):
    def test_known_vector(self):
        packet = encode_packet("TestWiFi", "12345678")
        self.assertEqual(packet.hex(), "5058010012085465737457694669083132333435363738a6c8")
        self.assertEqual(decode_packet(packet), ("TestWiFi", "12345678"))

    def test_crc_rejects_corruption(self):
        packet = bytearray(encode_packet("TestWiFi", "12345678"))
        packet[8] ^= 1
        with self.assertRaises(ValueError):
            decode_packet(bytes(packet))

    def test_generated_wav_round_trip(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "provision.wav"
            write_wav(path, encode_packet("PixelToy", "abcdefgh"))
            self.assertIn(("PixelToy", "abcdefgh"), decode_samples(read_wav(path)))

    def test_generated_pcm_round_trip(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "provision.pcm"
            write_pcm(path, encode_packet("PixelToy", "abcdefgh"))
            self.assertIn(("PixelToy", "abcdefgh"), decode_samples(read_pcm(path)))


if __name__ == "__main__":
    unittest.main()
