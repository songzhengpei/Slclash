"""SlClash developer MCP server. Only fixed ADB operations are exposed."""
import argparse
import json
import re
import subprocess
import sys
import threading
from collections import deque

LIMIT = 64 * 1024
TIMEOUT = 10
PROFILE = "com.slclash.app.profile"
PACKAGES = ["com.slclash.app", PROFILE, "com.slclash.app.dev"]
VERSIONS = ["2025-03-26", "2024-11-05"]
LEVELS = "VDIWEF"
PACKAGE = {"type": "string", "enum": PACKAGES, "default": PROFILE}
PORT = {"type": "integer", "minimum": 1024, "maximum": 65535, "default": 17899}
THREADTIME = re.compile(
    r"^\d\d-\d\d\s+[\d:.]+\s+(\d+)\s+\d+\s+([VDIWEF])\s+([^:]+):"
)


def tool(name, description, properties, required=(), *, read=True):
    return {
        "name": name, "description": description,
        "inputSchema": {"type": "object", "properties": properties,
                        "required": list(required), "additionalProperties": False},
        "annotations": {"readOnlyHint": read, "destructiveHint": False,
                        "idempotentHint": read, "openWorldHint": True},
    }


TOOLS = [
    tool("adb_device_status", "List online devices, SlClash versions, PIDs and forwards.", {}),
    tool("adb_logcat", "Filter recent threadtime logs. Omit package for all processes.", {
        "package": {"type": "string", "enum": PACKAGES},
        "tag": {"type": "string"}, "query": {"type": "string"},
        "minLevel": {"type": "string", "enum": list(LEVELS), "default": "V"},
        "lines": {"type": "integer", "minimum": 1, "maximum": 500, "default": 150},
    }),
    tool("adb_dumpsys_network", "Summarize active networks, VPN links and optional app memory.", {
        "package": PACKAGE, "includeMeminfo": {"type": "boolean", "default": True},
    }),
    tool("adb_manage_bridge", "Forward or remove a local TCP port, or launch SlClash.", {
        "action": {"type": "string", "enum": ["forward", "remove_forward", "wake_app"]},
        "localPort": PORT, "remotePort": PORT, "package": PACKAGE,
    }, ("action",), read=False),
]


def validate(name, args):
    spec = next((t["inputSchema"] for t in TOOLS if t["name"] == name), None)
    if not spec or not isinstance(args, dict):
        raise ValueError("Unknown tool or invalid arguments")
    props = spec["properties"]
    if args.keys() - props.keys() or set(spec["required"]) - args.keys():
        raise ValueError("Unexpected or missing argument")
    result = {}
    for key, rule in props.items():
        if key not in args and "default" not in rule:
            continue
        value = args.get(key, rule.get("default"))
        kind = {"integer": int, "boolean": bool, "string": str}[rule["type"]]
        if (type(value) is not kind or ("enum" in rule and value not in rule["enum"])
                or (kind is int and not rule["minimum"] <= value <= rule["maximum"])):
            raise ValueError("Invalid " + key)
        result[key] = value
    return result


def serial_number(value):
    if not value or not value.isprintable() or any(c.isspace() for c in value):
        raise ValueError("Invalid ADB serial")
    return value


def run_adb(argv, *, select=None, tail=False, pidof=False):
    """Drain incrementally. Keep at most 64 KiB, including for large dumpsys reports."""
    chunks = deque()
    size = 0
    truncated = False
    expired = threading.Event()
    with subprocess.Popen(argv, shell=False, stdin=subprocess.DEVNULL,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as proc:
        def expire():
            expired.set()
            proc.kill()

        timer = threading.Timer(TIMEOUT, expire)
        timer.start()
        try:
            for line in iter(lambda: proc.stdout.readline(LIMIT), b""):
                if select:
                    line = select(line)
                    if not line:
                        continue
                if not tail and size + len(line) > LIMIT:
                    chunks.append(line[:LIMIT - size])
                    truncated = True
                    proc.kill()
                    break
                while size + len(line) > LIMIT:
                    size -= len(chunks.popleft())
                    truncated = True
                chunks.append(line)
                size += len(line)
            code = proc.wait()
        finally:
            timer.cancel()
    if expired.is_set():
        raise RuntimeError("ADB timeout after 10 seconds")
    output = b"".join(chunks).decode("utf-8", "ignore")
    if code and (not truncated or tail):
        if pidof and code == 1 and not output.strip():
            return "", False
        raise RuntimeError("ADB failed (exit %s): %s" % (code, output.strip()[:300]))
    return output, truncated


LINK_FIELDS = re.compile(
    rb"Active default network:\s*\S+|network\{\d+\}|Transports:\s*[\w|]+"
    rb"|\b(?:InterfaceName|type):\s*[\w.-]+|(?:LinkAddresses|DnsAddresses|Routes):\s*\[[^]]*\]"
    rb"|\bVPN\b|\btun\d+\b", re.I)


def network_line(line):
    # A request for VPN capability is not proof of a connected VPN.
    if (b"NetworkRequest" in line or b"RequestorUid" in line or
            not re.search(rb"Active default network|NetworkAgentInfo|InterfaceName:|LinkAddresses:"
                          rb"|DnsAddresses:|Routes:|\bVPN\b|\btun\d+\b", line, re.I)):
        return b""
    fields = LINK_FIELDS.findall(line)
    return b" ".join(fields) + b"\n" if fields else b""


def matching(pattern):
    regex = re.compile(pattern)
    return lambda line: line if regex.search(line) else b""


class Device:
    def __init__(self, adb, serial):
        self.adb = adb
        self.truncated = False
        listing, cut = run_adb([adb, "devices"])
        if cut:
            raise RuntimeError("ADB device list exceeds 64 KiB, cannot safely select a device")
        self.devices = [serial_number(cols[0]) for row in listing.splitlines()
                        if len(cols := row.split()) >= 2 and cols[1] == "device"]
        if not self.devices:
            raise RuntimeError("No online ADB device. Check adb devices and USB authorization.")
        if serial is None and len(self.devices) == 1:
            serial = self.devices[0]
        if serial not in self.devices:
            raise RuntimeError("Select an online device with --serial: " + ", ".join(self.devices))
        self.serial = serial_number(serial)

    def run(self, *args, **options):
        text, cut = run_adb([self.adb, "-s", self.serial, *args], **options)
        self.truncated |= cut
        return text.strip()

    def pid(self, package):
        text = self.run("shell", "pidof", package, pidof=True)
        return int(text.split()[0]) if text else None

    def status(self):
        packages = {}
        for package in PACKAGES:
            dump = self.run("shell", "dumpsys", "package", package,
                            select=matching(rb"version(?:Name|Code)="))
            name = re.search(r"versionName=(\S+)", dump)
            code = re.search(r"versionCode=(\d+)", dump)
            installed = bool(name or code)
            packages[package] = {
                "installed": installed, "versionName": name[1] if name else None,
                "versionCode": int(code[1]) if code else None,
                "mainPid": self.pid(package) if installed else None,
                "remotePid": self.pid(package + ":remote") if installed else None,
            }
        return {"devices": self.devices, "serial": self.serial,
                "model": self.run("shell", "getprop", "ro.product.model"),
                "androidVersion": self.run("shell", "getprop", "ro.build.version.release"),
                "packages": packages, "forwards": self.run("forward", "--list").splitlines()}

    def logs(self, lines, minLevel, package=None, tag=None, query=""):
        pids = {self.pid(package), self.pid(package + ":remote")} if package else None
        if pids == {None}:
            return {"lines": [], "totalMatched": 0}
        text = self.run("logcat", "-d", "-v", "threadtime", "-t", "500", tail=True)
        matches = []
        for line in text.splitlines():
            entry = THREADTIME.match(line)
            if not entry or (pids and int(entry[1]) not in pids):
                continue
            if tag and entry[3].strip() != tag:
                continue
            if LEVELS.index(entry[2]) >= LEVELS.index(minLevel) and query.casefold() in line.casefold():
                matches.append(line)
        self.truncated |= len(matches) > lines
        return {"lines": matches[-lines:], "totalMatched": len(matches)}

    def network(self, package, includeMeminfo):
        text = self.run("shell", "dumpsys", "connectivity", select=network_line)
        result = {"network": text.splitlines()}
        if includeMeminfo:
            memory = self.run("shell", "dumpsys", "meminfo", package,
                              select=matching(rb"\bTOTAL\s+(?:PSS|RSS)\b"))
            result["meminfo"] = memory.splitlines()
        return result

    def manage(self, action, localPort, remotePort, package):
        result = {"action": action, "serial": self.serial}
        if action == "forward":
            self.run("forward", f"tcp:{localPort}", f"tcp:{remotePort}")
            result["url"] = f"http://127.0.0.1:{localPort}/mcp"
        elif action == "remove_forward":
            self.run("forward", "--remove", f"tcp:{localPort}")
        else:
            self.run("shell", "monkey", "-p", package, "-c", "android.intent.category.LAUNCHER", "1")
            result["package"] = package
        return result

    def call(self, name, args):
        handler = {"adb_device_status": self.status, "adb_logcat": self.logs,
                   "adb_dumpsys_network": self.network, "adb_manage_bridge": self.manage}[name]
        data = handler(**args)
        data["truncated"] = self.truncated
        return data


def encode(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"), allow_nan=False)


def bounded(data, render=encode):
    """Account for escaped JSON inside MCP text and the terminating newline."""
    for field in ("lines", "network", "forwards", "meminfo", "devices"):
        if len(render(data).encode("utf-8")) < LIMIT:
            return data
        data["truncated"] = True
        rows = data.get(field, [])
        if not rows:
            continue
        low, high = 0, len(rows)
        while low < high:
            n = (low + high + 1) // 2
            data[field] = rows[-n:] if field == "lines" else rows[:n]
            if len(render(data).encode("utf-8")) < LIMIT:
                low = n
            else:
                high = n - 1
        data[field] = rows[len(rows) - low:] if field == "lines" else rows[:low]
    if len(render(data).encode("utf-8")) >= LIMIT:
        raise RuntimeError("Result exceeds 64 KiB")
    return data


def error(rid, code, message):
    return {"jsonrpc": "2.0", "id": rid, "error": {"code": code, "message": message}}


def dispatch(request, cli):
    if (not isinstance(request, dict) or request.get("jsonrpc") != "2.0"
            or not isinstance(request.get("method"), str) or not request["method"]
            or ("id" in request and type(request["id"]) not in (str, int))):
        return error(None, -32600, "Invalid request")
    if "id" not in request:
        return None  # Notifications, including initialized, never run a tool.
    rid, method = request["id"], request["method"]
    params = request.get("params", {})
    if not isinstance(params, dict):
        return error(rid, -32602, "Invalid params")
    reply = {"jsonrpc": "2.0", "id": rid}
    if method == "initialize":
        version = params.get("protocolVersion")
        if not isinstance(version, str):
            return error(rid, -32602, "Missing protocolVersion")
        reply["result"] = {"protocolVersion": version if version in VERSIONS else VERSIONS[0],
                           "capabilities": {"tools": {}},
                           "serverInfo": {"name": "slclash-adb", "version": "1.0.0"}}
    elif method == "ping":
        reply["result"] = {}
    elif method == "tools/list":
        reply["result"] = {"tools": TOOLS}
    elif method == "tools/call":
        name = params.get("name")
        try:
            args = validate(name, params.get("arguments", {}))
        except ValueError as exc:
            return error(rid, -32602, str(exc))

        def result(data, failed=False):
            return {"content": [{"type": "text", "text": encode(data)}], "isError": failed}

        try:
            data = Device(cli.adb, cli.serial).call(name, args)
            reply["result"] = result(bounded(data, lambda d: encode({**reply, "result": result(d)})))
        except (OSError, RuntimeError, ValueError) as exc:
            reply["result"] = result({"error": str(exc)[:2048]}, True)
    else:
        return error(rid, -32601, "Method not found")
    return reply


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adb", default="adb")
    parser.add_argument("--serial", type=serial_number)
    parser.add_argument("--self-check", action="store_true")
    cli = parser.parse_args(argv)
    if cli.self_check:
        try:
            print(encode(bounded(Device(cli.adb, cli.serial).call("adb_device_status", {}))))
        except (OSError, RuntimeError, ValueError) as exc:
            print(encode({"error": str(exc)[:4096]}))
            return 1
        return 0
    for line in sys.stdin:
        try:
            request = json.loads(line, parse_constant=reject_constant)
            reply = dispatch(request, cli)
            if reply is None:
                continue
            output = encode(reply)
            if len(output.encode("utf-8")) >= LIMIT:
                output = encode(error(None, -32600, "Response exceeds 64 KiB"))
        except (ValueError, RecursionError):
            output = encode(error(None, -32700, "Parse error"))
        print(output, flush=True)
    return 0


def reject_constant(value):
    raise ValueError(value)


if __name__ == "__main__":
    sys.stdin.reconfigure(encoding="utf-8", errors="replace")
    sys.stdout.reconfigure(encoding="utf-8", newline="\n")
    sys.exit(main())
