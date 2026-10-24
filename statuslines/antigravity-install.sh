#!/usr/bin/env bash
set -euo pipefail

REPO_RAW="https://raw.githubusercontent.com/bradsec/vibespec/main"
HOOK_DEST="${HOME}/.gemini/antigravity-cli/statusline.js"
SETTINGS="${HOME}/.gemini/antigravity-cli/settings.json"

echo "Installing Antigravity CLI statusline..."
mkdir -p "$(dirname "$HOOK_DEST")"

LOCAL_JS="$(dirname "${BASH_SOURCE[0]}")/antigravity-statusline.js"
# Stage beside the destination and rename into place, so a failed or
# truncated download never replaces a working formatter.
# The staged copy keeps its .js name, which node --check requires.
HOOK_TMP_DIR="$(mktemp -d "${HOOK_DEST}.XXXXXX")"
trap 'rm -rf "$HOOK_TMP_DIR"' EXIT
HOOK_TMP="$HOOK_TMP_DIR/$(basename "$HOOK_DEST")"
if [[ -f "$LOCAL_JS" ]]; then
    cp "$LOCAL_JS" "$HOOK_TMP"
elif command -v curl &>/dev/null; then
    curl -fsSL "${REPO_RAW}/statuslines/antigravity-statusline.js" -o "$HOOK_TMP"
elif command -v wget &>/dev/null; then
    wget -qO "$HOOK_TMP" "${REPO_RAW}/statuslines/antigravity-statusline.js"
else
    echo "Error: neither curl nor wget found and no local copy available." >&2
    exit 1
fi
if command -v node &>/dev/null && ! node --check "$HOOK_TMP"; then
    echo "Error: downloaded formatter failed a syntax check; kept $HOOK_DEST unchanged." >&2
    exit 1
fi

chmod +x "$HOOK_TMP"
mv -f "$HOOK_TMP" "$HOOK_DEST"
echo "Installed: $HOOK_DEST"

# Embed the absolute node path so the statusline works under the non-login
# shell Antigravity CLI uses to run it, where an nvm-managed node is not on PATH.
NODE_BIN="$(command -v node 2>/dev/null || true)"
# Single quotes keep shell metacharacters in installation paths literal.
shell_quote() {
    local value="${1//\'/\'\\\'\'}"
    printf "'%s'" "$value"
}
if [[ -n "$NODE_BIN" ]]; then
    STATUSLINE_CMD="$(shell_quote "$NODE_BIN") $(shell_quote "$HOOK_DEST")"
else
    STATUSLINE_CMD="node $(shell_quote "$HOOK_DEST")"
    echo ""
    echo "Warning: node not found on PATH."
    echo "The statusline runs via node. Install Node.js (e.g. via nvm) and make sure"
    echo "it is on PATH for the shell Antigravity CLI launches, then re-run this"
    echo "installer to embed the absolute node path. Writing the configuration anyway."
fi

mkdir -p "$(dirname "$SETTINGS")"
if command -v python3 &>/dev/null; then
    SETTINGS="$SETTINGS" STATUSLINE_CMD="$STATUSLINE_CMD" python3 - <<'PY'
import json
import os
import tempfile
from pathlib import Path

def write_atomic(path, text):
    target = Path(os.path.realpath(path))
    mode = target.stat().st_mode & 0o777 if target.exists() else 0o600
    fd, tmp = tempfile.mkstemp(dir=target.parent, prefix=target.name + ".", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        os.chmod(tmp, mode)
        os.replace(tmp, target)
    except BaseException:
        os.unlink(tmp)
        raise

settings_path = Path(os.environ["SETTINGS"])
statusline_cmd = os.environ["STATUSLINE_CMD"]

cfg = {}
if settings_path.exists():
    try:
        cfg = json.loads(settings_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise SystemExit(f"Error: refusing to overwrite invalid JSON in {settings_path}: {exc}")
if not isinstance(cfg, dict):
    raise SystemExit(f"Error: expected a JSON object in {settings_path}; leaving it unchanged")

cfg["statusLine"] = {
    "type": "command",
    "command": statusline_cmd,
}

write_atomic(settings_path, json.dumps(cfg, indent=2) + "\n")
PY
    echo "Updated: $SETTINGS"
elif [[ -n "$NODE_BIN" ]]; then
    SETTINGS="$SETTINGS" STATUSLINE_CMD="$STATUSLINE_CMD" node -e "
        const fs = require('fs');
        const path = require('path');
        const writeAtomic = (file, text) => {
            let target = file;
            try { target = fs.realpathSync(file); } catch (e) { /* new file */ }
            let mode = 0o600;
            try { mode = fs.statSync(target).mode & 0o777; } catch (e) { /* new file */ }
            const tmp = path.join(path.dirname(target), '.' + path.basename(target) + '.' + process.pid + '.tmp');
            fs.writeFileSync(tmp, text, { mode });
            try { fs.renameSync(tmp, target); } catch (e) { fs.rmSync(tmp, { force: true }); throw e; }
        };
        const p = process.env.SETTINGS;
        const cmd = process.env.STATUSLINE_CMD;
        let cfg = {};
        if (fs.existsSync(p)) cfg = JSON.parse(fs.readFileSync(p, 'utf8'));
        if (typeof cfg !== 'object' || cfg === null || Array.isArray(cfg)) {
            throw new Error('Expected a JSON object; leaving settings unchanged');
        }
        cfg.statusLine = { type: 'command', command: cmd };
        writeAtomic(p, JSON.stringify(cfg, null, 2) + '\n');
    "
    echo "Updated: $SETTINGS"
else
    echo ""
    echo "Warning: neither python3 nor node found to edit JSON."
    echo "Add to ${SETTINGS}:"
    echo "  \"statusLine\": {\"type\": \"command\", \"command\": \"${STATUSLINE_CMD}\"}"
fi

echo ""
echo "Restart Antigravity CLI to activate the statusline."
