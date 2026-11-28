#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# 1. Validate manifest.json structure & i18n
/usr/bin/python3 - "$ROOT_DIR/manifest.json" <<'PY'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    m = json.load(f)
assert m["schemaVersion"] == 1
assert m["id"] == "com.kaelzhang.kaelshot.plugin.orca"
assert m["runner"]["type"] == "executable"
assert m["runner"]["command"] == "run.sh"
keys = [field["key"] for field in m["configSchema"]]
for required in ("mode", "worktree", "agent", "botName", "promptTemplate", "focusOrca"):
    assert required in keys, f"Missing config field: {required}"
assert "zh-Hans" in m.get("i18n", {}), "Missing zh-Hans i18n block"
assert "zh-Hant" in m.get("i18n", {}), "Missing zh-Hant i18n block"
print("PASS: manifest.json schema & i18n valid")
PY

# 2. Create mock orca CLI & fake PNG image
MOCK_ORCA="$TMP_DIR/mock-orca"
ARGS_LOG="$TMP_DIR/args.log"
cat > "$MOCK_ORCA" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "worktree" && "${2:-}" == "ps" ]]; then
  cat <<'JSON'
{
  "ok": true,
  "result": {
    "worktrees": [
      {
        "displayName": "Other",
        "isActive": false,
        "isArchived": false,
        "botHome": false,
        "lastActivityAt": 100,
        "address": { "worktree": "identity:wt2:local:other-ws" }
      },
      {
        "displayName": "Build",
        "isActive": true,
        "isArchived": false,
        "botHome": false,
        "lastActivityAt": 200,
        "address": { "worktree": "identity:wt2:local:active-ws" }
      }
    ]
  }
}
JSON
  exit 0
fi
printf '%s\n' "$@" > "${MOCK_ARGS_LOG}"
echo '{"ok": true}'
EOF
chmod +x "$MOCK_ORCA"

SAMPLE_IMG="$TMP_DIR/sample.png"
printf '\x89PNG\r\n\x1a\n' > "$SAMPLE_IMG"

# 3. Test agentLaunch mode with active worktree resolution from outside any workspace
OUT="$(cd "$TMP_DIR" && MOCK_ARGS_LOG="$ARGS_LOG" \
  KAELSHOT_IMAGE_PATH="$SAMPLE_IMG" \
  KAELSHOT_APP_NAME="Safari" \
  KAELSHOT_CONFIG_JSON="{\"mode\":\"agentLaunch\",\"worktree\":\"active\",\"agent\":\"claude\",\"focusOrca\":\"true\",\"orcaBinary\":\"$MOCK_ORCA\",\"promptTemplate\":\"Check {{appName}}: {{imagePath}}\"}" \
  "$ROOT_DIR/run.sh")"
echo "$OUT" | grep -q '"ok": true'
echo "$OUT" | grep -q 'Build'
grep -q "^agent$" "$ARGS_LOG"
grep -q "^launch$" "$ARGS_LOG"
grep -q "^identity:wt2:local:active-ws$" "$ARGS_LOG"
grep -q "Check Safari: $SAMPLE_IMG" "$ARGS_LOG"
grep -q "^--focus$" "$ARGS_LOG"
echo "PASS: agentLaunch mode (active workspace auto-resolved)"

# 4. Test botMail mode
OUT="$(MOCK_ARGS_LOG="$ARGS_LOG" \
  KAELSHOT_IMAGE_PATH="$SAMPLE_IMG" \
  KAELSHOT_CONFIG_JSON="{\"mode\":\"botMail\",\"botName\":\"reviewer\",\"orcaBinary\":\"$MOCK_ORCA\"}" \
  "$ROOT_DIR/run.sh")"
echo "$OUT" | grep -q '"ok": true'
grep -q "^orchestration$" "$ARGS_LOG"
grep -q "^bot:reviewer$" "$ARGS_LOG"
grep -q "^--file$" "$ARGS_LOG"
grep -q "^$SAMPLE_IMG$" "$ARGS_LOG"
echo "PASS: botMail mode"

# 5. Test fileOpen mode with explicit selector
OUT="$(MOCK_ARGS_LOG="$ARGS_LOG" \
  KAELSHOT_IMAGE_PATH="$SAMPLE_IMG" \
  KAELSHOT_CONFIG_JSON="{\"mode\":\"fileOpen\",\"worktree\":\"branch:main\",\"focusOrca\":\"false\",\"orcaBinary\":\"$MOCK_ORCA\"}" \
  "$ROOT_DIR/run.sh")"
echo "$OUT" | grep -q '"ok": true'
grep -q "^file$" "$ARGS_LOG"
grep -q "^open$" "$ARGS_LOG"
grep -q "^branch:main$" "$ARGS_LOG"
! grep -q "^--focus$" "$ARGS_LOG"
echo "PASS: fileOpen mode"

echo "ALL PLUGIN TESTS PASSED"
