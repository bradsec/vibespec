#!/usr/bin/env bash
set -euo pipefail

# Smoke tests for the statusline formatter scripts. They feed each script a
# mock stdin payload and check the rendered line, catching schema drift and
# syntax errors. Requires node; skips cleanly when it is absent.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if ! command -v node >/dev/null 2>&1; then
    echo "node not found; skipping statusline script tests"
    exit 0
fi

TEST_TMP="$(mktemp -d)"
trap 'rm -rf "$TEST_TMP"' EXIT
export HOME="$TEST_TMP/home"
export CLAUDE_CONFIG_DIR="$HOME/.claude"
mkdir -p "$CLAUDE_CONFIG_DIR"

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

# run <script> <json> -> prints output with ANSI escapes stripped
run() {
    local script="$1" json="$2" out
    out="$(printf '%s' "$json" | node "$ROOT/statuslines/$script")" \
        || fail "$script exited non-zero"
    printf '%s' "$out" | sed -E 's/\x1b\[[0-9;]*m//g'
}

assert_has() {
    local haystack="$1" needle="$2" label="$3"
    case "$haystack" in
        *"$needle"*) ;;
        *) fail "$label: expected output to contain '$needle', got: $haystack" ;;
    esac
}

# ── Claude Code ───────────────────────────────────────────────────────────────

cc_json='{"model":{"display_name":"Opus","id":"claude-opus-5"},"effort":{"level":"high"},
"workspace":{"current_dir":"/tmp/proj","repo":{"host":"github.com","owner":"acme","name":"proj"}},
"cwd":"/tmp/proj","session_id":"s1","version":"2.1.260",
"cost":{"total_cost_usd":0.42},
"context_window":{"total_input_tokens":155000,"total_output_tokens":8200,
"context_window_size":1000000,"used_percentage":18,"remaining_percentage":82,
"current_usage":{"input_tokens":9000,"cache_creation_input_tokens":5000,"cache_read_input_tokens":140000}},
"prompt_cache":{"hit_ratio":0.91},
"rate_limits":{"five_hour":{"used_percentage":23,"resets_at":1799999999}}}'

out="$(run cc-statusline.js "$cc_json")"
assert_has "$out" "Opus [high]"  "cc effort"
assert_has "$out" "CTX"          "cc context bar"
assert_has "$out" "18%"          "cc uses pre-calculated used_percentage"
assert_has "$out" "/ 1.0M"       "cc shows window size"
assert_has "$out" "\$ 0.42"      "cc shows session cost"
assert_has "$out" "CACHE"        "cc cache bar"
assert_has "$out" "91%"          "cc uses prompt_cache.hit_ratio"
assert_has "$out" "github.com/acme/proj" "cc uses workspace.repo"

# Older client: no used_percentage, no prompt_cache. Falls back without error.
cc_old='{"model":{"display_name":"Sonnet"},"cwd":"/tmp/proj","session_id":"s2",
"context_window":{"remaining_percentage":90,
"current_usage":{"input_tokens":1000,"cache_read_input_tokens":9000,"cache_creation_input_tokens":0}}}'
out="$(run cc-statusline.js "$cc_old")"
assert_has "$out" "CTX"   "cc fallback context bar"
assert_has "$out" "CACHE" "cc fallback cache bar"

# Minimal payload: must not crash, must print the model.
out="$(run cc-statusline.js '{"model":{"display_name":"Haiku"},"session_id":"s3"}')"
assert_has "$out" "Haiku" "cc minimal payload"

# ── Antigravity ──────────────────────────────────────────────────────────────

# Payload shape from https://antigravity.google/docs/cli/statusline/
agy_json='{"model":{"id":"gemini-helium","display_name":"Gemini Helium","effort":"medium"},
"workspace":{"current_dir":"/tmp/proj"},"cwd":"/tmp/proj","plan_tier":"Pro",
"cost":{"total_usd":1.2,"subagent_usd":0,"estimated":false},
"context_window":{"total_input_tokens":240000,"context_window_size":1000000,"used_percentage":24.3,
"current_usage":{"input_tokens":4000,"cache_creation_input_tokens":0,"cache_read_input_tokens":6000}},
"quota":{"gemini-weekly":{"remaining_fraction":0.9378,"reset_time":"2036-07-06T07:50:32Z"},
"gemini-5h":{"remaining_fraction":0.25},"off":{"remaining_fraction":0.1,"disabled":true},
"credits":{"remaining_amount":1500}}}'
out="$(run antigravity-statusline.js "$agy_json")"
assert_has "$out" "Pro │ Gemini Helium [medium]" "agy plan and effort"
assert_has "$out" "24%"             "agy used_percentage"
assert_has "$out" "/ 1.0M"          "agy window size"
assert_has "$out" "\$ 1.20"         "agy session cost"
assert_has "$out" "60%"             "agy cache rate"
assert_has "$out" "GEMINI 5H █████░ 75% · GEMINI WEEKLY ░░░░░░ 6% ↺" "agy quota, most used first"
assert_has "$out" "CREDITS 1.5k left" "agy quota amount"
case "$out" in *"OFF"*) fail "agy shows a disabled quota: $out" ;; esac

out="$(run antigravity-statusline.js "${agy_json%\}},\"terminal_width\":60}")"
while IFS= read -r line; do
    [[ ${#line} -le 60 ]] || fail "agy line exceeds 60 columns (${#line}): $line"
done <<< "$out"
assert_has "$out" "GEMINI 5H" "agy narrow keeps the most used quota"
raw="$(printf '%s' "$agy_json" | NO_COLOR=1 node "$ROOT/statuslines/antigravity-statusline.js")"
case "$raw" in *$'\x1b['*) fail "agy ignores NO_COLOR" ;; esac

out="$(run antigravity-statusline.js '{"model":"Gemini"}')"
assert_has "$out" "Gemini" "agy minimal payload"

assert_lacks() {
    local haystack="$1" needle="$2" label="$3"
    case "$haystack" in
        *"$needle"*) fail "$label: unexpected '$needle' in: $haystack" ;;
    esac
}

for script in cc-statusline.js antigravity-statusline.js; do
    out="$(run "$script" '{"context_window":{"current_usage":{"input_tokens":1000}},"context":{"current_usage":{"input_tokens":1000}}}')"
    assert_lacks "$out" "CACHE" "$script absent cache telemetry"
    out="$(run "$script" '{"context_window":{"used_percentage":"bad"},"context":{"used_percent":"bad"},"rate_limits":{"five_hour":{}},"limits":{"weekly":{}},"prompt_cache":{"hit_ratio":1e999}}')"
    assert_lacks "$out" "NaN" "$script invalid metric"
    assert_lacks "$out" "CACHE" "$script invalid cache ratio"
    [[ -n "$out" ]] || fail "$script invalid metric hid the whole statusline"
    out="$(run "$script" '{"context_window":{"current_usage":{"input_tokens":100,"cache_read_input_tokens":0}},"context":{"current_usage":{"input_tokens":100,"cache_read_input_tokens":0}}}')"
    assert_has "$out" "CACHE" "$script explicit zero cache reads"
    assert_has "$out" "0%" "$script zero cache rate"
done

for script in cc-statusline.js antigravity-statusline.js; do
    out="$(run "$script" '{"cwd":"/tmp/proj","context_window":{"remaining_percentage":90}}')"
    assert_has "$out" "10%" "$script remaining percentage complement"
    assert_has "$out" "proj" "$script cwd fallback"
done

git init -q "$TEST_TMP/repo"
git -C "$TEST_TMP/repo" remote add origin 'https://user:secret@example.com/acme/proj.git?token=private#fragment'
out="$(run cc-statusline.js "{\"cwd\":\"$TEST_TMP/repo\"}")"
assert_has "$out" "example.com/acme/proj" "cc remote identity"
assert_lacks "$out" "secret" "cc remote password"
assert_lacks "$out" "private" "cc remote query"

# Git: branch, changed files and upstream counts from one status call.
repo="$TEST_TMP/gitrepo"
g() { git -C "$repo" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }
git init -q -b main "$repo"
printf '1' > "$repo/a"
g add a
g commit -q -m one
g remote add origin https://example.com/acme/proj.git
g update-ref refs/remotes/origin/main HEAD
g config branch.main.remote origin
g config branch.main.merge refs/heads/main
g commit -q --allow-empty -m two
printf '2' > "$repo/a"
printf '1' > "$repo/b"
# A new session id each run skips the five-second git cache.
out="$(run cc-statusline.js "{\"cwd\":\"$repo\",\"session_id\":\"git1\"}")"
assert_has "$out" "GIT main · ~2 · ↑1" "cc git status from porcelain v2"
g checkout -q --detach
out="$(run cc-statusline.js "{\"cwd\":\"$repo\",\"session_id\":\"git2\"}")"
case "$out" in *"GIT main"*) fail "cc detached HEAD shows a branch: $out" ;; esac
g checkout -q main
out="$(run antigravity-statusline.js "{\"cwd\":\"$repo\"}")"
assert_has "$out" "GIT main · ~2 · ↑1" "antigravity git status from porcelain v2"
# A failing or timed-out git status must not render as a clean tree.
mkdir -p "$TEST_TMP/failgit"
cat > "$TEST_TMP/failgit/git" <<EOF
#!/usr/bin/env bash
for arg in "\$@"; do [[ "\$arg" == status ]] && exit 1; done
exec $(command -v git) "\$@"
EOF
chmod +x "$TEST_TMP/failgit/git"
out="$(PATH="$TEST_TMP/failgit:$PATH" run antigravity-statusline.js "{\"cwd\":\"$repo\"}")"
case "$out" in *"GIT"*) fail "antigravity shows git after git failed: $out" ;; esac

# Colors: NO_COLOR turns them off; critical usage is bold, not blinking.
busy='{"model":{"display_name":"Opus"},"context_window":{"used_percentage":40},"rate_limits":{"five_hour":{"used_percentage":95,"resets_at":1799999999},"seven_day":{"used_percentage":20,"resets_at":1799999999}}}'
raw="$(printf '%s' "$busy" | node "$ROOT/statuslines/cc-statusline.js")"
case "$raw" in *$'\x1b[5;'*) fail "cc critical usage blinks" ;; esac
raw="$(printf '%s' "$busy" | NO_COLOR=1 node "$ROOT/statuslines/cc-statusline.js")"
case "$raw" in *$'\x1b['*) fail "cc ignores NO_COLOR" ;; esac

# Narrow terminals: account goes first, then bar length, then reset times.
printf '%s' '{"oauthAccount":{"displayName":"Sam","organizationType":"claude_max"}}' > "$CLAUDE_CONFIG_DIR/.claude.json"
line1() { printf '%s' "$busy" | COLUMNS="$1" node "$ROOT/statuslines/cc-statusline.js" | sed -E 's/\x1b\[[0-9;]*m//g' | head -n 1; }
wide="$(line1 400)"
assert_has "$wide" "Sam · Max │ Opus" "cc wide shows account"
no_account="$(line1 $(( ${#wide} - 1 )))"
case "$no_account" in "Opus"*) ;; *) fail "cc narrow keeps account: $no_account" ;; esac
assert_has "$no_account" "CTX ███░░░░░" "cc narrow keeps full bars first"
tight="$(line1 20)"
assert_has "$tight" "CTX ██░░ 40%" "cc tight shortens bars"
assert_lacks "$tight" "↺" "cc tight drops reset times"

# At 80 columns a long session name and full line 2 still fit.
long='{"model":{"display_name":"Opus"},"effort":{"level":"xhigh"},"session_name":"a very long session name that overflows","context_window":{"used_percentage":40,"total_input_tokens":80000,"total_output_tokens":12000,"context_window_size":1000000},"cost":{"total_cost_usd":3.2},"prompt_cache":{"hit_ratio":0.9,"warm":false},"rate_limits":{"five_hour":{"used_percentage":30,"resets_at":1799999999},"seven_day":{"used_percentage":20,"resets_at":1799999999}}}'
while IFS= read -r line; do
    [[ ${#line} -le 80 ]] || fail "cc line exceeds 80 columns (${#line}): $line"
done < <(printf '%s' "$long" | COLUMNS=80 node "$ROOT/statuslines/cc-statusline.js" | sed -E 's/\x1b\[[0-9;]*m//g')
assert_has "$(run cc-statusline.js "$long")" "90% cold" "cc marks a cold prompt cache"

# Prompt cache state: expiry countdown, re-cache size and misses.
now="$(date +%s)"
cache_json() { printf '{"cwd":"/tmp/proj","prompt_cache":{"hit_ratio":0.9,%s}}' "$1"; }
out="$(run cc-statusline.js "$(cache_json "\"warm\":true,\"expires_at\":$((now + 290)),\"misses\":0")")"
assert_has "$out" "90% warm 5m" "cc warm cache countdown"
assert_lacks "$out" "miss" "cc hides zero misses"
out="$(run cc-statusline.js "$(cache_json "\"warm\":true,\"expires_at\":$((now - 5)),\"recache_tokens_if_cold\":45000")")"
assert_has "$out" "90% cold re-cache 45.0k" "cc expired cache reads cold"
out="$(run cc-statusline.js "$(cache_json '"warm":false,"misses":2,"last_miss_cause":{"causes":["tools_changed"]}')")"
assert_has "$out" "90% cold miss 2 (tools_changed)" "cc cache misses"
out="$(COLUMNS=30 run cc-statusline.js "$(cache_json '"warm":false,"recache_tokens_if_cold":45000,"misses":2')")"
assert_has "$out" "90% cold" "cc narrow keeps cold"
assert_lacks "$out" "re-cache" "cc narrow drops cache detail"

# 5h pace: warns only when usage reaches 100% before the reset.
export TMPDIR="$TEST_TMP/pace"
mkdir -p "$TMPDIR"
pace_file="$TMPDIR/vibespec-cc-pace-$(printf '%s' "$CLAUDE_CONFIG_DIR" | node -e 'process.stdout.write(require("crypto").createHash("sha256").update(require("fs").readFileSync(0)).digest("hex"))').json"
pace_line() { # <reset epoch>: usage rose from 40% to 60% in 20 minutes
    printf '[{"at":%s000,"pct":40,"reset":%s}]' "$((now - 1200))" "$1" > "$pace_file"
    run cc-statusline.js "{\"rate_limits\":{\"five_hour\":{\"used_percentage\":60,\"resets_at\":$1}}}"
}
assert_has "$(pace_line "$((now + 7200))")" "→100% ~40m" "cc pace warning"
assert_lacks "$(pace_line "$((now + 1200))")" "→100%" "cc no pace warning when the reset comes first"
printf 'not json' > "$pace_file"
out="$(run cc-statusline.js "{\"rate_limits\":{\"five_hour\":{\"used_percentage\":60,\"resets_at\":$((now + 7200))}}}")"
assert_has "$out" "60%" "cc survives a corrupt pace file"
assert_lacks "$out" "→100%" "cc no pace from one sample"
unset TMPDIR

# Account info is re-read when ~/.claude.json changes.
printf '%s' '{"oauthAccount":{"displayName":"Alexandra"}}' > "$CLAUDE_CONFIG_DIR/.claude.json"
assert_has "$(line1 400)" "Alexandra" "cc account cache follows file changes"
rm "$CLAUDE_CONFIG_DIR/.claude.json"

echo "statusline script tests passed"
