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
from typing import Optional, Tuple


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


def extract_error_detail(proc: subprocess.CompletedProcess) -> str:
    stderr = (proc.stderr or "").strip()
    stdout = (proc.stdout or "").strip()
    detail = stderr or stdout or f"Orca CLI exited with code {proc.returncode}"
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
    return detail


def resolve_active_worktree(orca_bin: str, requested: str) -> Tuple[str, str]:
    """
    When `requested` is empty, 'active', or 'current', Orca CLI's built-in
    `active` selector only checks cwd — which fails when invoked from an
    external app like kaelShot. Query `orca worktree ps --json` instead and
    resolve the truly active Orca workspace (with a recency fallback).
    """
    normalized = requested.strip()
    if normalized and normalized.lower() not in ("active", "current"):
        return normalized, normalized

    try:
        proc = subprocess.run(
            [orca_bin, "worktree", "ps", "--json"],
            capture_output=True,
            text=True,
            timeout=10,
        )
    except subprocess.TimeoutExpired:
        emit(False, error="Timed out querying Orca workspaces. Is Orca running?")
    except Exception as exc:
        emit(False, error=f"Failed to query Orca workspaces: {exc}")

    if proc.returncode != 0:
        emit(False, error=extract_error_detail(proc))

    try:
        payload = json.loads((proc.stdout or "").strip())
        worktrees = payload.get("result", {}).get("worktrees", [])
    except Exception:
        emit(False, error="Could not parse workspace list from `orca worktree ps --json`.")

    if not isinstance(worktrees, list) or not worktrees:
        emit(False, error="No Orca workspaces found. Open a workspace in Orca first.")

    def selector_for(wt: dict) -> Optional[str]:
        addr = wt.get("address")
        if isinstance(addr, dict) and addr.get("worktree"):
            return str(addr["worktree"])
        wt_id = wt.get("worktreeId") or wt.get("id")
        if wt_id:
            s = str(wt_id)
            if s.startswith(("folder:", "id:", "identity:", "path:", "name:", "branch:")):
                return s
            return f"id:{s}"
        path = wt.get("path")
        if path:
            return f"path:{path}"
        return None

    # 1) Prefer the currently active workspace in Orca UI.
    for wt in worktrees:
        if wt.get("isActive") and not wt.get("isArchived"):
            sel = selector_for(wt)
            if sel:
                return sel, str(wt.get("displayName") or sel)

    # 2) Fallback: most recently active non-archived regular workspace (non-botHome).
    regular = [
        wt for wt in worktrees
        if not wt.get("isArchived") and not wt.get("botHome") and selector_for(wt)
    ]
    if regular:
        regular.sort(key=lambda w: w.get("lastActivityAt") or 0, reverse=True)
        chosen = regular[0]
        sel = selector_for(chosen)
        if sel:
            return sel, str(chosen.get("displayName") or sel)

    # 3) Final fallback: any non-archived workspace.
    for wt in worktrees:
        if not wt.get("isArchived"):
            sel = selector_for(wt)
            if sel:
                return sel, str(wt.get("displayName") or sel)

    emit(False, error="No active Orca workspace found. Open a workspace in Orca or specify Target Worktree.")


orca_bin = resolve_orca_binary()
if not orca_bin:
    emit(False, error="Orca CLI not found. Install Orca.app or set 'Custom Orca CLI Path'.")

mode = cfg("mode", "agentLaunch")
requested_worktree = cfg("worktree", "active")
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
    worktree_sel, worktree_label = resolve_active_worktree(orca_bin, requested_worktree)
    cmd = [
        orca_bin,
        "agent",
        "launch",
        "--agent",
        agent,
        "--worktree",
        worktree_sel,
        "--prompt",
        prompt,
        "--json",
    ]
    if focus_orca:
        cmd.append("--focus")
    success_msg = f"Sent screenshot to Orca ({agent} @ {worktree_label})"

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
    worktree_sel, worktree_label = resolve_active_worktree(orca_bin, requested_worktree)
    cmd = [orca_bin, "file", "open", image_path, "--worktree", worktree_sel, "--json"]
    if focus_orca:
        cmd.append("--focus")
    success_msg = f"Opened screenshot in Orca ({worktree_label})"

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

emit(False, error=extract_error_detail(proc))
PY
