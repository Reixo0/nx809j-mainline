"""nx809j-network's own logic, away from any network."""
import importlib.machinery
import importlib.util
import pathlib
import struct
import unittest
from unittest import mock

PATH = pathlib.Path(__file__).parents[2] / "device/rootfs/usr/libexec/nx809j-network"
loader = importlib.machinery.SourceFileLoader("nx809j_network", str(PATH))
net = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
loader.exec_module(net)


class Network(unittest.TestCase):
    def test_hostnames(self):
        for good in ("dns.adguard.com", "one.one.one.one", "a-b.example"):
            self.assertTrue(net.valid_host(good), good)
        for bad in ("", "localhost", "1.1.1.1", "a b.com", "x.com\nDNS=6.6.6.6",
                    "-a.com", "a..com", "a.com#b", "x" * 64 + ".com"):
            self.assertFalse(net.valid_host(bad), bad)

    def test_reply_follows_an_alias(self):
        ask = net.question("dns.example.com", 1, 7)
        alias = b"\xc0\x0c" + struct.pack("!2HIH", 5, 1, 60, 4) + b"\x01x\xc0\x10"
        address = b"\xc0\x2d" + struct.pack("!2HIH", 1, 1, 60, 4) + bytes([9, 8, 7, 6])
        reply = struct.pack("!6H", 7, 0x8180, 1, 2, 0, 0) + ask[12:] + alias + address
        self.assertEqual(net.answers(reply, 1, 7), ["9.8.7.6"])
        self.assertEqual(net.answers(reply, 1, 8), [])
        for cut in range(len(reply)):
            net.answers(reply[:cut], 1, 7)

    def test_servers_of_the_networks(self):
        text = ("Global: 94.140.14.14#dns.adguard.com\nLink 7 (wlan0): 192.168.1.1 fe80::1%7\n"
                "Link 9 (dlh1000): 10.0.0.1\nLink 20 (rmnet_data0): 5.5.5.5 192.168.1.1\n")
        self.assertEqual(net.link_servers(text), ["192.168.1.1", "5.5.5.5"])

    def test_dropins(self):
        state = dict(net.DEFAULTS, mode="host", host="dns.example.com",
                     addresses=["1.2.3.4", "::5"])
        text = net.dropin(state, False)
        self.assertIn("DNS=\nDNS=1.2.3.4#dns.example.com ::5#dns.example.com\n", text)
        self.assertIn("DNSOverTLS=yes", text)
        self.assertEqual(net.dropin(state, True), text)
        self.assertEqual(net.dropin(dict(state, vpnOff=True), True), "")
        self.assertIn("opportunistic", net.dropin(dict(state, mode="auto"), False))
        self.assertEqual(net.dropin(net.DEFAULTS, False), "")

    def watched(self, dumps, limit=10):
        """Seconds until the hotspot is switched off, None if it never is."""
        clock, ran, dumps = [0.0], [], iter(dumps)

        def run(*args):
            ran.append(args)
            text = next(dumps) if args[0] == "iw" else ""
            return mock.Mock(returncode=text is None, stdout=text or "")

        def device():
            return "wlan0" if clock[0] < 100 else None

        def sleep(seconds):
            clock[0] += seconds

        with mock.patch.multiple(net, run=run, hotspot_device=device,
                                 load=lambda: dict(net.DEFAULTS, hotspotIdle=limit)), \
                mock.patch.object(net.time, "sleep", sleep), \
                mock.patch.object(net.time, "monotonic", lambda: clock[0] + 50):
            net.watch_hotspot()
        off = ("nmcli", "connection", "down", net.HOTSPOT) in ran
        return clock[0] if off else None

    def test_idle_hotspot(self):
        some = "Station 00:11:22:33:44:55 (on wlan0)\n"
        self.assertEqual(self.watched([""] * 30), 10)
        self.assertEqual(self.watched(["", some] + [""] * 30), 20)
        self.assertIsNone(self.watched([some] * 30))
        self.assertIsNone(self.watched([None] * 30))
        self.assertIsNone(self.watched([""] * 30, limit=0))


if __name__ == "__main__":
    unittest.main()
