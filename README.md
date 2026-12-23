# vibespec

Quick-start setup for AI coding environments on Debian/Ubuntu-style Linux systems.

Installs AI coding CLI tools, deploys shared coding rules, and sets up statuslines.

The included `RULES.md` reflects personal coding preferences. Review it before installing: those rules may not suit every developer, project, or task.

## Quick start

```bash
git clone https://github.com/bradsec/vibespec.git
cd vibespec
bash vibespec.sh
```

Or run directly without cloning (scripts load from GitHub):

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/bradsec/vibespec/main/vibespec.sh)
```

> Review scripts before running: `less vibespec.sh`

## What it does

| Menu option | What it installs |
|-------------|-----------------|
| CLI Tools | nvm, Claude Code, Codex, Antigravity CLI, plus verify, replace, and full-removal actions |
| Coding Rules | Deploys `RULES.md` to each tool's config path with the correct filename header; Claude Code and Codex also accept custom profile directories |
| Status Lines | Installs or resets statusline configuration for Claude Code, Codex, and Antigravity CLI; Claude Code and Codex also accept custom profile directories |
| Mirror Profiles | Copies rules, statusline, plugins, skills, agents, commands, hooks, MCP servers, and permissions from one Claude Code or Codex profile directory to another, without credentials or session data |

Move with the arrow keys or `j`/`k`, select with Enter, and press `q` to go back or exit. Items marked `!` replace or remove existing software or configuration. The menus adapt to terminals down to 60x20, and `NO_COLOR` or `TERM=dumb` turns colors off. Without a terminal, the menu prints a numbered list and reads the choice from standard input.

The menu uses local scripts when the repo is cloned. When run directly from GitHub, it fetches helper scripts from the `main` branch as needed.

## AI coding rules (`RULES.md`)

`RULES.md` is the source-of-truth instruction file deployed to all AI coding tools. It is written to be model-agnostic and deliberately lean: short, concrete directives that steer for the best results without burning the limited instruction budget that every model and project shares. It covers: working style, subagents, implementation, testing and verification, security and safety, dependencies and tooling, documentation, Git, and communication.

The communication guidance draws on [Humanizer](https://github.com/blader/humanizer), adapted for technical work and preserving factual accuracy. Implementation guidance also draws on [Ponytail](https://github.com/DietrichGebert/ponytail): understand affected callers, reuse platform capabilities, and simplify without sacrificing correctness or accessibility.

The rules follow the vendors' current prompting guidance for [Claude Opus 5.6](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5-6), [Claude Sonnet 5.6](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-sonnet-5-6), and [GPT-6.3 Astra](https://developers.openai.com/api/docs/guides/latest-model): fewer check-ins, no repeated passing checks, short progress updates, and complete final reports. Google's [Gemini Helium](https://blog.google/innovation-and-ai/models-and-research/gemini-models/introducing-gemini-helium/) release adds no guidance for instruction files; Antigravity CLI loads the same rules from [`~/.gemini/AGENTS.md`](https://antigravity.google/docs/rules), within its 24,000-byte limit per file. The file stays under the [200 lines](https://code.claude.com/docs/en/memory) Claude Code recommends. Instruction files are context, not enforcement: put rules that must always hold in hooks or permission settings. Keep project build and test commands in each repository's own `CLAUDE.md` or `AGENTS.md`.

Each tool receives a copy with its first line set to `# <filename>` (e.g. `# CLAUDE.md`, `# AGENTS.md`).

Rule installation fetches the current `RULES.md` from GitHub when possible, then falls back to the local file. Existing config files are compared before replacement. When a change is needed, the old file is backed up with a dated `.bak` suffix and the script prints both SHA256 hashes. Repeated replacements on the same day use numbered suffixes such as `.bak.1` to preserve earlier backups. Installation rejects content without the `# RULES.md` header and a nonempty body before changing existing rules.

Cross-tool config paths:

| Tool | Config path |
|------|------------|
| Claude Code | `~/.claude/CLAUDE.md` |
| Codex | `~/.codex/AGENTS.md` |
| Antigravity CLI | `~/.gemini/AGENTS.md` |

For additional Claude Code or Codex profiles, choose the tool under `Custom profile` in the Coding Rules menu and enter the profile **directory** (an absolute path or `~/...`). Vibespec writes `CLAUDE.md` or `AGENTS.md` inside it. Standard rule installs also honor `$CLAUDE_CONFIG_DIR` and `$CODEX_HOME` when set. Custom installs leave other profiles alone and keep separate install-state entries.

## Requirements

- Debian/Ubuntu Linux
- `bash` 4+
- `curl` or `wget`
- `python3` for install-state tracking and some config file edits; Python 3.11+ for Codex statusline installation/reset and the installer tests
- `node` for Node-based CLIs and command-backed statusline formatters

The direct run command uses `curl` and Bash process substitution.

Node.js can be installed via nvm from the tools setup. Restart your terminal and run `nvm install --lts && nvm use --delete-prefix --lts` before installing Node-based CLIs.

If an old or broken Node.js install is being detected, use `Replace Node.js and nvm` from the CLI Tools menu. It removes apt-managed `nodejs`/`npm`, removes `~/.nvm`, reinstalls nvm, then installs and uses the LTS Node release.

`Verify installers` checks each installer source without installing anything. It confirms the install functions are present, queries the npm registry for the Claude Code package, and sends a read-only request to the Codex and Antigravity CLI installer URLs, reporting the HTTP status for each. The individual install options also run this check first and stop with `<tool> installer not available` rather than attempt an install whose source cannot be reached.

`Remove all agents and wipe their configuration` is a full teardown gated behind a typed `CONFIRM`. It uninstalls the npm packages and command shims for Claude Code, Codex, and Antigravity CLI, then deletes `~/.claude` (agents, skills, settings, chat history, projects, and saved memory), `~/.claude.json`, `~/.gemini/antigravity-cli`, the vibespec rule files in `~/.codex` and `~/.gemini`, the Codex statusline script and config entry, and the vibespec install state in `~/.config/vibespec`. It does not remove Node.js or nvm. There is no backup and the action cannot be undone.

## Install state

Successful tool, rules, and statusline installs are recorded in:

```text
~/.config/vibespec/installs.json
```

Set `VIBESPEC_STATE_DIR` to write that file somewhere else. If `python3` is not available, the installer continues and skips state recording.

## Status lines

Command-backed statusline scripts live in `statuslines/`. Codex uses its built-in footer items.

| Tool | Current behavior |
|------|------------------|
| Claude Code | Installs a documented command-backed statusline under `$CLAUDE_CONFIG_DIR` (default `~/.claude`). It shows context usage, rate limits (including optional gateway spend limits), git status, context-window token counts, session cost, model reasoning effort, and cache hit rate; git details refresh every five seconds from one `git status` call. It follows [`NO_COLOR`](https://no-color.org), and on narrow terminals (the `COLUMNS` Claude Code sets) it drops the account name first, then shortens the bars, then the reset times, then truncates the session name, then drops the pace warning; the second line drops the remote, then the cache detail, then the token counts, then the cost. |
| Codex | Configures supported built-in `tui.status_line` items in `$CODEX_HOME/config.toml` (default `~/.codex/config.toml`). Use `/statusline` in Codex to toggle and reorder footer items. |
| Antigravity CLI | Installs a command-backed formatter showing plan, model effort, context usage, each quota bucket (most used first), git status, token counts, estimated session cost, and the last turn's cache hit rate. It reads the [documented Antigravity payload](https://antigravity.google/docs/cli/statusline/), follows `NO_COLOR`, and uses `terminal_width` to shorten narrow lines. |

The `CACHE` segment shows the prompt-cache hit rate: the share of input tokens served from cache rather than reprocessed. It uses the session-wide `prompt_cache.hit_ratio` when the host reports it (Claude Code 2.1.251+), otherwise a per-turn estimate from the last response's token counts. A high rate (green) means cheaper, faster turns; a low rate (red) means more of the context was reprocessed. It is hidden when the host reports no cache fields or usable cache metrics. An explicit zero cache-read count still displays 0%. In Claude Code the segment also shows the cache state: `warm 5m` counts down to expiry, `cold re-cache 45.0k` means the cache has expired and shows how many tokens the next request re-caches, and `miss 2 (tools_changed)` counts unexpected misses with the likely cause of the last one.

The `5H` segment adds `→100% ~40m` when usage over the last hour is rising fast enough to reach the limit before the window resets. It needs at least ten minutes of samples, which the statusline keeps in a temp file per profile.

The `TOK` segment counts tokens currently in the context window (from the most recent API response), not the session total, and shows them against the window size when the host reports it. `$` is the estimated session cost in USD from the host, shown only when greater than zero.

Context usage prefers the host's `used_percentage`, falling back to `100 - remaining_percentage` without assuming a compaction threshold. Invalid usage metrics are omitted. Git commands have a one-second timeout per invocation, and the Claude Code remote label omits URL credentials, query parameters, and fragments. Claude Code field meanings follow its [statusline reference](https://code.claude.com/docs/en/statusline).

Existing malformed or non-object JSON settings cause installation and reset to stop without replacing the file. Command paths are shell-quoted so spaces and shell metacharacters are treated literally. Codex edits preserve multiline values and unrelated settings, validate the result with Python 3.11+ `tomllib`, and stop without changing the config for invalid TOML or unsupported layouts such as inline `tui` tables and dotted `tui.status_line` assignments.

Installs and resets replace `settings.json` and `config.toml` in one step (a temp file, then a rename) and write through a symlink to its target, so dotfile-managed configs stay symlinks. Formatter scripts are staged beside the installed copy, syntax-checked with `node --check` when node is available, and then renamed into place, so a failed download keeps the previous formatter. The Claude Code installer renders the statusline once with a sample payload and warns if that fails, and warns when the current directory's `.claude/settings.json` or `settings.local.json` sets its own `statusLine`, which takes precedence in that project.

The statusline menu also includes reset actions to restore each tool's original statusline behavior. The first Claude Code or Codex install keeps any statusline setting you had before in `$CLAUDE_CONFIG_DIR/statusline.vibespec-backup.json` or `$CODEX_HOME/status_line.vibespec-backup.json`; reset puts it back and deletes the backup, and without a backup it removes the setting so the tool uses its default. Resets leave unrelated config keys intact.

To install or reset a statusline in an additional Claude Code or Codex profile, choose its action under `Custom profile` in the Status Lines menu and enter the same profile directory used for the rules. The statusline script and settings or config file stay in that directory. To use the profile, launch the corresponding CLI with `CLAUDE_CONFIG_DIR` or `CODEX_HOME` set to that directory.

## Mirroring profiles

`Mirror Profiles` makes a second Claude Code or Codex profile run the same setup as an existing one, for example a personal and a work account on the same machine. Enter the source and target profile directories (absolute paths or `~/...`). Mirroring works between profiles of the same tool only.

Mirror copies a fixed list of paths and nothing else:

| Tool | Copied |
|------|--------|
| Claude Code | `CLAUDE.md`, `settings.json`, `hooks/`, `skills/`, `agents/`, `commands/`, `plugins/installed_plugins.json`, `plugins/known_marketplaces.json`, `plugins/cache/`, `plugins/marketplaces/`, and the `mcpServers` key of `.claude.json` |
| Codex | `AGENTS.md`, `config.toml`, `rules/`, `skills/`, `plugins/cache/` |

Credentials (`.credentials.json`, `auth.json`), sign-in and account state in `.claude.json`, history, sessions, projects, plugin data, and statusline backups are never copied. Files a future CLI version adds are not copied either, because mirror uses a fixed list.

The target ends up identical to the source for each listed path: items that exist only in the target, such as an extra skill or hook, are removed. Before changing anything, mirror prints a plan (`replace`, `create`, `remove`, or `skip` per path) and asks for confirmation. Close sessions that use the target profile first.

For `.claude.json`, mirror uses the file inside the profile directory when it exists (Claude Code writes it there when launched with `CLAUDE_CONFIG_DIR`), otherwise `~/.claude.json` for the default `~/.claude` profile.

Each run moves the target's previous files into `<target>/.vibespec-mirror-backup/<DDMMYYYY>/` (numbered `.1`, `.2` for later runs the same day), and copies the previous `.claude.json` to `global-config/.claude.json` there. To undo a mirror, delete the mirrored paths that the snapshot lacks (the source had them, the target did not), move the snapshot contents back into the target, and copy `global-config/.claude.json` back to the target's `.claude.json` location (`~/.claude.json` for the default profile). If a step fails, mirror stops, reports that the target is partial, and prints the snapshot path.

MCP servers and `settings.json` `env` entries can hold API keys or tokens. Before confirming, mirror lists the names of MCP servers, their environment variables, `env` keys, and `apiKeyHelper` that it will copy, without their values.

Copied config files (`settings.json`, `config.toml`, the rules file, and the Claude plugin index files) embed absolute paths to the source profile. Mirror rewrites those paths to the target profile, along with paths in the copied `mcpServers` entries. When the target path contains spaces or shell metacharacters, mirror lists files where a rewritten path sits in an unquoted shell command, which you need to quote by hand. A copied config file that was a symlink becomes a regular file in the target, so the shared file it pointed at stays unchanged. Files under `hooks/`, `skills/`, `agents/`, `commands/`, `rules/`, and the plugin directories are copied unchanged; mirror lists any of them that still reference the source profile. Target paths containing quotes or backslashes are rejected, as are targets where `plugins/` or `.vibespec-mirror-backup/` is a symlink, since mirror would then write outside the target. Codex mirroring requires Python 3.11+.

## Development

Run the test suite:

```bash
bash tests/config-rules.sh
bash tests/install-state.sh
bash tests/statusline-installers.sh
bash tests/statusline-scripts.sh
bash tests/mirror.sh
bash tests/menu.sh
```

Lint the shell scripts:

```bash
shellcheck vibespec.sh src/*.sh statuslines/*.sh tests/*.sh
```

## License

MIT
