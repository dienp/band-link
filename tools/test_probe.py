import unittest
from unittest.mock import Mock, patch

from probe import crc, handshake, has_response


class ConnectionTest(unittest.TestCase):
    def test_checksum(self):
        self.assertEqual(crc(b"123456789"), 0xbb3d)

    @patch("builtins.print")
    def test_handshake_stops_before_authentication(self, _print):
        stream = Mock()
        stream.recv.side_effect = [b"prefix\xa5", bytes.fromhex("a50200010081c102")]
        self.assertTrue(handshake(stream))
        hello, session = [call.args[0] for call in stream.sendall.call_args_list]
        self.assertEqual(hello.hex(), "badcfe00c00300000100ef")
        self.assertEqual(session.hex(), "a5a5020016001d4d0101030001000002020000fc03020020000402001027")

    def test_incomplete_corrupt_or_wrong_type(self):
        for frame in ["a5a50200010081c1", "a5a50200010088c102", "a5a50100010081c102"]:
            self.assertFalse(has_response(bytes.fromhex(frame)))

    def test_closed_socket_is_not_success(self):
        stream = Mock()
        stream.recv.return_value = b""
        self.assertFalse(handshake(stream))
