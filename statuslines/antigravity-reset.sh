#!/usr/bin/env bash
set -euo pipefail

SETTINGS="${HOME}/.gemini/antigravity-cli/settings.json"

echo "Resetting Antigravity CLI statusline to default..."

if [[ ! -f "$SETTINGS" ]]; then
    echo "No settings file found at $SETTINGS. Nothing to reset."
    exit 0
fi

if command -v python3 &>/dev/null; then
    SETTINGS="$SETTINGS" python3 - <<'PY'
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

try:
    cfg = json.loads(settings_path.read_text(encoding="utf-8"))
except json.JSONDecodeError as exc:
    raise SystemExit(f"Error: refusing to overwrite invalid JSON in {settings_path}: {exc}")
if not isinstance(cfg, dict):
    raise SystemExit(f"Error: expected a JSON object in {settings_path}; leaving it unchanged")

cfg.pop("statusLine", None)
write_atomic(settings_path, json.dumps(cfg, indent=2) + "\n")
PY
elif command -v node &>/dev/null; then
    SETTINGS="$SETTINGS" node -e "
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
        let cfg = {};
        cfg = JSON.parse(fs.readFileSync(p, 'utf8'));
        if (typeof cfg !== 'object' || cfg === null || Array.isArray(cfg)) {
            throw new Error('Expected a JSON object; leaving settings unchanged');
        }
        delete cfg.statusLine;
        writeAtomic(p, JSON.stringify(cfg, null, 2) + '\n');
    "
else
    echo "Error: neither python3 nor node found to edit JSON." >&2
    echo "Manually remove the \"statusLine\" key from $SETTINGS." >&2
    exit 1
fi

echo "Removed statusLine from $SETTINGS"
echo "Restart Antigravity CLI to apply."
