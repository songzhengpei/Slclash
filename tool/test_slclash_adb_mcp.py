import io
import json
import subprocess
import unittest
from unittest.mock import MagicMock, patch

import slclash_adb_mcp as bridge


SERIAL = "192.0.2.1:5555"
PROFILE = bridge.PROFILE
ADB = "C:/Tools with spaces/adb.exe"


def request(method, params=None, rid=1):
    return {"jsonrpc": "2.0", "id": rid, "method": method, "params": params or {}}


def log(pid, level, tag, text):
    return f"12-22 17:10:01.123 {pid:5}  3301 {level} {tag:10}: {text}\n"


class BridgeTests(unittest.TestCase):
    def setUp(self):
        self.commands = []
        self.processes = []
        self.devices = f"List of devices attached\n{SERIAL}\tdevice\nother\toffline\n"
        self.logcat = ""
        self.network = ""
        self.pids = {PROFILE: "123"}
        popen = patch.object(subprocess, "Popen", side_effect=self.popen)
        popen.start()
        self.addCleanup(popen.stop)

    def popen(self, argv, *, shell, stdin, stdout, stderr):
        self.assertIs(shell, False)
        self.assertIsInstance(argv, list)
        self.assertTrue(all(isinstance(arg, str) for arg in argv))
        self.assertEqual((stdin, stdout, stderr), (subprocess.DEVNULL, subprocess.PIPE, subprocess.STDOUT))
        self.commands.append(argv)
        text, code = "", 0
        if argv[1:] == ["devices"]:
            text = self.devices
        else:
            self.assertEqual(argv[1:3], ["-s", SERIAL])
            cmd = argv[3:]
            if cmd[:2] == ["shell", "pidof"]:
                text = self.pids.get(cmd[2], "")
                code = 0 if text else 1
            elif cmd[:3] == ["shell", "dumpsys", "package"]:
                if cmd[3] == PROFILE:
                    text = "  versionCode=42 minSdk=24\n  versionName=9.9.10\n"
            elif cmd[:2] == ["shell", "getprop"]:
                text = "Phone" if cmd[2] == "ro.product.model" else "17"
            elif cmd == ["forward", "--list"]:
                text = f"{SERIAL} tcp:12345 tcp:17899\n"
            elif cmd[0] == "logcat":
                text = self.logcat
            elif cmd == ["shell", "dumpsys", "connectivity"]:
                text = self.network
            elif cmd == ["shell", "dumpsys", "meminfo", PROFILE]:
                text = "Java Heap: 34\nTOTAL PSS: 123 TOTAL RSS: 456\n"
            elif cmd[0] != "forward" and cmd[:2] != ["shell", "monkey"]:
                self.fail(f"Unexpected command {cmd}")
        proc = MagicMock()
        self.processes.append(proc)
        proc.__enter__.return_value = proc
        proc.stdout = io.BytesIO(text.encode())
        proc.wait.return_value = code
        return proc

    def run_cli(self, *requests, options=(), code=0):
        lines = [r if isinstance(r, str) else json.dumps(r) for r in requests]
        stream = io.StringIO()
        with patch("sys.stdin", io.StringIO("\n".join(lines))), patch("sys.stdout", stream):
            self.assertEqual(bridge.main(options), code)
        replies = stream.getvalue().split("\n")[:-1]
        for line in replies:
            self.assertLess(len(line.encode()), 65536)
        return [json.loads(line) for line in replies]

    def call(self, name, args=None, *, options=(), failed=False):
        reply, = self.run_cli(request("tools/call", {"name": name, "arguments": args or {}}),
                              options=options)
        self.assertEqual(reply["id"], 1)
        result = reply["result"]
        self.assertIs(result["isError"], failed)
        return json.loads(result["content"][0]["text"])

    def test_handshake_ping_and_tool_schemas(self):
        for version in bridge.VERSIONS:
            init, pong, listing = self.run_cli(
                request("initialize", {"protocolVersion": version}, "hello"),
                {"jsonrpc": "2.0", "method": "notifications/initialized"},
                request("ping", rid=0), request("tools/list"))
            self.assertEqual(init["id"], "hello")
            self.assertEqual(init["result"]["protocolVersion"], version)
            self.assertEqual(pong["result"], {})
            tools = listing["result"]["tools"]
            self.assertEqual([t["name"] for t in tools], [
                "adb_device_status", "adb_logcat", "adb_dumpsys_network", "adb_manage_bridge"])
            for t in tools:
                self.assertFalse(t["inputSchema"]["additionalProperties"])
                self.assertEqual(t["annotations"]["readOnlyHint"], t["name"] != "adb_manage_bridge")
                self.assertFalse(t["annotations"]["destructiveHint"])
        self.assertFalse(self.commands)

    def test_protocol_errors_and_notifications_do_not_execute(self):
        replies = self.run_cli("{", "null", request("bad"), request("tools/call"),
                               {"method": "tools/call", "jsonrpc": "2.0", "params": {
                                   "name": "adb_manage_bridge", "arguments": {"action": "forward"}}})
        self.assertEqual([r["error"]["code"] for r in replies], [-32700, -32600, -32601, -32602])
        self.assertFalse(self.commands)

    def test_status_and_self_check(self):
        status = self.call("adb_device_status")
        self.assertEqual(status["devices"], [SERIAL])
        self.assertEqual((status["model"], status["androidVersion"]), ("Phone", "17"))
        self.assertEqual(status["packages"][PROFILE], {
            "installed": True, "versionCode": 42, "versionName": "9.9.10",
            "mainPid": 123})
        self.assertFalse(any(":remote" in arg for cmd in self.commands for arg in cmd))
        self.assertFalse(status["packages"]["com.slclash.app.dev"]["installed"])
        self.assertEqual(status["forwards"], [f"{SERIAL} tcp:12345 tcp:17899"])
        self.commands.clear()
        self.pids.clear()
        check, = self.run_cli(options=["--self-check", "--adb", ADB])
        self.assertIsNone(check["packages"][PROFILE]["mainPid"])
        self.assertFalse(any(":remote" in arg for cmd in self.commands for arg in cmd))
        self.assertTrue(all(cmd[0] == ADB for cmd in self.commands))

    def test_device_selection(self):
        self.devices += "second\tdevice\n"
        failure = self.call("adb_device_status", failed=True)
        for word in [SERIAL, "second", "--serial"]:
            self.assertIn(word, failure["error"])
        self.assertEqual(self.call("adb_device_status", options=["--serial", SERIAL])["serial"], SERIAL)
        self.devices = "unauthorized\tunauthorized\n"
        failure, = self.run_cli(options=["--self-check"], code=1)
        self.assertIn("No online", failure["error"])

    def test_unknown_serial_never_falls_back_to_only_device(self):
        failure = self.call("adb_manage_bridge", {"action": "wake_app"},
                            options=["--serial", "other"], failed=True)
        self.assertIn(SERIAL, failure["error"])
        self.assertEqual(self.commands, [["adb", "devices"]])

    def test_invalid_serial(self):
        for value in ["", "a b", "a\tb", "a\n", "a\0", "a\x7f", "a\u200b"]:
            with self.subTest(value=value), self.assertRaises(ValueError):
                bridge.serial_number(value)

    def test_rejects_untrusted_args_before_adb(self):
        cases = [("adb_logcat", {"lines": n}) for n in [0, 501, True, "4", 2.0]]
        cases += [("adb_manage_bridge", {"action": "forward", key: n})
                  for key in ["localPort", "remotePort"] for n in [1023, 65536, True, "-1"]]
        cases += [("adb_logcat", {"minLevel": "X"}),
                  ("adb_dumpsys_network", {"includeMeminfo": 1}),
                  ("adb_manage_bridge", {}), ("adb_manage_bridge", {"action": "shell"}),
                  ("adb_device_status", {"command": "id"})]
        for name in ["adb_logcat", "adb_dumpsys_network", "adb_manage_bridge"]:
            for pkg in ["com.example", PROFILE + ";id", PROFILE + ":remote", None]:
                args = {"package": pkg}
                if name == "adb_manage_bridge":
                    args["action"] = "wake_app"
                cases.append((name, args))
        for name, args in cases:
            with self.subTest(name=name, args=args):
                reply, = self.run_cli(request("tools/call", {"name": name, "arguments": args}))
                self.assertEqual(reply["error"]["code"], -32602)
        self.assertFalse(self.commands)

    def test_logcat_filters_and_retains_latest(self):
        self.logcat = ("--------- beginning of main\n" +
                       log(123, "I", "Phase4Mark", "retry 1") +
                       log(123, "W", "Phase4Mark", "RETRY 2") +
                       log(999, "E", "Phase4Mark", "retry") +
                       log(123, "D", "Phase4Mark", "retry") +
                       log(123, "F", "flutter", "retry") +
                       log(123, "I", "Phase4Mark", "skip"))
        args = {"package": PROFILE, "tag": "Phase4Mark", "query": "Retry", "minLevel": "I", "lines": 1}
        data = self.call("adb_logcat", args)
        self.assertEqual(data["totalMatched"], 2)
        self.assertTrue(data["truncated"])
        self.assertIn("RETRY 2", data["lines"][0])
        self.assertFalse(any(":remote" in arg for cmd in self.commands for arg in cmd))
        self.assertEqual(self.commands[-1][3:], ["logcat", "-d", "-v", "threadtime", "-t", "500"])
        self.assertEqual(self.call("adb_logcat")["totalMatched"], 6)
        self.pids.clear()
        self.assertEqual(self.call("adb_logcat", args)["lines"], [])

    def test_logcat_default_and_filter_strings_stay_local(self):
        self.logcat = log(456, "D", "flutter", "test") * 151
        data = self.call("adb_logcat")
        self.assertEqual(len(data["lines"]), 150)
        self.assertEqual(data["totalMatched"], 151)
        self.assertTrue(data["truncated"])
        self.call("adb_logcat", {"query": "$(id)", "tag": ";echo"})
        self.assertEqual(self.commands[-1][3:], ["logcat", "-d", "-v", "threadtime", "-t", "500"])

    def test_dumpsys_summary(self):
        self.network = ("Active default network: 42\n"
                        "NetworkAgentInfo{network{42} Transports: VPN InterfaceName: tun0 "
                        "LinkAddresses: [10.0.0.1/8] DnsAddresses: [1.1.1.1] Routes: [default] SSID: private}\n"
                        "NetworkRequest [Transports: VPN]\n")
        data = self.call("adb_dumpsys_network")
        self.assertEqual(len(data["network"]), 2)
        for fragment in ["VPN", "tun0", "10.0.0.1", "1.1.1.1", "default"]:
            self.assertIn(fragment, data["network"][1])
        self.assertNotIn("private", str(data))
        self.assertEqual(data["meminfo"], ["TOTAL PSS: 123 TOTAL RSS: 456"])
        data = self.call("adb_dumpsys_network", {"includeMeminfo": False})
        self.assertNotIn("meminfo", data)
        self.assertEqual(self.commands[-1][-1], "connectivity")

    def test_manage_fixed_commands(self):
        data = self.call("adb_manage_bridge", {"action": "forward"})
        self.assertEqual(data["url"], "http://127.0.0.1:17899/mcp")
        self.assertEqual(self.commands[-1][3:], ["forward", "tcp:17899", "tcp:17899"])
        self.call("adb_manage_bridge", {"action": "forward", "localPort": 1024, "remotePort": 65535})
        self.assertEqual(self.commands[-1][3:], ["forward", "tcp:1024", "tcp:65535"])
        self.call("adb_manage_bridge", {"action": "remove_forward"})
        self.assertEqual(self.commands[-1][3:], ["forward", "--remove", "tcp:17899"])
        self.call("adb_manage_bridge", {"action": "wake_app"})
        self.assertEqual(self.commands[-1][3:], [
            "shell", "monkey", "-p", PROFILE, "-c", "android.intent.category.LAUNCHER", "1"])

    def test_timeout_kills_subprocess(self):
        with patch.object(bridge.threading, "Timer") as timer:
            timer.side_effect = lambda seconds, fn: MagicMock(start=fn)
            failure = self.call("adb_device_status", failed=True)
            self.assertEqual(timer.call_args.args[0], 10)
            self.assertIn("timeout", failure["error"])
            self.processes[0].kill.assert_called_once_with()

    def test_output_cap_before_json_encoding(self):
        self.devices = "x" * 70000
        output, truncated = bridge.run_adb(["adb", "devices"])
        self.assertTrue(truncated)
        self.assertEqual(len(output.encode()), 65536)
        self.processes[0].kill.assert_called_once_with()
        self.assertIn("64 KiB", self.call("adb_device_status", failed=True)["error"])

    def test_missing_adb_keeps_stdio_session_usable(self):
        with patch.object(subprocess, "Popen", side_effect=FileNotFoundError("no adb")):
            failed, pong = self.run_cli(request("tools/call", {"name": "adb_device_status"}),
                                        request("ping"))
            self.assertTrue(failed["result"]["isError"])
            self.assertEqual(pong["result"], {})

    def test_large_utf8_and_escaped_results_are_bounded(self):
        self.logcat = "".join(log(123, "I", "flutter", '日志"\\' * 60 + str(i)) for i in range(500))
        data = self.call("adb_logcat", {"lines": 500})
        self.assertTrue(data["truncated"])
        self.assertTrue(data["lines"][-1].endswith("499"))
        self.network = 'Routes: [' + '转发"\\' * 80 + ']\n'
        self.network *= 400
        data = self.call("adb_dumpsys_network")
        self.assertTrue(data["truncated"])
        self.assertTrue(data["network"])
        self.assertTrue(data["meminfo"])


if __name__ == "__main__":
    unittest.main()
