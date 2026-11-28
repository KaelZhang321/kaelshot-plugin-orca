#!/usr/bin/env bash
set -euo pipefail

# kaelshot-plugin-orca: Send screenshots from kaelShot directly into Orca.
# Receives capture metadata via KAELSHOT_* environment variables and outputs
# a JSON receipt: {"ok": true, "message": "..."} or {"ok": false, "error": "..."}.

exec /usr/bin/python3 - <<'PY'
import json
import os
import shutil
import subprocess
import sys
from typing import Optional


def emit(ok: bool, message: str = "", error: str = "", copy_to_clipboard: Optional[str] = None) -> None:
    payload = {"ok": ok}
    if message:
        payload["message"] = message
    if error:
        payload["error"] = error
    if copy_to_clipboard:
        payload["copyToClipboard"] = copy_to_clipboard
    print(json.dumps(payload, ensure_ascii=False))
    sys.exit(0 if ok else 1)


image_path = os.environ.get("KAELSHOT_IMAGE_PATH", "").strip()
if not image_path or not os.path.isfile(image_path):
    emit(False, error=f"Screenshot file not found: {image_path}")

config_raw = os.environ.get("KAELSHOT_CONFIG_JSON", "{}")
try:
    config = json.loads(config_raw) if config_raw else {}
except json.JSONDecodeError:
    config = {}


def cfg(key: str, default: str = "") -> str:
    val = config.get(key)
    if val is None:
        return default
    return str(val).strip()


def cfg_bool(key: str, default: bool = False) -> bool:
    raw = cfg(key, "true" if default else "false").lower()
    return raw in ("true", "1", "yes", "on")


def resolve_orca_binary() -> Optional[str]:
    candidates = [
        cfg("orcaBinary"),
        os.environ.get("ORCA_CLI_COMMAND", "").strip(),
        "/Applications/Orca.app/Contents/Resources/bin/orca",
        shutil.which("orca") or "",
    ]
    for candidate in candidates:
        if candidate and os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    return None


orca_bin = resolve_orca_binary()
if not orca_bin:
    emit(False, error="Orca CLI not found. Install Orca.app or set 'Custom Orca CLI Path'.")

mode = cfg("mode", "agentLaunch")
worktree = cfg("worktree", "active") or "active"
agent = cfg("agent", "claude") or "claude"
bot_name = cfg("botName", "")
focus_orca = cfg_bool("focusOrca", True)

prompt_template = cfg("promptTemplate", "Please inspect this screenshot: {{imagePath}}")
prompt = (
    prompt_template
    .replace("{{imagePath}}", image_path)
    .replace("{{appName}}", os.environ.get("KAELSHOT_APP_NAME", ""))
    .replace("{{windowTitle}}", os.environ.get("KAELSHOT_WINDOW_TITLE", ""))
    .replace("{{width}}", os.environ.get("KAELSHOT_IMAGE_WIDTH", ""))
    .replace("{{height}}", os.environ.get("KAELSHOT_IMAGE_HEIGHT", ""))
    .replace("{{ocrText}}", os.environ.get("KAELSHOT_OCR_TEXT", ""))
)

if mode == "agentLaunch":
    cmd = [orca_bin, "agent", "launch", "--agent", agent, "--worktree", worktree, "--prompt", prompt, "--json"]
    if focus_orca:
        cmd.append("--focus")
    success_msg = f"Sent screenshot to Orca ({agent} @ {worktree})"

elif mode == "botMail":
    if not bot_name:
        emit(False, error="Please configure 'Orca Bot Name' before using Bot Mail mode.")
    target = bot_name if bot_name.startswith("bot:") else f"bot:{bot_name}"
    cmd = [
        orca_bin,
        "orchestration",
        "send",
        "--to",
        target,
        "--subject",
        "Screenshot from kaelShot",
        "--body",
        prompt,
        "--file",
        image_path,
        "--type",
        "handoff",
        "--json",
    ]
    success_msg = f"Sent screenshot attachment to Orca {target}"

elif mode == "fileOpen":
    cmd = [orca_bin, "file", "open", image_path, "--worktree", worktree, "--json"]
    if focus_orca:
        cmd.append("--focus")
    success_msg = f"Opened screenshot in Orca ({worktree})"

else:
    emit(False, error=f"Unsupported Orca plugin mode: {mode}")

try:
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=18)
except subprocess.TimeoutExpired:
    emit(False, error="Orca CLI timed out while delivering screenshot.")
except Exception as exc:
    emit(False, error=f"Failed to launch Orca CLI: {exc}")

if proc.returncode == 0:
    emit(True, message=success_msg)

stderr = (proc.stderr or "").strip()
stdout = (proc.stdout or "").strip()
detail = stderr or stdout or f"Orca CLI exited with code {proc.returncode}"
# Extract concise JSON error message if Orca returned structured JSON error.
for candidate in (stdout, stderr):
    if candidate.startswith("{") and candidate.endswith("}"):
        try:
            parsed = json.loads(candidate)
            err_obj = parsed.get("error")
            if isinstance(err_obj, dict) and err_obj.get("message"):
                detail = str(err_obj["message"])
            elif isinstance(err_obj, str):
                detail = err_obj
        except Exception:
            pass
emit(False, error=detail)
PY
