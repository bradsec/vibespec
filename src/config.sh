#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=src/lib.sh
source "${SCRIPT_DIR}/lib.sh" 2>/dev/null || \
    source <(curl -fsSL "https://raw.githubusercontent.com/bradsec/vibespec/main/src/lib.sh")

RULES_MD_URL="https://raw.githubusercontent.com/bradsec/vibespec/main/RULES.md"

sha256_file() {
    local file="$1"
    if command_exists sha256sum; then
        sha256sum "$file" | awk '{print $1}'
    elif command_exists shasum; then
        shasum -a 256 "$file" | awk '{print $1}'
    else
        printf 'unavailable'
    fi
}

# Tool name → destination path
declare -A TOOL_PATHS
TOOL_PATHS["Claude Code"]="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/CLAUDE.md"
TOOL_PATHS["Codex"]="${CODEX_HOME:-$HOME/.codex}/AGENTS.md"
TOOL_PATHS["Antigravity CLI"]="$HOME/.gemini/AGENTS.md"

# Tool name → restart instructions shown after install
declare -A TOOL_RESTART
TOOL_RESTART["Claude Code"]="Restart Claude Code or run /reload in an active session."
TOOL_RESTART["Codex"]="Restart Codex to load the new rules."
TOOL_RESTART["Antigravity CLI"]="Restart Antigravity CLI to load the new rules."

install_config() {
    local tool="$1"
    if [[ -z "${TOOL_PATHS[$tool]:-}" ]]; then
        print_message error "Unknown tool: ${tool}"
        return 1
    fi
    local dest="${TOOL_PATHS[$tool]}"
    if [[ -n "${2:-}" ]]; then
        dest="${2%/}/$(basename "$dest")"
    fi
    local install_id
    install_id="config:$(slugify "$tool")"
    if [[ "$dest" != "${TOOL_PATHS[$tool]}" ]]; then
        install_id+=":${dest}"
    fi
    local filename
    filename="$(basename "$dest")"
    print_message header "Configuring ${tool}"
    mkdir -p "$(dirname "$dest")"
    local tmp fetched=0 rules_source=""
    local local_rules="${SCRIPT_DIR}/../RULES.md"
    tmp="$(mktemp)"
    if command_exists curl; then
        if curl -fsSL "$RULES_MD_URL" -o "$tmp" 2>/dev/null; then
            fetched=1
            rules_source="remote ${RULES_MD_URL}"
        fi
    elif command_exists wget; then
        if wget -qO "$tmp" "$RULES_MD_URL" 2>/dev/null; then
            fetched=1
            rules_source="remote ${RULES_MD_URL}"
        fi
    fi
    if [[ $fetched -eq 0 ]]; then
        if [[ -f "$local_rules" ]]; then
            print_message warning "Remote unavailable — using local RULES.md"
            cp "$local_rules" "$tmp"
            rules_source="local ${local_rules}"
        else
            rm -f "$tmp"
            print_message error "Remote fetch failed and RULES.md not found locally."
            return 1
        fi
    fi
    if [[ "$(head -n 1 "$tmp")" != '# RULES.md' ]] ||
        ! tail -n +2 "$tmp" | grep '[^[:space:]]' > /dev/null; then
        rm -f "$tmp"
        print_message error "Invalid RULES.md: expected its header and a nonempty body."
        return 1
    fi
    print_message info "Rules source: ${rules_source}"
    local new_file
    new_file="$(mktemp)"
    { printf '# %s\n' "${filename}"; tail -n +2 "$tmp"; } > "$new_file"
    rm -f "$tmp"

    if [[ -f "$dest" ]] && cmp -s "$new_file" "$dest"; then
        rm -f "$new_file"
        print_message success "Rules already up to date: ${dest}"
        record_install "$install_id" "config" "RULES.md" "$dest"
        if [[ -n "${TOOL_RESTART[$tool]:-}" ]]; then
            print_message info "${TOOL_RESTART[$tool]}"
        fi
        return
    fi

    if [[ -f "$dest" ]]; then
        local backup_path
        backup_path="${dest}.$(date +%d%m%Y).bak"
        local backup_base="$backup_path" backup_number=1
        while [[ -e "$backup_path" || -L "$backup_path" ]]; do
            backup_path="${backup_base}.${backup_number}"
            backup_number=$((backup_number + 1))
        done
        print_message info "Existing SHA256: $(sha256_file "$dest")"
        print_message info "New SHA256: $(sha256_file "$new_file")"
        if ! cp "$dest" "$backup_path"; then
            rm -f "$new_file"
            print_message error "Backup failed; left ${dest} unchanged."
            return 1
        fi
        print_message info "Backed up existing file: ${backup_path}"
    fi
    if ! mv "$new_file" "$dest"; then
        rm -f "$new_file"
        print_message error "Could not write ${dest}."
        return 1
    fi
    print_message success "Rules installed: ${dest}"
    record_install "$install_id" "config" "RULES.md" "$dest"
    if [[ -n "${TOOL_RESTART[$tool]:-}" ]]; then
        print_message info "${TOOL_RESTART[$tool]}"
    fi
}

install_custom_config() {
    local tool="$1"
    prompt_profile_dir "$tool" || return 1
    install_config "$tool" "$PROFILE_DIR"
}

main() {
    while true; do
        menu_select "Coding Rules" \
            ":: Default profiles" \
            "Claude Code"         "| ${TOOL_PATHS["Claude Code"]}" \
            "Codex"               "| ${TOOL_PATHS["Codex"]}" \
            "Antigravity CLI"     "| ${TOOL_PATHS["Antigravity CLI"]}" \
            "All tools" \
            ":: Custom profile" \
            "Claude Code" \
            "Codex" \
            "Back"
        case "$MENU_CHOICE" in
            1) run_install install_config "Claude Code" ;;
            2) run_install install_config "Codex" ;;
            3) run_install install_config "Antigravity CLI" ;;
            4)
                run_install install_config "Claude Code"
                run_install install_config "Codex"
                run_install install_config "Antigravity CLI"
                ;;
            5) run_install install_custom_config "Claude Code" ;;
            6) run_install install_custom_config "Codex" ;;
            7) return ;;
        esac
    done
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main
fi
