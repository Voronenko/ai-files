// Command Code mod: compact ai-files statusline (🦝) for Command Code.
// Inspired by cmdc-statusline (holtwood/cmdc-statusline) + local config/claude/statusline.sh.
// Shows: model | cwd | git repo@branch | repo-memory count | ai-files session | Z.AI quota | ctx%.
// Install: cp/symlink to ~/.commandcode/mods/ai-statusline.ts (or cmd --mod ./this-file.ts)
// Config: optional ~/.commandcode/ai-files-statusline.json or <project>/.commandcode/ai-files-statusline.json
//   { "quota": true, "memory": true, "session": true, "ctx": true, "git": true, "ascii": false }

import {existsSync, readFileSync, statSync, writeFileSync, mkdirSync} from 'node:fs';
import {homedir} from 'node:os';
import {basename, join} from 'node:path';

type ModApi = {
	name: string;
	cwd: string;
	ui: {
		capabilities?: {status?: boolean; surface?: boolean};
		setStatus(text: string | null): unknown;
		notify(message: string, level?: 'info' | 'warning' | 'error'): void;
	};
	hooks(hooks: Record<string, unknown>): unknown;
	on(event: string, handler: (event: unknown) => void): unknown;
	exec(options: {command: string; args?: string[]; cwd?: string; signal?: AbortSignal}): Promise<{stdout: string; stderr: string; code: number}>;
	getContextUsage?: () => {tokens?: number | null; contextWindow?: number | null; percent?: number | null} | undefined;
	getModel?: () => string | undefined;
	getEffort?: () => string | undefined;
	getSessionName?: () => string | undefined;
	getFlag?: (name: string) => unknown;
	addCommand(command: {name: string; description?: string; handler: (ctx: {args?: unknown}) => unknown}): unknown;
};

type Usage = {inputTokens?: number; outputTokens?: number; cacheReadTokens?: number; cacheWriteTokens?: number};
type ModelEvent = {model?: string; effort?: string; usage?: Usage; sessionId?: string};
type SessionEvent = {sessionId?: string; source?: string; title?: unknown};
type ConfigChangedEvent = {setting?: string; value?: unknown};

const SEP = ' │ ';
const GIT_TTL_MS = 5000;
const QUOTA_TTL_MS = 60000;
const MEMORY_TTL_MS = 30000;
const SESSION_TTL_MS = 2000;
const MARGIN = 3;
const QUOTA_CACHE = '/dev/shm/zai-quota-cache.json';
const QUOTA_URL = 'https://api.z.ai/api/monitor/usage/quota/limit';

const ANSI = {
	reset: '\x1b[0m',
	bold: '\x1b[1m',
	dim: '\x1b[2m',
	red: '\x1b[31m',
	green: '\x1b[32m',
	yellow: '\x1b[33m',
	blue: '\x1b[34m',
	magenta: '\x1b[35m',
	cyan: '\x1b[36m',
	gray: '\x1b[90m',
};

type Config = {
	quota?: boolean;
	memory?: boolean;
	session?: boolean;
	ctx?: boolean;
	git?: boolean;
	ascii?: boolean;
	color?: boolean;
	repoBranch?: boolean; // show repo@branch instead of just branch
};

const DEFAULTS: Required<Config> = {
	quota: true,
	memory: true,
	session: true,
	ctx: true,
	git: true,
	ascii: false,
	color: true,
	repoBranch: true,
};

function readJson(path: string): Record<string, unknown> | undefined {
	try {
		if (!existsSync(path)) return undefined;
		return JSON.parse(readFileSync(path, 'utf8')) as Record<string, unknown>;
	} catch {
		return undefined;
	}
}

function loadConfig(cwd: string): Required<Config> {
	const merged: Record<string, unknown> = {...DEFAULTS};
	for (const p of [join(homedir(), '.commandcode', 'ai-files-statusline.json'), join(cwd, '.commandcode', 'ai-files-statusline.json')]) {
		const obj = readJson(p);
		if (obj && typeof obj === 'object') {
			for (const [k, v] of Object.entries(obj)) {
				if (k in DEFAULTS && typeof v === typeof (DEFAULTS as any)[k]) merged[k] = v;
			}
		}
	}
	return merged as Required<Config>;
}

function stripAnsi(s: string): string {
	return s.replace(/\x1b\[[0-9;]*m/g, '');
}
function visibleLen(s: string): number {
	let w = 0;
	for (const ch of stripAnsi(s)) w += /[\u{1100}-\u{115F}\u{2E80}-\u{A4CF}\u{AC00}-\u{D7A3}\u{F900}-\u{FAFF}\u{FE10}-\u{FE6F}\u{FF00}-\u{FF60}\u{FFE0}-\u{FFE6}\u{1F300}-\u{1FAFF}\u{20000}-\u{3FFFD}]/u.test(ch) ? 2 : 1;
	return w;
}
function trunc(s: string, max: number): string {
	if (visibleLen(s) <= max) return s;
	let w = 0;
	let out = '';
	for (const ch of s) {
		const cw = /[\u{1100}-\u{115F}\u{2E80}-\u{A4CF}\u{AC00}-\u{D7A3}\u{F900}-\u{FAFF}\u{FE10}-\u{FE6F}\u{FF00}-\u{FF60}\u{FFE0}-\u{FFE6}\u{1F300}-\u{1FAFF}\u{20000}-\u{3FFFD}]/u.test(ch) ? 2 : 1;
		if (w + cw > max - 1) break;
		w += cw;
		out += ch;
	}
	return out + '…';
}

function paint(code: string, text: string, on: boolean): string {
	return on ? `${code}${text}${ANSI.reset}` : text;
}

function shortModel(model: string): string {
	const i = model.lastIndexOf('/');
	return i === -1 ? model : model.slice(i + 1);
}

function formatTokens(n: number): string {
	if (n < 1000) return String(n);
	if (n < 10000) return `${(n / 1000).toFixed(1)}k`;
	if (n < 1000000) return `${Math.round(n / 1000)}k`;
	const m = n / 1000000;
	return `${m >= 10 ? Math.round(m) : m.toFixed(1)}M`;
}

function pctColor(pct: number): string {
	if (pct >= 90) return ANSI.red;
	if (pct >= 75) return ANSI.yellow;
	return ANSI.green;
}

function quotaColor(pct: number): string {
	if (pct >= 90) return ANSI.red;
	if (pct >= 70) return ANSI.yellow;
	return ANSI.gray;
}

function readSessionName(cwd: string): string | undefined {
	const p = join(cwd, '.ai-files', 'sessions', '.current-session');
	try {
		if (!existsSync(p)) return undefined;
		const raw = readFileSync(p, 'utf8').replace(/\r?\n/g, '').trim();
		if (!raw) return undefined;
		const base = basename(raw).replace(/^[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{4}-/, '').replace(/\.md$/, '');
		return base || undefined;
	} catch {
		return undefined;
	}
}

function findRepoMemorySqlite(cwd: string): string | undefined {
	for (const cfg of [join(cwd, '.claude', 'config.json'), join(cwd, '.mcp.json'), join(cwd, 'mcp.json')]) {
		const obj = readJson(cfg);
		const servers = obj?.mcpServers as Record<string, any> | undefined;
		const rm = servers?.['repo-memory'];
		if (!rm) continue;
		const p = rm?.env?.MCP_MEMORY_SQLITE_PATH;
		if (typeof p === 'string' && p) return p.startsWith('/') ? p : join(cwd, p);
		// configured but no sqlite path; still considered present
		return '';
	}
	return undefined;
}

function hasRepoMemoryConfig(cwd: string): boolean {
	return findRepoMemorySqlite(cwd) !== undefined;
}

function readSqliteCount(dbPath: string): number | undefined {
	try {
		if (!dbPath || !existsSync(dbPath)) return undefined;
		// cheap: use sqlite3 if present synchronously via file read not possible; leave to exec path
		return undefined;
	} catch {
		return undefined;
	}
}

async function getRepoMemoryCount(cmd: ModApi): Promise<number | undefined> {
	const cfgPath = findRepoMemorySqlite(cmd.cwd);
	if (cfgPath === undefined) return undefined; // not configured
	// prefer repo-memory CLI
	try {
		const r = await cmd.exec({command: 'bash', args: ['-lc', 'command -v repo-memory >/dev/null 2>&1 && repo-memory count 2>/dev/null'], cwd: cmd.cwd});
		const n = parseInt((r.stdout || '').trim(), 10);
		if (Number.isFinite(n) && r.code === 0) return n;
	} catch {}
	// sqlite fallback
	const dbPath = cfgPath || undefined;
	if (dbPath && existsSync(dbPath)) {
		try {
			const r = await cmd.exec({command: 'sqlite3', args: [dbPath, 'SELECT COUNT(*) FROM memories'], cwd: cmd.cwd});
			const n = parseInt((r.stdout || '').trim(), 10);
			if (Number.isFinite(n) && r.code === 0) return n;
		} catch {}
	}
	// configured but unknown count
	return 0;
}

async function readZaiKeyFromSettings(cmd: ModApi): Promise<string | undefined> {
	if (process.env.ZAI_API_KEY) return process.env.ZAI_API_KEY;
	const settings = readJson(join(homedir(), '.claude', 'settings.json'));
	const helper = settings?.apiKeyHelper;
	if (typeof helper !== 'string' || !helper.trim()) return undefined;
	try {
		const r = await cmd.exec({command: 'bash', args: ['-lc', helper], cwd: cmd.cwd});
		const out = (r.stdout || '').trim();
		return r.code === 0 && out ? out : undefined;
	} catch {
		return undefined;
	}
}

type Quota = {percent: number; resetAt?: number; stale?: boolean};

function readQuotaCache(): {quota?: Quota; fresh: boolean} {
	try {
		if (!existsSync(QUOTA_CACHE)) return {fresh: false};
		const age = (Date.now() - statSync(QUOTA_CACHE).mtimeMs) / 1000;
		const obj = JSON.parse(readFileSync(QUOTA_CACHE, 'utf8')) as any;
		const lim = (obj?.data?.limits || []).find((l: any) => l?.type === 'TOKENS_LIMIT');
		if (!lim || typeof lim.percentage !== 'number') return {fresh: age < QUOTA_TTL_MS / 1000};
		return {quota: {percent: lim.percentage, resetAt: typeof lim.nextResetTime === 'number' ? lim.nextResetTime : undefined}, fresh: age < QUOTA_TTL_MS / 1000};
	} catch {
		return {fresh: false};
	}
}

async function fetchQuota(cmd: ModApi): Promise<Quota | undefined> {
	const cached = readQuotaCache();
	if (cached.fresh) return cached.quota;
	const key = await readZaiKeyFromSettings(cmd);
	if (!key) return cached.quota;
	try {
		const res = await fetch(QUOTA_URL, {headers: {Authorization: `Bearer ${key}`, Accept: 'application/json'}, signal: AbortSignal.timeout(3000)});
		if (!res.ok) return cached.quota;
		const text = await res.text();
		if (text) {
			try { mkdirSync('/dev/shm', {recursive: true}); } catch {}
			try { writeFileSync(QUOTA_CACHE, text, 'utf8'); } catch {}
		}
		const obj = JSON.parse(text) as any;
		const lim = (obj?.data?.limits || []).find((l: any) => l?.type === 'TOKENS_LIMIT');
		if (!lim || typeof lim.percentage !== 'number') return cached.quota;
		return {percent: lim.percentage, resetAt: typeof lim.nextResetTime === 'number' ? lim.nextResetTime : undefined};
	} catch {
		return cached.quota;
	}
}

function formatQuota(quota: Quota, color: boolean): string {
	const p = Math.max(0, Math.min(999, Math.round(quota.percent)));
	let icon = '';
	if (p >= 90) icon = '🔥';
	let suffix = '';
	if (p >= 100 && quota.resetAt) {
		const remainingMs = quota.resetAt - Date.now();
		if (remainingMs > 0) {
			const min = Math.ceil(remainingMs / 60000);
			const h = Math.floor(min / 60);
			const m = min % 60;
			suffix = h > 0 ? ` (resets in ${h}h${m}m)` : ` (resets in ${m}m)`;
		}
	}
	const body = `${p}%${suffix}`;
	return `${icon}${paint(quotaColor(p), body, color)}`;
}

function isGlmModel(model?: string): boolean {
	const m = (model || '').toLowerCase();
	return m.includes('glm') || m.startsWith('z-ai/') || m.startsWith('zai-org/');
}

export default function (cmd: ModApi): void {
	const cfg = loadConfig(cmd.cwd);
	const color = cfg.color && !process.env.NO_COLOR && process.env.TERM !== 'dumb' && !cfg.ascii;
	const dim = (s: string) => paint(ANSI.dim, s, color);

	let model: string | undefined;
	let ctxTokens: number | undefined;
	let ctxWindow: number | undefined;
	let gitBranch: string | undefined;
	let gitRepo: string | undefined;
	let gitIsRepo = false;
	let memoryCount: number | undefined;
	let memoryCheckedAt = 0;
	let sessionName: string | undefined;
	let sessionCheckedAt = 0;
	let quota: Quota | undefined;
	let quotaCheckedAt = 0;
	let gitCheckedAt = 0;
	let refreshTimer: NodeJS.Timeout | undefined;
	let pending = false;

	const now = () => Date.now();
	const termWidth = (): number => {
		const cols = typeof process.stdout.columns === 'number' ? process.stdout.columns : Number(process.env.COLUMNS || 0);
		if (!Number.isFinite(cols) || cols <= 0) return 0;
		return Math.max(20, cols - MARGIN);
	};

	const syncFromHost = (): void => {
		try { model = cmd.getModel?.() || model; } catch {}
		try {
			const cu = cmd.getContextUsage?.();
			if (cu && typeof cu === 'object') {
				if (typeof cu.tokens === 'number' && Number.isFinite(cu.tokens) && cu.tokens > 0) ctxTokens = cu.tokens;
				if (typeof cu.contextWindow === 'number' && Number.isFinite(cu.contextWindow) && cu.contextWindow > 0) ctxWindow = cu.contextWindow;
				// if only percent is available, derive tokens? keep as-is; percent is rendered from tokens/window.
			}
		} catch {}
	};

	const paintStatus = (): void => {
		if (cmd.ui.capabilities?.status === false) return;
		const parts: Array<{key: string; text: string; prio: number}> = [];
		const add = (key: string, text: string | undefined, prio: number) => { if (text) parts.push({key, text, prio}); };

		const modelText = model ? paint(ANSI.bold + ANSI.cyan, shortModel(model), color) : paint(ANSI.bold + ANSI.cyan, 'cmdc', color);
		add('model', `🦝 [${modelText}]`, 100);

		const dir = paint(ANSI.yellow, basename(cmd.cwd) || cmd.cwd, color);
		add('dir', `📁 ${dir}`, 90);

		if (cfg.git && gitIsRepo && gitBranch) {
			const repo = gitRepo || basename(cmd.cwd);
			const label = cfg.repoBranch && repo ? `${repo}@${gitBranch}` : gitBranch;
			add('git', `🌿 ${paint(ANSI.magenta, label, color)}`, 70);
		}

		if (cfg.memory && memoryCount !== undefined && memoryCount > 0) {
			add('mem', `🧠 ${paint(ANSI.cyan, String(memoryCount), color)}`, 60);
		}

		if (cfg.session) {
			if (sessionName) add('session', `🎯 ${paint(ANSI.green, sessionName, color)}`, 50);
			else add('session', `🚫 ${paint(ANSI.gray, 'NO SESSION', color)}`, 10);
		}

		if (cfg.ctx && typeof ctxTokens === 'number' && ctxTokens > 0) {
			const used = formatTokens(ctxTokens);
			if (typeof ctxWindow === 'number' && ctxWindow > 0) {
				const pct = Math.max(0, Math.min(999, Math.round((ctxTokens / ctxWindow) * 100)));
				add('ctx', `ctx ${paint(pctColor(pct), `${used}/${formatTokens(ctxWindow)} ${pct}%`, color)}`, 80);
			} else {
				add('ctx', `ctx ${paint(ANSI.gray, used, color)}`, 80);
			}
		}

		if (cfg.quota && quota && isGlmModel(model)) {
			add('quota', `📊 ${formatQuota(quota, color)}`, 40);
		}

		// Fit to width by dropping low-priority optional segments (keep model always).
		const max = termWidth();
		const fits = (items: typeof parts) => max === 0 || visibleLen(items.map(p => p.text).join(dim(SEP))) <= max;
		let items = parts.slice();
		const tryDrop = (key: string) => {
			if (fits(items)) return;
			const idx = items.findIndex(p => p.key === key);
			if (idx >= 0) items = items.slice(0, idx).concat(items.slice(idx + 1));
		};
		for (const k of ['session', 'quota', 'mem', 'ctx', 'git', 'dir']) {
			if (!fits(items)) tryDrop(k);
		}
		let line = items.map(p => p.text).join(dim(SEP));
		if (max > 0 && visibleLen(line) > max) line = trunc(line, max);
		cmd.ui.setStatus(line || null);
	};

	const refresh = async (force = false): Promise<void> => {
		if (pending) return;
		pending = true;
		try {
			syncFromHost();
			const tasks: Promise<void>[] = [];

			if (cfg.git && (force || now() - gitCheckedAt > GIT_TTL_MS)) {
				gitCheckedAt = now();
				tasks.push((async () => {
					try {
						const r = await cmd.exec({command: 'git', args: ['rev-parse', '--is-inside-work-tree'], cwd: cmd.cwd});
						gitIsRepo = r.code === 0 && r.stdout.trim() === 'true';
						if (!gitIsRepo) { gitBranch = undefined; gitRepo = undefined; return; }
						const b = await cmd.exec({command: 'git', args: ['branch', '--show-current'], cwd: cmd.cwd});
						gitBranch = b.stdout.trim() || undefined;
						const t = await cmd.exec({command: 'git', args: ['rev-parse', '--show-toplevel'], cwd: cmd.cwd});
						gitRepo = t.code === 0 ? basename(t.stdout.trim()) : basename(cmd.cwd);
					} catch {
						gitIsRepo = false;
					}
				})());
			}

			if (cfg.memory && hasRepoMemoryConfig(cmd.cwd) && (force || now() - memoryCheckedAt > MEMORY_TTL_MS)) {
				memoryCheckedAt = now();
				tasks.push((async () => {
					try { memoryCount = await getRepoMemoryCount(cmd); } catch { /* keep */ }
				})());
			}

			if (cfg.session && (force || now() - sessionCheckedAt > SESSION_TTL_MS)) {
				sessionCheckedAt = now();
				tasks.push((async () => {
					try { sessionName = readSessionName(cmd.cwd); } catch { sessionName = undefined; }
				})());
			}

			if (cfg.quota && isGlmModel(model) && (force || now() - quotaCheckedAt > QUOTA_TTL_MS)) {
				quotaCheckedAt = now();
				tasks.push((async () => {
					try { quota = await fetchQuota(cmd); } catch { /* keep */ }
				})());
			}

			if (tasks.length) await Promise.allSettled(tasks);
			paintStatus();
		} finally {
			pending = false;
		}
	};

	const schedule = (force = false) => { void refresh(force); };

	const startTimer = () => {
		if (refreshTimer) return;
		refreshTimer = setInterval(() => {
			// re-check cheap/local stuff; remote quota/git have TTL guards
			schedule(false);
		}, 5000);
		(refreshTimer as any).unref?.();
	};
	const stopTimer = () => {
		if (refreshTimer) { clearInterval(refreshTimer); refreshTimer = undefined; }
	};

	const onResize = () => paintStatus();
	process.stdout.on?.('resize', onResize);

	cmd.hooks({
		onSessionStart: () => {
			startTimer();
			schedule(true);
		},
		onSessionEnd: () => {
			stopTimer();
			process.stdout.off?.('resize', onResize);
			try { cmd.ui.setStatus(null); } catch {}
		},
	});

	cmd.on('run_start', () => schedule(false));
	cmd.on('turn_end', () => schedule(false));
	cmd.on('session_titled', (e: any) => {
		if (e && typeof e.title === 'string' && e.title.trim()) {
			// keep .ai-files session as primary, but don't lose visibility
		}
		schedule(false);
	});
	cmd.on('config_setting_changed', (e: any) => {
		const ev = e as ConfigChangedEvent;
		if (ev?.setting === 'model' && typeof ev.value === 'string') model = ev.value;
		schedule(false);
	});
	cmd.on('model_request_start', (e: any) => {
		const ev = e as ModelEvent;
		if (typeof ev?.model === 'string') model = ev.model;
		schedule(false);
	});
	cmd.on('model_request_end', (e: any) => {
		const ev = e as ModelEvent;
		if (typeof ev?.model === 'string') model = ev.model;
		const u = ev?.usage;
		if (u && typeof u.inputTokens === 'number') {
			ctxTokens = u.inputTokens;
		}
		syncFromHost();
		schedule(true);
	});
	cmd.on('compaction_done', () => { ctxTokens = undefined; schedule(true); });

	cmd.addCommand({
		name: 'ai-files-statusline',
		description: 'Show ai-statusline mod status (model/git/memory/session/quota/context)',
		handler: () => {
			const lines = [
				`model=${model ?? '-'}`,
				`cwd=${cmd.cwd}`,
				`git=${gitIsRepo ? `${gitRepo}@${gitBranch}` : '-'}`,
				`memory=${hasRepoMemoryConfig(cmd.cwd) ? (memoryCount ?? 'pending') : 'not-configured'}`,
				`ai-session=${sessionName ?? 'none'}`,
				`quota=${quota ? `${quota.percent}%` : (isGlmModel(model) ? 'pending/unavailable' : 'n/a (non-GLM)')}`,
				`ctx=${ctxTokens ?? '-'}${ctxWindow ? `/${ctxWindow}` : ''}`,
				`config=${JSON.stringify(cfg)}`,
				'Tip: hide overlapping built-ins via /statusline, keep mod output (legacy-mods) enabled.',
			];
			return {message: lines.join('\n')};
		},
	});

	// initial paint (in case loaded mid-session / before hooks fire)
	schedule(true);
}
