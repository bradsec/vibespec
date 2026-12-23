#!/usr/bin/env node
// Antigravity CLI Statusline
// Config: ~/.gemini/antigravity-cli/settings.json
//   "statusLine": { "type": "command", "command": "node ~/.gemini/antigravity-cli/statusline.js" }
//
// Stdin JSON follows https://antigravity.google/docs/cli/statusline/. Fields
// used here, all optional:
//   model.{display_name, effort}, plan_tier, workspace.current_dir, cwd,
//   context_window.{used_percentage, remaining_percentage, context_window_size,
//     total_input_tokens, total_output_tokens, current_usage},
//   quota.<bucket>.{remaining_fraction, remaining_amount, reset_time, disabled},
//   cost.total_usd, terminal_width

const { execFileSync } = require('child_process');
const path = require('path');

// ── Visual helpers ─────────────────────────────────────────────────────────────

const R = '\x1b[0m';
// NO_COLOR (https://no-color.org): any non-empty value turns colors off.
const NO_COLOR = !!process.env.NO_COLOR;
function color(ansi, text) { return NO_COLOR ? String(text) : `${ansi}${text}${R}`; }

function bold(t)      { return color('\x1b[1m',           t); }
function white(t)     { return color('\x1b[97m',          t); }
function softBlue(t)  { return color('\x1b[38;5;111m',    t); }
function cyan(t)      { return color('\x1b[38;5;87m',     t); }
function green(t)     { return color('\x1b[38;5;120m',    t); }
function amber(t)     { return color('\x1b[38;5;214m',    t); }
function orange(t)    { return color('\x1b[38;5;208m',    t); }
function red(t)       { return color('\x1b[38;5;203m',    t); }
function critical(t)  { return color('\x1b[1;38;5;196m',  t); }
function mutedGray(t) { return color('\x1b[38;5;244m',    t); }

function usageColor(pct, text) {
  if (pct <  50) return green(text);
  if (pct <  65) return amber(text);
  if (pct <  80) return orange(text);
  if (pct <  92) return red(text);
  return critical(text);
}

function metricBar(label, pct, segments) {
  if (!Number.isFinite(pct)) return '';
  pct = Math.max(0, Math.min(100, pct));
  const filled = Math.round((pct / 100) * segments);
  const empty  = segments - filled;
  return `${cyan(bold(label))} ${usageColor(pct, '█'.repeat(filled))}${mutedGray('░'.repeat(empty))} ${bold(usageColor(pct, Math.round(pct) + '%'))}`;
}

// Cache hit-rate bar: inverted color ramp because a HIGH hit rate is healthy.
// Coloring by (100 - pct) reuses usageColor so 90% reads green, 10% reads red.
function cacheBar(label, pct, segments) {
  const clamped = Math.max(0, Math.min(100, pct));
  const filled  = Math.round((clamped / 100) * segments);
  const empty   = segments - filled;
  const inv      = 100 - clamped;
  return `${cyan(bold(label))} ${usageColor(inv, '█'.repeat(filled))}${mutedGray('░'.repeat(empty))} ${bold(usageColor(inv, Math.round(clamped) + '%'))}`;
}

// Per-turn cache hit rate: read tokens / all input tokens for the last API
// call. Returns null when fields are absent.
function turnCacheHitRate(currentUsage) {
  if (!currentUsage || currentUsage.cache_read_input_tokens == null) return null;
  const fresh = currentUsage.input_tokens ?? 0;
  const read  = currentUsage.cache_read_input_tokens ?? 0;
  const write = currentUsage.cache_creation_input_tokens ?? 0;
  if (![fresh, read, write].every(n => Number.isFinite(n) && n >= 0)) return null;
  const total = fresh + read + write;
  if (!Number.isFinite(total) || total <= 0) return null;
  return (read / total) * 100;
}

// Width of a rendered line in terminal columns, without ANSI codes.
function visibleWidth(text) {
  return [...text.replace(/\x1b\[[0-9;]*m/g, '')].length;
}

// The first layout that fits `cols`, else the most compact one.
function fitLine(layouts, cols) {
  if (!Number.isFinite(cols) || cols <= 0) return layouts[0];
  return layouts.find((l) => visibleWidth(l) <= cols) || layouts[layouts.length - 1];
}

// " ↺ HH:MM", with the weekday when the reset is a day or more away.
function resetSuffix(isoTime) {
  const at = typeof isoTime === 'string' ? Date.parse(isoTime) : NaN;
  if (!Number.isFinite(at)) return '';
  const d = new Date(at);
  const hm = `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
  const day = at - Date.now() >= 24 * 60 * 60 * 1000
    ? `${['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][d.getDay()]} ` : '';
  return mutedGray(` ↺ ${day}${hm}`);
}

// Usage of each quota bucket, most used first. Bucket IDs come from the host
// (for example "gemini-weekly") and double as labels.
function quotaBuckets(quota) {
  if (!quota || typeof quota !== 'object') return [];
  return Object.entries(quota)
    .filter(([, q]) => q && !q.disabled)
    .map(([id, q]) => ({
      label: id.replace(/[^A-Za-z0-9]+/g, ' ').trim().toUpperCase(),
      used: Number.isFinite(q.remaining_fraction) ? (1 - q.remaining_fraction) * 100 : null,
      amount: Number.isFinite(q.remaining_amount) ? q.remaining_amount : null,
      reset: q.reset_time,
    }))
    .filter((b) => b.used !== null || b.amount !== null)
    .sort((a, b) => (b.used ?? -1) - (a.used ?? -1));
}

// ── Git status ─────────────────────────────────────────────────────────────────

// execFileSync with argument arrays: no shell involved, fixed arguments only.
// --no-optional-locks is a global git flag, so it goes before the subcommand.
function getGitInfo(cwd) {
  const opts = { cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], timeout: 1000 };
  const run = args => { try { return execFileSync('git', args, opts).trim(); } catch (_) { return null; } };
  // One call gives branch, ahead/behind and changed files. It fails outside a
  // repo, without git, or on timeout; omit Git then rather than show "clean".
  const status = run(['--no-optional-locks', 'status', '--porcelain=v2', '--branch']);
  if (status === null) return null;
  return parseGitStatus(status);
}

// Parses `git status --porcelain=v2 --branch` output.
function parseGitStatus(status) {
  let oid = null;
  let head = null;
  let unpushed = 0;
  let behind = 0;
  let dirtyCount = 0;
  for (const line of status.split('\n')) {
    if (!line) continue;
    if (!line.startsWith('# ')) { dirtyCount++; continue; }
    const [key, ...rest] = line.slice(2).split(' ');
    if (key === 'branch.oid') oid = rest[0];
    else if (key === 'branch.head') head = rest[0];
    else if (key === 'branch.ab') {
      unpushed = Math.abs(parseInt(rest[0], 10)) || 0;
      behind   = Math.abs(parseInt(rest[1], 10)) || 0;
    }
  }
  // Detached HEAD shows the short SHA, like `git rev-parse --short`.
  const branch = head && head !== '(detached)'
    ? head
    : (oid && oid !== '(initial)' ? oid.slice(0, 7) : '?');
  return { branch, dirtyCount, unpushed, behind };
}

// ── Main ───────────────────────────────────────────────────────────────────────

let input = '';
const stdinTimeout = setTimeout(() => process.exit(0), 3000);
process.stdin.setEncoding('utf8');
process.stdin.on('data', chunk => (input += chunk));
process.stdin.on('end', () => {
  clearTimeout(stdinTimeout);
  try {
    const data = JSON.parse(input);

    const modelRaw = data.model;
    const model    = (typeof modelRaw === 'object' ? modelRaw?.display_name : modelRaw) || 'Antigravity';
    const effort   = typeof modelRaw?.effort === 'string' ? mutedGray(` [${modelRaw.effort}]`) : '';
    const plan     = typeof data.plan_tier === 'string' && data.plan_tier ? green(data.plan_tier) : '';
    const dir      = data.workspace?.current_dir || data.cwd || process.cwd();
    const dirname  = path.basename(dir);
    const cw       = data.context_window || {};

    const fmt = n => n >= 1e6 ? (n/1e6).toFixed(1)+'M' : n >= 1e3 ? (n/1e3).toFixed(1)+'k' : String(n);

    // ── Context bar ─────────────────────────────────────────────────────────
    // Prefer used_percentage; use the complement of remaining_percentage as a
    // fallback for hosts that do not send it.
    const ctxPct = Number.isFinite(cw.used_percentage) ? cw.used_percentage
      : Number.isFinite(cw.remaining_percentage) ? 100 - cw.remaining_percentage : null;

    // ── Context occupancy tokens ───────────────────────────────────────────
    let tokenPart = '';
    const totalIn  = cw.total_input_tokens;
    const totalOut = cw.total_output_tokens;
    const winSize  = cw.context_window_size;
    if (totalIn != null) {
      tokenPart = `${cyan(bold('TOK'))} ${cyan(bold('IN'))} ${white(fmt(totalIn))}`;
      if (winSize) tokenPart += ` ${mutedGray('/')} ${white(fmt(winSize))}`;
      if (totalOut != null) {
        tokenPart += ` ${mutedGray('·')} ${cyan(bold('OUT'))} ${white(fmt(totalOut))}`;
      }
    }

    // ── Cost (session) ────────────────────────────────────────────────────
    let costPart = '';
    const costUsd = data.cost?.total_usd;
    if (typeof costUsd === 'number' && costUsd > 0) {
      costPart = `${cyan(bold('$'))} ${white(costUsd.toFixed(2))}`;
    }

    // ── Cache hit rate ────────────────────────────────────────────────────
    let cachePart = '';
    const hitRate = turnCacheHitRate(cw.current_usage);
    if (hitRate != null) {
      cachePart = cacheBar('CACHE', hitRate, 6);
    }

    // ── Quota ─────────────────────────────────────────────────────────────
    const buckets = quotaBuckets(data.quota);
    const bucketPart = (b, segments, resets) => (b.used !== null
      ? metricBar(b.label, b.used, segments)
      : `${cyan(bold(b.label))} ${white(fmt(b.amount))} left`) + (resets ? resetSuffix(b.reset) : '');

    // ── Git info ─────────────────────────────────────────────────────────────
    let gitPart = '';
    const git = getGitInfo(data.cwd || dir);
    if (git) {
      gitPart = `${cyan(bold('GIT'))} ${white(git.branch)}`;
      if (git.dirtyCount > 0) {
        gitPart += ` ${mutedGray('·')} ${cyan(bold('~'))}${white(String(git.dirtyCount))}`;
      } else {
        gitPart += ` ${mutedGray('·')} ${mutedGray('clean')}`;
      }
      if (git.unpushed > 0) {
        gitPart += ` ${mutedGray('·')} ${cyan(bold('↑'))}${white(String(git.unpushed))}`;
      }
      if (git.behind > 0) {
        gitPart += ` ${mutedGray('·')} ${cyan(bold('↓'))}${white(String(git.behind))}`;
      }
    }

    // ── Assemble ─────────────────────────────────────────────────────────────
    const sep    = mutedGray(' │ ');
    const dotSep = mutedGray(' · ');

    const cols = data.terminal_width;
    const line1For = ({ plan: withPlan, dir: withDir, bars, resets, quotas }) => {
      const left = [withPlan ? plan : '', softBlue(model) + effort, withDir ? white(dirname) : '']
        .filter(Boolean).join(sep);
      const right = [
        ctxPct === null ? '' : metricBar('CTX', ctxPct, bars ? 8 : 4),
        ...buckets.slice(0, quotas).map((b) => bucketPart(b, bars ? 6 : 3, resets)),
      ].filter(Boolean).join(dotSep);
      return right ? left + sep + right : left;
    };
    // Narrow terminals: drop the plan, then the reset times and bar length,
    // then all but the most used quota, then the directory.
    const line1 = fitLine([
      { plan: true, dir: true, bars: true, resets: true },
      { dir: true, bars: true, resets: true },
      { dir: true },
      { dir: true, quotas: 1 },
      { quotas: 1 },
    ].map(line1For), cols);
    const line2 = fitLine([
      [gitPart, tokenPart, costPart, cachePart],
      [gitPart, costPart, cachePart],
      [gitPart, cachePart],
    ].map((parts) => parts.filter(Boolean).join(dotSep)), cols);
    const output = line2 ? line1 + '\n' + line2 : line1;

    process.stdout.write(output);
  } catch (_) {
    // Silent fail — never break the statusline
  }
});
