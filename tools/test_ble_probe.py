from types import SimpleNamespace
from unittest import IsolatedAsyncioTestCase
from unittest.mock import AsyncMock, patch

from ble_probe import check_session, probe


class BleTest(IsolatedAsyncioTestCase):
    @patch("builtins.print")
    async def test_session_stops_after_one_write(self, _print):
        info, rx, tx = [SimpleNamespace(uuid="000000" + value) for value in ("50", "5e", "5f")]
        client = AsyncMock()
        client.services = [SimpleNamespace(uuid="0000fe95", characteristics=[info, rx, tx])]
        client.read_gatt_char.return_value = b"abc"

        async def write(char, packet, response):
            self.assertIs(char, tx)
            self.assertFalse(response)
            self.assertEqual(packet.hex(), "a5a5020016001d4d0101030001000002020000fc03020020000402001027")
            source, notify = client.start_notify.await_args.args
            self.assertIs(source, rx)
            notify(rx, bytes.fromhex("a5a50200"))
            notify(rx, bytes.fromhex("010081c102"))

        client.write_gatt_char.side_effect = write
        await check_session(client)
        client.write_gatt_char.assert_awaited_once()
        client.read_gatt_char.assert_awaited_once_with(info, use_cached=False)
        client.pair.assert_not_called()

    async def test_missing_service_prevents_write(self):
        client = AsyncMock()
        client.services = []
        with self.assertRaisesRegex(RuntimeError, "FE95"):
            await check_session(client)
        client.write_gatt_char.assert_not_called()

    @patch("ble_probe.BleakClient")
    @patch("ble_probe.BleakScanner.find_device_by_address", return_value=None)
    async def test_wrong_address_never_falls_back_to_another_device(self, _scan, client):
        with self.assertRaisesRegex(RuntimeError, "No matching"):
            await probe("AA:BB:CC:DD:EE:FF", 1, True)
        client.assert_not_called()
