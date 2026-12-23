#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
export TERM=xterm-256color NO_COLOR=1
# shellcheck source=src/lib.sh
source src/lib.sh

fail() {
    echo "$*" >&2
    exit 1
}

if [[ ${1:-} == --tty ]]; then
    for expected in 2 3 1 3; do
        menu_select Test ":: Setup" "One" ":: Cleanup" "! Remove" "Back"
        [[ "$MENU_CHOICE" == "$expected" ]] || fail "Expected $expected, got $MENU_CHOICE"
    done
    printf -v path '%060d' 0
    menu_select Paths "Codex" "| /${path//0/界}/AGENTS.md" Back
    bash src/statusline.sh
    exit
fi

export HOME
HOME="$(mktemp -d)"
trap 'rm -rf "$HOME"' EXIT
if menu_select Empty 2>"$HOME/error"; then
    fail "Empty menu accepted"
fi
grep -q 'No menu options' "$HOME/error" || fail "Missing empty menu error"
items=(":: Setup" "One" "| Description" ":: Cleanup" "! Remove" "Back")
menu_select Test "${items[@]}" <<<2 >"$HOME/out" 2>"$HOME/list"
[[ "$MENU_CHOICE" == 2 && ! -s "$HOME/out" ]] || fail "Fallback choice or stream"
list="$(<"$HOME/list")"
[[ "$list" == *Setup*"1) One"*Description*Cleanup*"2) ! Remove"*"3) Back"* ]] || fail "Fallback numbering"
[[ "$list" != *$'\033'* ]] || fail "NO_COLOR in fallback"
menu_select Test "${items[@]}" <<<q 2>/dev/null
[[ "$MENU_CHOICE" == 3 ]] || fail "Fallback q"
menu_select Test One Back <<<$'0\n3\nother\n1' 2>/dev/null
[[ "$MENU_CHOICE" == 1 ]] || fail "Invalid fallback choice accepted"
if menu_select Test ":: Group" 2>/dev/null; then
    fail "Menu with only a heading accepted"
fi

# Use a real controlling terminal. Only the synthetic menu receives Enter.
export COLUMNS=60 LINES=20 LC_ALL=C.UTF-8
output="$(printf 'j\n\033[A\nk\033[B\nqqq' | script -qec 'bash tests/menu.sh --tty' /dev/null)" ||
    fail "Arrow, j/k, Enter or q selection: $output"
[[ ! $output =~ $'\033'\[[0-9\;]*m ]] || fail "NO_COLOR in TTY"
[[ "$output" == *Install*Reset*"Custom profile"*"13) Back"* ]] || fail "Missing statusline section or item"
[[ "$output" == *AGENTS.md* ]] || fail "Clipped filename"
height=0
while IFS= read -r line; do
    if [[ $line == *$'\033[H'* ]]; then
        height=0
        line=${line##*$'\033[J'}
    fi
    (( ++height < LINES )) || fail "Scrolled past screen"
    line=${line//界/xx}
    (( ${#line} <= COLUMNS )) || fail "Wrapped line: $line"
done <<< "$output"

echo "Menu tests passed."
