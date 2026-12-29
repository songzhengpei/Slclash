#!/usr/bin/env bash
set -euo pipefail

APK="${1:-build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk}"
PKG="${2:-com.slclash.app.dev}"
OUT_DIR="build/emulator-smoke"
LOGCAT_FILE="$OUT_DIR/logcat.txt"
EXIT_INFO_FILE="$OUT_DIR/exit_info.txt"
SERVICES_FILE="$OUT_DIR/services.txt"
SUMMARY_FILE="$OUT_DIR/summary.txt"

mkdir -p "$OUT_DIR"
: > "$SERVICES_FILE"
: > "$SUMMARY_FILE"

FAILURES=0
SUMMARY_NOTES=()
FINALIZED=0

record_note() { echo "[SMOKE] $*"; SUMMARY_NOTES+=("$*"); }
record_fail() { echo "[SMOKE][FAIL] $*" >&2; SUMMARY_NOTES+=("FAIL: $*"); FAILURES=$((FAILURES + 1)); }

collect_diagnostics() {
  adb logcat -d > "$LOGCAT_FILE" 2>&1 || true
  adb shell dumpsys activity exit-info "$PKG" > "$EXIT_INFO_FILE" 2>&1 || true
  { echo "=== Final Services Snapshot ==="; adb shell dumpsys activity services "$PKG" 2>&1 || true; } >> "$SERVICES_FILE"
}

write_summary() {
  {
    echo "APK=$APK"
    echo "PKG=$PKG"
    echo "FAILURES=$FAILURES"
    for line in "${SUMMARY_NOTES[@]}"; do echo "$line"; done
  } > "$SUMMARY_FILE"
  cat "$SUMMARY_FILE"
}

on_exit() {
  local rc=$?
  adb shell dumpsys deviceidle unforce >/dev/null 2>&1 || true
  adb shell dumpsys battery reset >/dev/null 2>&1 || true
  adb shell svc wifi enable >/dev/null 2>&1 || true
  if [[ "$FINALIZED" -eq 0 ]]; then
    if [[ "$rc" -ne 0 && "$FAILURES" -eq 0 ]]; then
      SUMMARY_NOTES+=("FAIL: script exited early with status $rc")
      FAILURES=$((FAILURES + 1))
    fi
    collect_diagnostics
    write_summary
  fi
}
trap on_exit EXIT

logcat_cursor() {
  adb logcat -d -s flutter:I Phase4Lifecycle:I 2>/dev/null | wc -l | tr -d ' '
}

poll_logcat_pattern() {
  local pattern="$1" timeout_s="${2:-30}" since_line="${3:-0}" i=0 chunk
  while [[ "$i" -lt "$timeout_s" ]]; do
    chunk="$(adb logcat -d -s flutter:I Phase4Lifecycle:I 2>/dev/null | tail -n "+$((since_line + 1))" || true)"
    if grep -E "$pattern" <<< "$chunk" >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
    i=$((i + 1))
  done
  return 1
}

wait_logcat_pattern() {
  local pattern="$1" timeout_s="${2:-30}" since_line="${3:-0}"
  if poll_logcat_pattern "$pattern" "$timeout_s" "$since_line"; then
    return 0
  fi
  record_fail "Timeout (${timeout_s}s) waiting for pattern: $pattern"
  return 1
}

dispatch_cmd() {
  local cmd="$1"; shift
  adb shell am start -n "$PKG/com.follow.clash.HostActivity" --es phase4_cmd "$cmd" "$@" >/dev/null
}

run_cmd_wait() {
  local pattern="$1" timeout_s="$2" cmd="$3"; shift 3
  local c; c="$(logcat_cursor)"
  dispatch_cmd "$cmd" "$@"
  wait_logcat_pattern "$pattern" "$timeout_s" "$c"
}

maybe_accept_vpn_dialog() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
  local xml; xml="$(adb shell cat /sdcard/ui.xml 2>/dev/null || true)"
  [[ "$xml" == *"com.android.vpndialogs"* ]] || return 0
  record_note "Detected com.android.vpndialogs prompt, accepting"
  local coords
  coords="$(python3 -c '
import re, sys
xml = sys.stdin.read()
for pat in (
    r"resource-id=\"android:id/button1\"[^>]*bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"",
    r"text=\"(?:OK|Allow|确定)\"[^>]*bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"",
):
    m = re.search(pat, xml)
    if m:
        x1, y1, x2, y2 = map(int, m.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        sys.exit(0)
' <<< "$xml" || true)"
  if [[ -n "$coords" ]]; then
    local x y; read -r x y <<< "$coords"
    adb shell input tap "$x" "$y" || true
  else
    adb shell input keyevent KEYCODE_DPAD_RIGHT || true
    adb shell input keyevent KEYCODE_ENTER || true
  fi
}

record_services_snapshot() {
  local label="$1" require_vpn="${2:-0}" out
  out="$(adb shell dumpsys activity services "$PKG" 2>&1 || true)"
  { echo "=== $label ==="; echo "$out"; } >> "$SERVICES_FILE"
  if [[ "$require_vpn" -eq 1 ]] && ! grep -q "VpnService" <<< "$out"; then
    record_fail "VpnService not active at: $label"
  fi
}

start_vpn_and_wait() {
  local label="$1" c
  c="$(logcat_cursor)"
  dispatch_cmd vpn_action --es action start
  sleep 2
  maybe_accept_vpn_dialog
  wait_logcat_pattern "tun_operational" 30 "$c"
  record_services_snapshot "$label" 1
}

run_net_probe_with_retry() {
  local label="$1" attempts="${2:-3}" attempt=1 c
  while [[ "$attempt" -le "$attempts" ]]; do
    c="$(logcat_cursor)"
    dispatch_cmd smoke_net_probe
    if poll_logcat_pattern "mark=smoke_net_probe.*ok=true" 20 "$c"; then
      record_note "Net probe OK ($label, attempt=$attempt)"
      return 0
    fi
    if [[ "$attempt" -lt "$attempts" ]]; then
      sleep 3
    fi
    attempt=$((attempt + 1))
  done
  record_fail "Net probe failed after ${attempts} attempts ($label)"
  return 1
}

tun_http_probe() {
  local label="$1" resp
  resp="$(adb shell 'printf "GET /generate_204 HTTP/1.1\r\nHost: connectivitycheck.gstatic.com\r\nConnection: close\r\n\r\n" | toybox nc -w 5 connectivitycheck.gstatic.com 80 2>/dev/null | head -n 1' 2>/dev/null | tr -d '\r' || true)"
  record_note "TUN probe ($label): ${resp:-unavailable}"
}

# 1. Verify device, print properties, install APK
adb wait-for-device
[[ "$(adb get-state | tr -d '\r')" == "device" ]] || { record_fail "adb device not ready"; exit 1; }
sdk="$(adb shell getprop ro.build.version.sdk | tr -d '\r')"
abilist="$(adb shell getprop ro.product.cpu.abilist | tr -d '\r')"
record_note "Device ready: ro.build.version.sdk=$sdk ro.product.cpu.abilist=$abilist"
test -f "$APK"
adb install -r -g "$APK"

# 2. Grant runtime permissions & VPN appop
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS || true
adb shell appops set "$PKG" ACTIVATE_VPN allow || true

# 3. Clear logcat before scenarios
adb logcat -c

# Scenario 1: Cold Start + Seed Smoke Profile + Start -> Stop -> Start
record_note "Scenario 1: Cold start + smoke profile + Start/Stop/Start"
c="$(logcat_cursor)"
adb shell am start -n "$PKG/com.follow.clash.HostActivity" >/dev/null
wait_logcat_pattern "mark=nav_listener_ready" 45 "$c"
run_cmd_wait "mark=nav_pong" 15 ping
run_cmd_wait "mark=smoke_profile_ready" 30 smoke_profile
start_vpn_and_wait "scenario1_first_start"
run_cmd_wait "mark=vpn_action_complete.*flutter_is_start=false|new_state=STOPPED" 20 vpn_action --es action stop
start_vpn_and_wait "scenario1_second_start"

# Scenario 2: Page Navigation while VPN Running
record_note "Scenario 2: Page navigation while VPN running"
dispatch_cmd navigate --es page proxies; sleep 2
dispatch_cmd navigate --es page profiles; sleep 2
dispatch_cmd navigate --es page tools; sleep 2
dispatch_cmd navigate --es page dashboard
run_cmd_wait "mark=nav_pong" 15 ping || true

# Scenario 2b: Live VPN Settings Reconfigure (exercises stop->immediate-start service reuse)
record_note "Scenario 2b: Live VPN settings reconfigure (systemProxy toggle)"
c="$(logcat_cursor)"
dispatch_cmd settings_probe --es op set --es field systemProxy --es value false
sleep 6
record_services_snapshot "scenario2b_after_reconfigure" 1
dispatch_cmd settings_probe --es op restore
sleep 4

# Scenario 3: Issue #41 — Hide from Recents + Home
record_note "Scenario 3: Hide from recents + Home"
run_cmd_wait "mark=smoke_task_policy" 15 task_policy --es hidden true --es keep false || true
adb shell input keyevent KEYCODE_HOME
sleep 6
record_services_snapshot "scenario3_after_home" 1
adb shell am start -n "$PKG/com.follow.clash.HostActivity" >/dev/null
sleep 2
run_cmd_wait "mark=smoke_task_policy" 15 task_policy --es hidden false --es keep false || true

# Scenario 4a: Keep VPN On Task Removed (keep=true) + REAL finishAndRemoveTask -> onTaskRemoved
record_note "Scenario 4a: keep=true + finishAndRemoveTask -> verify onTaskRemoved ignored & VPN alive"
run_cmd_wait "mark=vpn_flutter_state" 15 vpn_dump
run_cmd_wait "mark=smoke_task_policy" 15 task_policy --es hidden false --es keep true
c="$(logcat_cursor)"
dispatch_cmd remove_task
wait_logcat_pattern "mark=vpn_task_removed.*phase=ignored_keep_vpn_setting" 15 "$c"
for t in 2 6 10; do
  if [[ "$t" -gt 2 ]]; then sleep 4; else sleep 2; fi
  pid_now="$(adb shell pidof "$PKG" | tr -d '\r' || true)"
  record_note "Scenario 4a T+${t}s pid=${pid_now:-none}"
  record_services_snapshot "scenario4a_T+${t}s_pid=${pid_now:-none}" 1
done

# Scenario 4b: OEM process kill (kill -9) with keep=true -> START_STICKY -> Reopen -> Start (Bug A & B)
record_note "Scenario 4b: keep=true + process kill (SIGKILL) -> START_STICKY -> Reopen -> Start"
pid_before="$(adb shell pidof "$PKG" | tr -d '\r' || true)"
record_note "Scenario 4b pre-kill pid=${pid_before:-none}"
if [[ -n "$pid_before" ]]; then
  adb shell run-as "$PKG" kill -9 "$pid_before" || true
fi
sleep 6
pid_after_kill="$(adb shell pidof "$PKG" | tr -d '\r' || true)"
record_note "Scenario 4b post-kill T+6s pid=${pid_after_kill:-none}"
record_services_snapshot "scenario4b_post_kill_T+6s_pid=${pid_after_kill:-none}" 0
c="$(logcat_cursor)"
adb shell am start -n "$PKG/com.follow.clash.HostActivity" >/dev/null
wait_logcat_pattern "mark=nav_listener_ready" 45 "$c"
run_cmd_wait "mark=nav_pong" 15 ping
run_cmd_wait "mark=smoke_profile_ready" 30 smoke_profile
# Start (or confirm already running if START_STICKY restored it) and verify VpnService is active
c="$(logcat_cursor)"
dispatch_cmd vpn_action --es action start
sleep 2
maybe_accept_vpn_dialog
wait_logcat_pattern "tun_operational|mark=vpn_action_complete.*flutter_is_start=true" 30 "$c"
record_services_snapshot "scenario4b_after_reopen_start" 1

# Scenario 4c: Default contract (keep=false, hidden=false) + REAL finishAndRemoveTask -> VPN stops cleanly
record_note "Scenario 4c: default keep=false + finishAndRemoveTask -> verify VPN stops cleanly"
run_cmd_wait "mark=smoke_task_policy" 15 task_policy --es hidden false --es keep false
c="$(logcat_cursor)"
dispatch_cmd remove_task
wait_logcat_pattern "mark=vpn_task_removed.*phase=stop_complete" 20 "$c"
sleep 2
record_services_snapshot "scenario4c_after_default_remove" 0
if adb shell dumpsys activity services "$PKG" 2>&1 | grep -q "VpnService"; then
  record_fail "VpnService still active after default (keep=false) task removal"
fi

# Reopen app after Scenario 4c default task removal to start Scenarios 5-9
record_note "Reopening HostActivity for Scenarios 5-9"
c="$(logcat_cursor)"
adb shell am start -n "$PKG/com.follow.clash.HostActivity" >/dev/null
wait_logcat_pattern "mark=nav_listener_ready" 45 "$c"
run_cmd_wait "mark=nav_pong" 15 ping
run_cmd_wait "mark=smoke_profile_ready" 30 smoke_profile
start_vpn_and_wait "scenario5_initial_start"

# Scenario 5: Real Network Handover (Wi-Fi disable -> enable) + Connectivity Check
record_note "Scenario 5: Live network handover (svc wifi disable/enable) + connectivity"
run_net_probe_with_retry "scenario5_pre_handover" 3
tun_http_probe "scenario5_pre_handover"
c="$(logcat_cursor)"
adb shell svc wifi disable
wait_logcat_pattern "mark=network_callback.*callback=lost" 20 "$c"
sleep 3
c2="$(logcat_cursor)"
adb shell svc wifi enable
wait_logcat_pattern "mark=network_callback.*callback=(available|link_properties)" 30 "$c2"
wait_logcat_pattern "mark=core_update_dns" 30 "$c"
sleep 3
record_services_snapshot "scenario5_after_wifi_handover" 1
run_net_probe_with_retry "scenario5_post_handover" 4
tun_http_probe "scenario5_post_handover"

# Scenario 6: Real Selector Proxy Switch (no bounce-back) + Live Profile Hot-Switch A <-> B
record_note "Scenario 6: Selector proxy switch + live profile hot-switch A <-> B"
run_cmd_wait "mark=smoke_profile_ready.*variant=a" 30 smoke_profile --es variant a
record_services_snapshot "scenario6_profile_a" 1
run_cmd_wait "mark=smoke_group_state.*group=SmokeGroupA.*runtime_now=DIRECT" 15 smoke_group_state --es group SmokeGroupA
run_cmd_wait "mark=proxy_select_named.*group=SmokeGroupA.*proxy=REJECT.*applied=true" 15 select_named --es group SmokeGroupA --es proxy REJECT
sleep 3
run_cmd_wait "mark=smoke_group_state.*group=SmokeGroupA.*runtime_now=REJECT.*selected_map=REJECT" 15 smoke_group_state --es group SmokeGroupA
sleep 2
run_cmd_wait "mark=smoke_group_state.*group=SmokeGroupA.*runtime_now=REJECT.*selected_map=REJECT" 15 smoke_group_state --es group SmokeGroupA
run_cmd_wait "mark=proxy_select_named.*group=SmokeGroupA.*proxy=DIRECT.*applied=true" 15 select_named --es group SmokeGroupA --es proxy DIRECT
sleep 3
run_cmd_wait "mark=smoke_group_state.*group=SmokeGroupA.*runtime_now=DIRECT.*selected_map=DIRECT" 15 smoke_group_state --es group SmokeGroupA
run_cmd_wait "mark=smoke_profile_ready.*variant=b" 30 smoke_profile --es variant b
record_services_snapshot "scenario6_profile_b" 1
run_cmd_wait "mark=smoke_group_state.*group=SmokeGroupB.*runtime_now=REJECT" 15 smoke_group_state --es group SmokeGroupB
run_cmd_wait "mark=proxy_select_named.*group=SmokeGroupB.*proxy=DIRECT.*applied=true" 15 select_named --es group SmokeGroupB --es proxy DIRECT
sleep 3
run_cmd_wait "mark=smoke_group_state.*group=SmokeGroupB.*runtime_now=DIRECT.*selected_map=DIRECT" 15 smoke_group_state --es group SmokeGroupB
run_cmd_wait "mark=smoke_profile_ready.*variant=a" 30 smoke_profile --es variant a
record_services_snapshot "scenario6_profile_a_return" 1
run_cmd_wait "mark=smoke_group_state.*group=SmokeGroupA.*runtime_now=DIRECT" 15 smoke_group_state --es group SmokeGroupA

# Scenario 7: Proxy-only Mode (vpn.enable=false -> CommonService)
record_note "Scenario 7: Proxy-only mode (vpn.enable=false -> CommonService)"
run_cmd_wait "mark=vpn_action_complete.*flutter_is_start=false|new_state=STOPPED" 20 vpn_action --es action stop
sleep 2
run_cmd_wait "mark=smoke_vpn_mode.*vpn_enable=false.*effective_vpn_enable=false" 15 smoke_vpn_mode --es enable false
sleep 1
run_cmd_wait "mark=vpn_action_complete.*flutter_is_start=true" 30 vpn_action --es action start
sleep 2
svc_out="$(adb shell dumpsys activity services "$PKG" 2>&1 || true)"
{ echo "=== scenario7_common_service ==="; echo "$svc_out"; } >> "$SERVICES_FILE"
if ! grep -q "CommonService" <<< "$svc_out"; then
  record_fail "CommonService not active in proxy-only mode (Scenario 7)"
fi
if grep -q "VpnService" <<< "$svc_out"; then
  record_fail "VpnService unexpectedly active in proxy-only mode (Scenario 7)"
fi
if adb shell dumpsys window windows 2>/dev/null | grep -q "com.android.vpndialogs"; then
  record_fail "VPN consent dialog unexpectedly shown in proxy-only mode (Scenario 7)"
fi
run_net_probe_with_retry "scenario7_proxy_only" 3
run_cmd_wait "mark=vpn_action_complete.*flutter_is_start=false|new_state=STOPPED" 20 vpn_action --es action stop
sleep 2
if adb shell dumpsys activity services "$PKG" 2>&1 | grep -q "CommonService"; then
  record_fail "CommonService still active after stop (Scenario 7)"
fi
run_cmd_wait "mark=smoke_vpn_mode.*vpn_enable=true.*effective_vpn_enable=true" 15 smoke_vpn_mode --es enable true
sleep 1
start_vpn_and_wait "scenario7_restored_vpn"

# Scenario 8: External Entry (TempActivity STOP/TOGGLE + DeepLink ACTION_VIEW)
record_note "Scenario 8: TempActivity STOP/TOGGLE + DeepLink ACTION_VIEW"
c="$(logcat_cursor)"
dispatch_cmd quick_action --es action STOP
wait_logcat_pattern "mark=vpn_quick_action.*action=STOP" 15 "$c"
wait_logcat_pattern "mark=vpn_state_transition.*new_state=STOPPED" 20 "$c"
sleep 2
if adb shell dumpsys activity services "$PKG" 2>&1 | grep -q "VpnService"; then
  record_fail "VpnService still active after TempActivity STOP (Scenario 8)"
fi
c="$(logcat_cursor)"
dispatch_cmd quick_action --es action TOGGLE
wait_logcat_pattern "mark=vpn_quick_action.*action=TOGGLE" 15 "$c"
sleep 2
maybe_accept_vpn_dialog
wait_logcat_pattern "tun_operational" 30 "$c"
record_services_snapshot "scenario8_toggle_start" 1
c="$(logcat_cursor)"
dispatch_cmd quick_action --es action TOGGLE
wait_logcat_pattern "mark=vpn_quick_action.*action=TOGGLE" 15 "$c"
wait_logcat_pattern "mark=vpn_state_transition.*new_state=STOPPED" 20 "$c"
sleep 2
if adb shell dumpsys activity services "$PKG" 2>&1 | grep -q "VpnService"; then
  record_fail "VpnService still active after TempActivity TOGGLE stop (Scenario 8)"
fi
c="$(logcat_cursor)"
dispatch_cmd quick_action --es action TOGGLE
wait_logcat_pattern "mark=vpn_quick_action.*action=TOGGLE" 15 "$c"
sleep 2
maybe_accept_vpn_dialog
wait_logcat_pattern "tun_operational" 30 "$c"
record_services_snapshot "scenario8_toggle_restart" 1
c="$(logcat_cursor)"
adb shell "am start -a android.intent.action.VIEW -d 'clash://install-config?url=https%3A%2F%2Fexample.com%2Fsmoke.yaml&name=DeepLinkSmoke' '$PKG'" >/dev/null
wait_logcat_pattern "mark=deep_link_received.*scheme=clash.*host=install-config.*valid=true" 15 "$c"
sleep 1
run_cmd_wait "mark=smoke_dismiss_dialog.*popped=true" 15 smoke_dismiss_dialog
c="$(logcat_cursor)"
adb shell "am start -a android.intent.action.VIEW -d 'clash://install-config?url=not-a-valid-url' '$PKG'" >/dev/null
wait_logcat_pattern "mark=deep_link_received.*scheme=clash.*host=install-config.*valid=false" 15 "$c"
run_cmd_wait "mark=nav_pong" 15 ping
record_services_snapshot "scenario8_after_deeplink" 1

# Scenario 9: Screen Off / Doze Idle / Wakeup
record_note "Scenario 9: Screen off + Doze force-idle + Wakeup"
record_services_snapshot "scenario9_before_doze" 1
adb shell dumpsys battery unplug >/dev/null 2>&1 || true
c="$(logcat_cursor)"
adb shell input keyevent KEYCODE_SLEEP
wait_logcat_pattern "mark=screen_state.*screen_on=false" 15 "$c"
adb shell dumpsys deviceidle force-idle >/dev/null 2>&1 || true
wait_logcat_pattern "mark=device_idle_state.*device_idle=true" 15 "$c"
wait_logcat_pattern "mark=core_suspend_requested.*value=true" 15 "$c"
sleep 5
record_services_snapshot "scenario9_during_doze" 1
c="$(logcat_cursor)"
adb shell dumpsys deviceidle unforce >/dev/null 2>&1 || true
adb shell dumpsys battery reset >/dev/null 2>&1 || true
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard >/dev/null 2>&1 || true
wait_logcat_pattern "mark=screen_state.*screen_on=true" 15 "$c"
wait_logcat_pattern "mark=core_suspend_requested.*value=false" 15 "$c"
record_services_snapshot "scenario9_after_wakeup" 1
run_net_probe_with_retry "scenario9_post_wakeup" 3

# Scenario 10: Profile Overwrite E2E (Added Rules Order + QuickJS + Stacked 3 Layers + yamlPatch + GeoX + UA)
record_note "Scenario 10: Profile overwrite E2E (rules order, QuickJS, stacked 3 layers, yamlPatch, geox-url, global-ua)"
run_cmd_wait "mark=smoke_overwrite_result.*ok=true.*rules_order_ok=true.*quickjs_ok=true.*quickjs_error_ok=true.*stacked_ok=true.*yaml_patch_ok=true.*geox_ok=true.*global_ua_ok=true" 60 smoke_overwrite

# 11. Forensics & Hard Gate
record_note "Collecting diagnostics and checking crash gate"
collect_diagnostics
crash_report="$(python3 - "$PKG" "$LOGCAT_FILE" "$EXIT_INFO_FILE" <<'PY'
import re, sys
pkg, log_path, exit_path = sys.argv[1:4]
lines = open(log_path, encoding="utf-8", errors="replace").read().splitlines()
hits = []
block_pats = [
    ("FATAL EXCEPTION", 6), ("Fatal signal", 12),
    ("ForegroundServiceDidNotStartInTimeException", 8), ("RemoteServiceException", 8),
]
for i, line in enumerate(lines):
    if f"ANR in {pkg}" in line:
        hits.append(f"logcat:{i+1}: {line.strip()}")
    for label, win in block_pats:
        if label in line:
            window = "\n".join(lines[max(0, i - 2):min(len(lines), i + win)])
            if pkg in window:
                hits.append(f"logcat:{i+1} ({label}): {line.strip()}")
exit_text = open(exit_path, encoding="utf-8", errors="replace").read()
for m in re.finditer(r"reason=(?:\d+ \()?(CRASH_NATIVE|CRASH|ANR)\b", exit_text):
    hits.append(f"exit-info: {m.group(0)}")
for m in re.finditer(r"reason=\d+ \(EXIT_SELF\)[^\n]*status=[1-9]\d*", exit_text):
    hits.append(f"exit-info: {m.group(0)}")
print("\n".join(hits))
PY
)"
if [[ -n "$crash_report" ]]; then
  while IFS= read -r hit; do [[ -n "$hit" ]] && record_fail "Crash indicator: $hit"; done <<< "$crash_report"
else
  record_note "Crash gate clean (0 crash/ANR indicators for $PKG)"
fi

FINALIZED=1
write_summary
[[ "$FAILURES" -eq 0 ]]
