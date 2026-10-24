#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Installers honor these over HOME. Claude Code exports CLAUDE_CONFIG_DIR, so
# tests run from inside it would otherwise edit the real configuration.
unset CLAUDE_CONFIG_DIR CODEX_HOME
TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

assert_contains() {
    local file="$1"
    local expected="$2"
    if ! grep -Fq "$expected" "$file"; then
        echo "Expected $file to contain: $expected" >&2
        echo "--- $file ---" >&2
        cat "$file" >&2
        exit 1
    fi
}

assert_not_contains() {
    local file="$1"
    local unexpected="$2"
    if grep -Fq "$unexpected" "$file"; then
        echo "Expected $file not to contain: $unexpected" >&2
        echo "--- $file ---" >&2
        cat "$file" >&2
        exit 1
    fi
}

test_codex_install_creates_tui_status_line() {
    local home="$TMPDIR/codex-create"
    mkdir -p "$home"

    HOME="$home" CODEX_HOME="$home/.codex" bash "$ROOT/statuslines/codex-install.sh" >/dev/null

    local config="$home/.codex/config.toml"
    assert_contains "$config" "[tui]"
    assert_contains "$config" 'status_line = ["model-with-reasoning", "context-used", "used-tokens", "task-progress", "five-hour-limit", "weekly-limit", "git-branch", "current-dir"]'
}

test_codex_install_preserves_other_status_line_keys() {
    local home="$TMPDIR/codex-preserve"
    local config="$home/.codex/config.toml"
    mkdir -p "$(dirname "$config")"
    cat > "$config" <<'EOF'
[profile.review]
status_line = ["do-not-touch"]

[tui]
theme = "ansi"
status_line = ["old"]

[other]
status_line = ["also-keep"]
EOF

    HOME="$home" CODEX_HOME="$home/.codex" bash "$ROOT/statuslines/codex-install.sh" >/dev/null

    assert_contains "$config" 'status_line = ["do-not-touch"]'
    assert_contains "$config" 'status_line = ["also-keep"]'
    assert_contains "$config" 'theme = "ansi"'
    assert_contains "$config" 'status_line = ["model-with-reasoning", "context-used", "used-tokens", "task-progress", "five-hour-limit", "weekly-limit", "git-branch", "current-dir"]'
    assert_not_contains "$config" 'status_line = ["old"]'
}

test_codex_reset_only_removes_tui_status_line() {
    local home="$TMPDIR/codex-reset"
    local config="$home/.codex/config.toml"
    mkdir -p "$(dirname "$config")"
    cat > "$config" <<'EOF'
[profile.review]
status_line = ["keep"]

[tui]
status_line = ["remove"]
theme = "ansi"
EOF

    HOME="$home" CODEX_HOME="$home/.codex" bash "$ROOT/statuslines/codex-reset.sh" >/dev/null

    assert_contains "$config" 'status_line = ["keep"]'
    assert_contains "$config" 'theme = "ansi"'
    assert_not_contains "$config" 'status_line = ["remove"]'
}

test_antigravity_install_configures_command_statusline() {
    local home="$TMPDIR/antigravity"
    local settings="$home/.gemini/antigravity-cli/settings.json"
    mkdir -p "$(dirname "$settings")"
    cat > "$settings" <<'EOF'
{"existing": true}
EOF

    HOME="$home" bash "$ROOT/statuslines/antigravity-install.sh" >/dev/null

    assert_contains "$settings" '"existing": true'
    assert_contains "$settings" '"statusLine"'
    assert_contains "$settings" '"type": "command"'
    assert_contains "$settings" "$home/.gemini/antigravity-cli/statusline.js"
    test -x "$home/.gemini/antigravity-cli/statusline.js"
}

test_antigravity_reset_removes_statusline_only() {
    local home="$TMPDIR/antigravity-reset"
    local settings="$home/.gemini/antigravity-cli/settings.json"
    mkdir -p "$(dirname "$settings")"
    cat > "$settings" <<'EOF'
{
  "existing": true,
  "statusLine": {
    "type": "command",
    "command": "node statusline.js"
  }
}
EOF

    HOME="$home" bash "$ROOT/statuslines/antigravity-reset.sh" >/dev/null

    assert_contains "$settings" '"existing": true'
    assert_not_contains "$settings" '"statusLine"'
}

test_cc_install_configures_command_statusline() {
    local home="$TMPDIR/cc-install"
    mkdir -p "$home"

    HOME="$home" bash "$ROOT/statuslines/cc-install.sh" >/dev/null

    local settings="$home/.claude/settings.json"
    assert_contains "$settings" '"statusLine"'
    assert_contains "$settings" '"type": "command"'
    assert_contains "$settings" "$home/.claude/hooks/cc-statusline.js"
    test -x "$home/.claude/hooks/cc-statusline.js"
}

test_cc_install_writes_settings_without_node() {
    local home="$TMPDIR/cc-no-node"
    mkdir -p "$home"

    local bin="$TMPDIR/no-node-bin"
    mkdir -p "$bin"
    local tool
    for tool in bash dirname basename mkdir mktemp cp mv rm chmod python3; do
        ln -sf "$(command -v "$tool")" "$bin/$tool"
    done
    HOME="$home" PATH="$bin" bash "$ROOT/statuslines/cc-install.sh" >/dev/null

    local settings="$home/.claude/settings.json"
    assert_contains "$settings" '"statusLine"'
    assert_contains "$settings" '"type": "command"'
    # No node on PATH: command falls back to bare "node" plus the hook path.
    assert_contains "$settings" '"command": "node '
    assert_contains "$settings" "$home/.claude/hooks/cc-statusline.js"
}

test_cc_install_preserves_other_settings_keys() {
    local home="$TMPDIR/cc-preserve"
    local settings="$home/.claude/settings.json"
    mkdir -p "$(dirname "$settings")"
    cat > "$settings" <<'EOF'
{"keepme": true}
EOF

    HOME="$home" bash "$ROOT/statuslines/cc-install.sh" >/dev/null

    assert_contains "$settings" '"keepme": true'
    assert_contains "$settings" '"statusLine"'
}

test_cc_reset_removes_statusline_only() {
    local home="$TMPDIR/cc-reset"
    local settings="$home/.claude/settings.json"
    mkdir -p "$(dirname "$settings")"
    cat > "$settings" <<'EOF'
{
  "keepme": true,
  "statusLine": {"type": "command", "command": "node x"}
}
EOF

    HOME="$home" bash "$ROOT/statuslines/cc-reset.sh" >/dev/null

    assert_contains "$settings" '"keepme": true'
    assert_not_contains "$settings" '"statusLine"'
}

test_cc_install_backs_up_and_reset_restores() {
    local home="$TMPDIR/cc-backup"
    local settings="$home/.claude/settings.json"
    mkdir -p "$(dirname "$settings")"
    printf '%s\n' '{"keepme": true, "statusLine": {"type": "command", "command": "my-status", "padding": 2}}' > "$settings"

    HOME="$home" bash "$ROOT/statuslines/cc-install.sh" >/dev/null
    # A second install must not replace the backup with our own setting.
    HOME="$home" bash "$ROOT/statuslines/cc-install.sh" >/dev/null
    assert_contains "$home/.claude/statusline.vibespec-backup.json" '"command": "my-status"'
    assert_contains "$settings" "cc-statusline.js"

    local out
    out="$(HOME="$home" bash "$ROOT/statuslines/cc-reset.sh")"
    case "$out" in *"Restored your previous statusLine"*) ;; *) echo "unexpected reset output: $out" >&2; exit 1 ;; esac
    assert_contains "$settings" '"command": "my-status"'
    assert_contains "$settings" '"padding": 2'
    assert_contains "$settings" '"keepme": true'
    test ! -e "$home/.claude/statusline.vibespec-backup.json"
}

test_cc_install_keeps_symlinked_settings() {
    local home="$TMPDIR/cc-symlink"
    mkdir -p "$home/.claude" "$home/dotfiles"
    printf '{"keepme": true}\n' > "$home/dotfiles/settings.json"
    ln -s "$home/dotfiles/settings.json" "$home/.claude/settings.json"

    HOME="$home" bash "$ROOT/statuslines/cc-install.sh" >/dev/null
    test -L "$home/.claude/settings.json"
    assert_contains "$home/dotfiles/settings.json" '"statusLine"'
    HOME="$home" bash "$ROOT/statuslines/cc-reset.sh" >/dev/null
    test -L "$home/.claude/settings.json"
    assert_not_contains "$home/dotfiles/settings.json" '"statusLine"'
    if compgen -G "$home/dotfiles/*.tmp" >/dev/null; then
        echo "temp files left behind" >&2
        exit 1
    fi
}

test_cc_install_render_check_and_project_warning() {
    local home="$TMPDIR/cc-check"
    local project="$TMPDIR/cc-check-project"
    mkdir -p "$home" "$project/.claude"
    printf '{"statusLine": {"type": "command", "command": "x"}}\n' > "$project/.claude/settings.local.json"

    local out
    out="$(cd "$project" && HOME="$home" bash "$ROOT/statuslines/cc-install.sh")"
    case "$out" in *"settings.local.json sets its own statusLine"*) ;; *) echo "missing project warning: $out" >&2; exit 1 ;; esac
    case "$out" in *"did not render"*) echo "render check failed: $out" >&2; exit 1 ;; esac

    # A broken formatter is reported.
    local fixture="$TMPDIR/cc-check-broken"
    mkdir -p "$fixture"
    cp "$ROOT/statuslines/cc-install.sh" "$fixture/"
    printf 'process.exit(1)\n' > "$fixture/cc-statusline.js"
    out="$(HOME="$home" bash "$fixture/cc-install.sh")"
    case "$out" in *"did not render"*) ;; *) echo "missing render warning: $out" >&2; exit 1 ;; esac
}

test_codex_install_backs_up_and_reset_restores() {
    local home="$TMPDIR/codex-backup"
    local config="$home/.codex/config.toml"
    mkdir -p "$(dirname "$config")"
    printf '[tui]\nstatus_line = ["git-branch", "context-used"]\n' > "$config"

    HOME="$home" CODEX_HOME="$home/.codex" bash "$ROOT/statuslines/codex-install.sh" >/dev/null
    HOME="$home" CODEX_HOME="$home/.codex" bash "$ROOT/statuslines/codex-install.sh" >/dev/null
    assert_contains "$home/.codex/status_line.vibespec-backup.json" '"git-branch"'

    HOME="$home" CODEX_HOME="$home/.codex" bash "$ROOT/statuslines/codex-reset.sh" >/dev/null
    assert_contains "$config" 'status_line = ["git-branch", "context-used"]'
    test ! -e "$home/.codex/status_line.vibespec-backup.json"

    # No custom status_line before install: nothing to back up, reset removes it.
    local fresh="$TMPDIR/codex-backup-fresh"
    mkdir -p "$fresh/.codex"
    HOME="$fresh" CODEX_HOME="$fresh/.codex" bash "$ROOT/statuslines/codex-install.sh" >/dev/null
    test ! -e "$fresh/.codex/status_line.vibespec-backup.json"
    HOME="$fresh" CODEX_HOME="$fresh/.codex" bash "$ROOT/statuslines/codex-reset.sh" >/dev/null
    assert_not_contains "$fresh/.codex/config.toml" 'status_line'
}

test_json_settings_preserved_and_paths_quoted() {
    ROOT="$ROOT" TEST_TMP="$TMPDIR" python3 - <<'PYTEST'
import json
import os
from pathlib import Path
import shutil
import subprocess

root = Path(os.environ["ROOT"])
tmp = Path(os.environ["TEST_TMP"])
for runtime in ("python3", "node"):
    node = shutil.which("node")
    if runtime == "node" and node is None:
        raise SystemExit("Node.js is required to test the JSON fallback")
    bindir = tmp / (runtime + "-bin")
    bindir.mkdir()
    for tool in ("bash", "dirname", "basename", "mkdir", "mktemp", "cp", "mv", "rm", "chmod", runtime):
        (bindir / tool).symlink_to(shutil.which(tool))
    for name, directory in (("cc", ".claude"), ("antigravity", ".gemini/antigravity-cli")):
        home = tmp / (runtime + name + " space'$(false)`false`$HOME")
        settings = home / directory / "settings.json"
        settings.parent.mkdir(parents=True)
        env = dict(os.environ, HOME=str(home), PATH=str(bindir))
        for action in ("install", "reset"):
            for invalid in ('{"keep": true,', '[{"keep": true}]', 'null', '42'):
                settings.write_text(invalid)
                result = subprocess.run([str(bindir / "bash"), str(root / "statuslines" / f"{name}-{action}.sh")], env=env, capture_output=True)
                assert result.returncode != 0, (runtime, name, action, invalid)
                assert settings.read_text() == invalid
        settings.write_text('{"keep": true}')
        subprocess.run([str(bindir / "bash"), str(root / "statuslines" / f"{name}-install.sh")], env=env, check=True, capture_output=True)
        cfg = json.loads(settings.read_text())
        assert cfg["keep"] is True
        # Let a real POSIX shell parse the command and inspect the exact arguments.
        command = cfg["statusLine"]["command"]
        parsed = subprocess.run(["/bin/sh", "-c", "set -- " + command + '; printf "%s\\n" "$@"'], check=True, capture_output=True, text=True).stdout.splitlines()
        destination = home / directory / ("hooks/cc-statusline.js" if name == "cc" else "statusline.js")
        assert parsed == ([str(bindir / "node")] if runtime == "node" else ["node"]) + [str(destination)], parsed
PYTEST
}

test_wrapper_propagates_installer_failure() (
    source "$ROOT/src/statusline.sh"
    local fixture="$TMPDIR/wrapper"
    mkdir -p "$fixture/src" "$fixture/statuslines"
    printf 'exit 23\n' > "$fixture/statuslines/cc-install.sh"
    SCRIPT_DIR="$fixture/src"
    record_install() { touch "$fixture/recorded"; }
    local result=0
    run_statusline_script cc-install.sh || result=$?
    test "$result" -eq 23
    test ! -e "$fixture/recorded"
)

test_codex_multiline_toml() {
    ROOT="$ROOT" TEST_TMP="$TMPDIR" python3 - <<'PYTEST'
import os
from pathlib import Path
import subprocess
import tomllib

root = Path(os.environ["ROOT"])
home = Path(os.environ["TEST_TMP"]) / "codex-multiline"
config = home / ".codex/config.toml"
config.parent.mkdir(parents=True)
original = '\n'.join([
    'notes = """', '[tui]', 'status_line = ["inside-string"]', '"""',
    '[ "tui" ] # footer', 'theme = "ansi"', 'status_line_extra = "keep"',
    '"status_line" = [', '  "old", # comment with ]', '  "value]",', ']',
    '[other] # other section', 'status_line = ["keep"]', '',
])
env = dict(os.environ, HOME=str(home), CODEX_HOME=str(home / '.codex'))
for action in ("install", "reset"):
    config.write_text(original)
    subprocess.run(["bash", str(root / "statuslines" / f"codex-{action}.sh")], env=env, check=True, capture_output=True)
    updated = config.read_text()
    result = tomllib.loads(updated)
    before = tomllib.loads(original)
    assert result["notes"] == before["notes"]
    assert result["other"] == before["other"]
    assert result["tui"]["theme"] == "ansi"
    assert result["tui"]["status_line_extra"] == "keep"
    assert '[other] # other section' in updated
    if action == "install":
        assert result["tui"]["status_line"][0] == "model-with-reasoning"
        subprocess.run(["bash", str(root / "statuslines/codex-install.sh")], env=env, check=True, capture_output=True)
        assert config.read_text() == updated
    else:
        # The install above backed up the custom status_line; reset puts it
        # back once, then a second reset falls back to Codex's defaults.
        assert result["tui"]["status_line"] == ["old", "value]"], result["tui"]
        assert not (home / ".codex/status_line.vibespec-backup.json").exists()
        subprocess.run(["bash", str(root / "statuslines/codex-reset.sh")], env=env, check=True, capture_output=True)
        assert "status_line" not in tomllib.loads(config.read_text())["tui"]
    for unsupported in (
        '[tui]\nstatus_line = ["unterminated"\n',
        'tui.status_line = ["old"]\n',
        'tui = { status_line = ["old"], theme = "ansi" }\n',
    ):
        config.write_text(unsupported)
        invalid = config.read_bytes()
        result = subprocess.run(["bash", str(root / "statuslines" / f"codex-{action}.sh")], env=env, capture_output=True)
        assert result.returncode != 0, (action, unsupported)
        assert config.read_bytes() == invalid
PYTEST
}

test_custom_profile_menu_actions() {
    local home="$TMPDIR/menu-home"
    local claude="$home/claude profile"
    local codex="$home/codex profile"
    mkdir -p "$home"
    printf '%s\n' "$claude" | HOME="$home" bash -c '
        source "'"$ROOT"'/src/statusline.sh"
        run_custom_statusline_script "cc-install.sh" "Claude Code"
    ' > /dev/null
    printf '%s\n' "$codex" | HOME="$home" bash -c '
        source "'"$ROOT"'/src/statusline.sh"
        run_custom_statusline_script "codex-install.sh" "Codex"
    ' > /dev/null

    assert_contains "$claude/settings.json" "$claude/hooks/cc-statusline.js"
    assert_contains "$codex/config.toml" 'status_line = ['
    assert_contains "$home/.config/vibespec/installs.json" "$claude/settings.json"
    assert_contains "$home/.config/vibespec/installs.json" "$codex/config.toml"
    test ! -e "$home/.claude/settings.json"
    test ! -e "$home/.codex/config.toml"

    HOME="$home" PROFILE_CLAUDE="$claude" PROFILE_CODEX="$codex" bash -c '
        source "'"$ROOT"'/src/statusline.sh"
        run_statusline_script "cc-reset.sh" "$PROFILE_CLAUDE"
        run_statusline_script "codex-reset.sh" "$PROFILE_CODEX"
    ' > /dev/null
    assert_not_contains "$claude/settings.json" '"statusLine"'
    assert_not_contains "$codex/config.toml" 'status_line = ['
}

test_custom_profile_menu_actions

test_codex_multiline_toml
test_cc_install_backs_up_and_reset_restores
test_cc_install_keeps_symlinked_settings
test_cc_install_render_check_and_project_warning
test_codex_install_backs_up_and_reset_restores

test_wrapper_propagates_installer_failure

test_json_settings_preserved_and_paths_quoted

test_codex_install_creates_tui_status_line
test_codex_install_preserves_other_status_line_keys
test_codex_reset_only_removes_tui_status_line
test_antigravity_install_configures_command_statusline
test_antigravity_reset_removes_statusline_only
test_cc_install_configures_command_statusline
test_cc_install_writes_settings_without_node
test_cc_install_preserves_other_settings_keys
test_cc_reset_removes_statusline_only

echo "statusline installer tests passed"
