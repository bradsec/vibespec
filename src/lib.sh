#!/usr/bin/env bash
# vibespec shared utility functions

# Set by menu_select; read by callers after return
# shellcheck disable=SC2034
MENU_CHOICE=""

# Keep plain output free of style escapes, including resets.
RED='' GREEN='' YELLOW='' BLUE='' CYAN='' MUTED='' BOLD='' NC=''
if [[ -z ${NO_COLOR:-} && ${TERM:-dumb} != dumb ]]; then
    colors=$(tput colors 2>/dev/null || echo 0)
    if (( colors >= 256 )); then
        RED=$'\033[38;5;203m'
        GREEN=$'\033[38;5;120m'
        YELLOW=$'\033[38;5;214m'
        BLUE=$'\033[38;5;111m'
        CYAN=$'\033[38;5;87m'
        MUTED=$'\033[38;5;244m'
    elif (( colors >= 8 )); then
        RED=$'\033[31m'
        GREEN=$'\033[32m'
        YELLOW=$'\033[33m'
        BLUE=$'\033[34m'
        CYAN=$'\033[36m'
    fi
    if (( colors >= 8 )); then
        BOLD=$'\033[1m'
        NC=$'\033[0m'
    fi
fi

print_message() {
    local type="$1" msg="$2"
    case "$type" in
        info)    printf '%s[INFO]%s %s\n' "$BLUE" "$NC" "$msg" ;;
        success) printf '%s[OK]%s %s\n' "$GREEN" "$NC" "$msg" ;;
        warning) printf '%s[WARN]%s %s\n' "$YELLOW" "$NC" "$msg" ;;
        error)   printf '%s[ERROR]%s %s\n' "$RED" "$NC" "$msg" >&2 ;;
        header)  printf '\n%s==> %s%s\n' "$BOLD$BLUE" "$msg" "$NC" ;;
    esac
}

command_exists() {
    command -v "$1" &>/dev/null
}

slugify() {
    printf '%s' "$1" \
        | tr '[:upper:]' '[:lower:]' \
        | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//'
}

# Read a profile directory for a menu action. Keep the result in PROFILE_DIR
# because command substitution would put the prompt in a subshell.
prompt_profile_dir() {
    local tool="$1" input
    if [[ -t 0 ]]; then
        printf '%s profile directory (absolute path or ~/...): ' "$tool" > /dev/tty
        IFS= read -r input < /dev/tty || return 1
    else
        printf '%s profile directory (absolute path or ~/...): ' "$tool" >&2
        IFS= read -r input || return 1
    fi
    case "$input" in
        [~]/*) input="$HOME/${input:2}" ;;
        /*) ;;
        *) print_message error "Enter an absolute profile directory or a path starting with ~/"
           return 1 ;;
    esac
    if [[ "$input" == / || "$input" == *[$'\n\r\t']* ]]; then
        print_message error "Invalid profile directory: ${input}"
        return 1
    fi
    PROFILE_DIR="${input%/}"
}

vibespec_state_file() {
    local state_dir="${VIBESPEC_STATE_DIR:-$HOME/.config/vibespec}"
    printf '%s/installs.json\n' "$state_dir"
}

record_install() {
    local id="$1"
    local type="$2"
    local source="$3"
    shift 3

    if ! command_exists python3; then
        print_message warning "python3 not found; install state was not recorded."
        return 0
    fi

    local state_file
    state_file="$(vibespec_state_file)"
    mkdir -p "$(dirname "$state_file")"

    INSTALL_ID="$id" INSTALL_TYPE="$type" INSTALL_SOURCE="$source" \
    INSTALL_FILES="$(printf '%s\n' "$@")" python3 - "$state_file" <<'PY'
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

state_path = Path(sys.argv[1])
try:
    data = json.loads(state_path.read_text(encoding="utf-8"))
except (FileNotFoundError, json.JSONDecodeError):
    data = {"installs": {}}

if not isinstance(data, dict):
    data = {"installs": {}}
installs = data.setdefault("installs", {})
if not isinstance(installs, dict):
    data["installs"] = installs = {}

install_id = os.environ["INSTALL_ID"]
files = [line for line in os.environ.get("INSTALL_FILES", "").splitlines() if line]
previous = installs.get(install_id, {})
installed_at = previous.get("installed_at") or datetime.now(timezone.utc).isoformat()

installs[install_id] = {
    "type": os.environ["INSTALL_TYPE"],
    "source": os.environ["INSTALL_SOURCE"],
    "installed_at": installed_at,
    "updated_at": datetime.now(timezone.utc).isoformat(),
    "files": files,
}

state_path.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")
PY
}

confirm() {
    local prompt="${1:-Are you sure?}"
    local reply
    printf '%b%s [y/N]: %b' "${YELLOW}" "${prompt}" "${NC}" 2>/dev/null > /dev/tty || true
    read -r reply 2>/dev/null < /dev/tty || reply=""
    [[ "${reply,,}" == "y" ]]
}

# Stronger confirmation for irreversible actions: require an exact, case-sensitive
# word (default CONFIRM). Fails closed on empty input or missing tty.
confirm_word() {
    local word="${1:-CONFIRM}"
    local prompt="${2:-Type ${word} to proceed}"
    local reply
    printf '%b%s: %b' "$BOLD$RED" "${prompt}" "${NC}" 2>/dev/null > /dev/tty || true
    read -r reply 2>/dev/null < /dev/tty || reply=""
    [[ "${reply}" == "${word}" ]]
}

# Delete a path, but only when it lives under $HOME. Refuses to touch anything
# outside the home directory and aborts if $HOME is unset or root.
remove_path_under_home() {
    local target="$1"
    if [[ -z "${HOME:-}" || "$HOME" == "/" ]]; then
        print_message error "HOME is not safely set; refusing to remove ${target}"
        return 1
    fi
    case "$target" in
        "$HOME"/*)
            if [[ -e "$target" || -L "$target" ]]; then
                rm -rf "$target"
                print_message success "Removed ${target}"
            fi
            ;;
        *)
            print_message warning "Refusing to remove path outside home: ${target}"
            ;;
    esac
}

pause() {
    printf '%bPress Enter to continue...%b' "$CYAN" "$NC" 2>/dev/null > /dev/tty || true
    read -r _ 2>/dev/null < /dev/tty || true
}

# Run an install function, warn on failure, then pause.
# Usage: run_install <fn> [args...]
run_install() {
    local fn="$1"; shift
    if ! "$fn" "$@"; then
        print_message warning "${fn//_/ } failed. See errors above."
    fi
    pause
}

_vibespec_ascii() {
    printf '  %s█   █ ▀█▀ █▀▀▄ █▀▀▀  %s█▀▀▀ █▀▀█ █▀▀▀ █▀▀▀%s\n' "$BOLD$BLUE" "$CYAN" "$NC"
    printf '  %s▀▄ ▄▀  █  █▀▀▄ █▀▀   %s▀▀▀█ █▀▀▀ █▀▀  █%s\n' "$BOLD$BLUE" "$CYAN" "$NC"
    printf '  %s  ▀   ▀▀▀ ▀▀▀  ▀▀▀▀  %s▀▀▀▀ ▀    ▀▀▀▀ ▀▀▀▀%s\n' "$BOLD$BLUE" "$CYAN" "$NC"
}

# Draw from menu_select's local arrays. Reserve the last column and row to
# avoid automatic wrapping and scrolling, even on the last line of the menu.
_menu_draw() {
    local first=0 end=$count roomy=0 i label detail marker style number group=''
    local width=$((cols - 9)) space hint=Back
    [[ ${items[count-1]} == Exit ]] && hint=Exit
    if (( selected >= 0 && cols >= 44 && rows >= count + 2 * headings + 11 )); then
        roomy=1
        printf '\n'
        _vibespec_ascii
        printf '\n  %s/ %s%s%s\n' "$BLUE" "$BOLD" "${title:0:width}" "$NC"
    else
        printf '  %svibespec%s / %s%s%s\n' "$BLUE" "$NC" "$BOLD" "${title:0:cols-16}" "$NC"
    fi

    # On short screens, allow room for a heading above every visible item.
    if (( selected >= 0 && count + headings + 4 > rows )); then
        local page=$(( (rows - 4) / 2 ))
        first=$(( selected / page * page ))
        end=$(( first + page ))
        (( end > count )) && end=$count
    fi
    (( roomy )) && printf '\n'
    for ((i=first; i<end; i++)); do
        if [[ ${groups[i]} != "$group" ]]; then
            group=${groups[i]}
            (( roomy && i > first )) && printf '\n'
            printf '  %s:: %s%s\n' "$CYAN" "${group:0:width}" "$NC"
        fi
        label=${items[i]}
        detail=''
        if [[ -n ${details[i]:-} ]] && (( width >= 30 && ${#label} < 20 )); then
            detail=${details[i]}
            space=$((width - 20))
            # Profile paths may use two cells per character. Keep the filename visible.
            [[ $detail == *[![:ascii:]]* ]] && space=$((space / 2))
            if (( ${#detail} > space )); then
                detail="...${detail:3-space}"
            fi
            printf -v label '%-20s' "$label"
        fi
        marker=' ' style='' number=$MUTED
        if (( i == selected )); then
            marker='>' style=$BOLD$BLUE number=$BOLD$CYAN
        fi
        [[ $label == '! '* ]] && style=$BOLD$RED
        if [[ $label == Back || $label == Exit ]]; then
            (( roomy )) && printf '\n'
            (( i != selected )) && style=$MUTED
        fi
        printf '  %s%s %2d)%s %s%s%s%s%s\n' "$number" "$marker" "$((i+1))" "$NC" \
            "$style" "${label:0:width}" "$NC$MUTED" "$detail" "$NC"
    done
    if (( selected >= 0 )); then
        printf '\n'
        if (( cols >= 50 )); then
            printf '  %sUp/Down or j/k%s move    %sEnter%s select    %sq%s %s\n' \
                "$CYAN" "$NC$MUTED" "$NC$CYAN" "$NC$MUTED" "$NC$CYAN" "$NC$MUTED" "$hint$NC"
        else
            printf '  j/k   Enter   q\n'
        fi
    fi
}

# Arrow-key interactive menu. Sets MENU_CHOICE to the selected 1-based number.
# ":: Section" and "| Detail" (after a label) do not count. "! Danger" stays selectable.
menu_select() {
    local title="$1"; shift
    local -a items groups details
    local count=0 headings=0 group='' item selected=0 key sequence
    local cols rows
    MENU_CHOICE=''
    for item in "$@"; do
        item=${item//[[:cntrl:]]/?}
        if [[ $item == ':: '* ]]; then
            group=${item#':: '}
            (( headings += 1 ))
            continue
        elif [[ $item == '| '* && $count -gt 0 ]]; then
            details[count-1]=${item#'| '}
            continue
        fi
        groups[count]=$group
        items[count]=$item
        (( count += 1 ))
    done
    if (( ! count )); then
        print_message error "No menu options supplied."
        return 1
    fi

    while [[ -t 0 && -t 2 && ${TERM:-dumb} != dumb ]]; do
        cols=${COLUMNS:-$(tput cols 2>/dev/null || echo 60)}
        rows=${LINES:-$(tput lines 2>/dev/null || echo 20)}
        [[ $cols =~ ^[1-9][0-9]{0,4}$ && $rows =~ ^[1-9][0-9]{0,4}$ ]] || break
        (( cols >= 22 && rows >= 6 )) || break

        printf '\033[H\033[J%s\n' "$(_menu_draw)" >&2
        IFS= read -rsn1 key || return 1
        if [[ $key == $'\033' ]]; then
            IFS= read -rsn2 -t 0.1 sequence || sequence=''
            case "$sequence" in
                '[A'|'OA') key=k ;;
                '[B'|'OB') key=j ;;
            esac
        fi
        case "$key" in
            j|J) selected=$(( (selected + 1) % count )) ;;
            k|K) selected=$(( (selected + count - 1) % count )) ;;
            '') MENU_CHOICE=$((selected + 1)); return 0 ;;
            q|Q) MENU_CHOICE=$count; return 0 ;;
        esac
    done

    selected=-1
    cols=1024
    _menu_draw >&2
    while true; do
        printf '  Select [1-%d]: ' "$count" >&2
        read -r key || return 1
        [[ $key == [qQ] ]] && key=$count
        if [[ $key =~ ^[1-9][0-9]*$ && ${#key} -le ${#count} && $key -le $count ]]; then
            MENU_CHOICE=$key
            return 0
        fi
    done
}
