// collect_drops.js: reads per-kill gear drop chances from Wowhead Forever NPC pages, inside a browser tab.
//
// Wowhead answers scripts with 403, so this runs in a tab already on https://www.wowhead.com/forever/
// (same-origin fetch). Steps (tools/gen_drops.py has the whole recipe):
//
//   1. Paste this file into the tab, then start:   DUDrops.start([5709, 3669, ...])
//      (the id list is what `python tools/gen_drops.py npcs <journal folder>` prints).
//   2. Poll:      DUDrops.status()       -> "done/total, failed, waiting, running"
//      DUDrops.retry() queues the failed ones again once the site answers normally.
//   3. Collect:   DUDrops.chunk(0), DUDrops.chunk(1), ... until it returns ""
//      Chunks cut the text at fixed lengths: concatenate them with nothing between, as tools/drops-raw.txt.
//
// Line format, one NPC per line:
//   <npc>:<kills>:<item>=<tenths of a percent>,<item>=<tenths>,...
//   <npc>:!<reason>                 (page failed or had no drops list)
// Gear only (item class 2 weapon or 4 armor, quality 2 or better) at 0.5% or more. A boss's own loot is counted
// out of its kills (outof == _totalCount); rows with another denominator are world drops and are left out, and
// so are the world drops that share it, which sit far below 0.5%.
//
// Polite by design: 3 requests at a time, 250 ms apart. A 403, 405 or 429 (the site's rate limit) pauses every
// worker for a minute, longer each time, and the page is asked again after the pause. The limit arrived after
// about 100 pages at that pace (2026-12-09); DUDrops.start(ids, { concurrency: 1, pauseMs: 1500 }) stays under it.
(function () {
	const CONCURRENCY = 3;
	const PAUSE_MS = 250;
	const COOLDOWN_MS = 60000;
	const CHUNK_CHARS = 8000;
	const MIN_TENTHS = 5;

	function sleep(ms) {
		return new Promise((r) => setTimeout(r, ms));
	}

	// The drops Listview's data array: bracket-matched from "data:[", parsed as a JS literal.
	function parseDrops(html) {
		const at = html.indexOf("id: 'drops'");
		if (at < 0) return { error: "nodrops" };
		const totalMatch = /_totalCount:\s*(\d+)/.exec(html.slice(at, at + 2000));
		const total = totalMatch ? Number(totalMatch[1]) : 0;
		const start = html.indexOf("data:[", at);
		if (start < 0) return { error: "nodata" };
		let i = start + 5;
		let depth = 0;
		let inString = null;
		for (; i < html.length; i++) {
			const c = html[i];
			if (inString) {
				if (c === "\\") i++;
				else if (c === inString) inString = null;
			} else if (c === '"' || c === "'") inString = c;
			else if (c === "[") depth++;
			else if (c === "]") {
				depth--;
				if (depth === 0) break;
			}
		}
		const rows = new Function("return " + html.slice(start + 5, i + 1))();
		return { total, rows };
	}

	function gear(total, rows) {
		const out = [];
		for (const r of rows) {
			if ((r.classs !== 2 && r.classs !== 4) || !(r.quality >= 2)) continue;
			if (!total || r.outof !== total || !(r.count > 0)) continue;
			const tenths = Math.round((r.count / r.outof) * 1000);
			if (tenths < MIN_TENTHS) continue;
			out.push(r.id + "=" + tenths);
		}
		return out;
	}

	const state = { queue: [], lines: {}, failed: 0, running: 0, total: 0, until: 0, strikes: 0 };

	async function cooldown() {
		while (Date.now() < state.until) await sleep(1000);
	}

	async function one(npc) {
		for (let attempt = 0; attempt < 4; attempt++) {
			await cooldown();
			let res;
			try {
				res = await fetch("/forever/npc=" + npc);
			} catch (e) {
				await sleep(2000);
				continue;
			}
			if (res.status === 429 || res.status === 403 || res.status === 405) {
				state.strikes++;
				state.until = Math.max(state.until, Date.now() + COOLDOWN_MS * state.strikes);
				continue;
			}
			if (!res.ok) return npc + ":!" + res.status;
			state.strikes = 0;
			const parsed = parseDrops(await res.text());
			if (parsed.error) return npc + ":!" + parsed.error;
			return npc + ":" + parsed.total + ":" + gear(parsed.total, parsed.rows).join(",");
		}
		return npc + ":!limited";
	}

	async function worker() {
		while (state.queue.length > 0) {
			const npc = state.queue.shift();
			let line;
			try {
				line = await one(npc);
			} catch (e) {
				line = npc + ":!" + String(e && e.message).replace(/[\s:;,]+/g, "_").slice(0, 40);
			}
			state.lines[npc] = line;
			await sleep(state.pause);
		}
		state.running--;
	}

	function run(npcs, opts) {
		state.queue = npcs.slice();
		state.pause = (opts && opts.pauseMs) || PAUSE_MS;
		const n = Math.min((opts && opts.concurrency) || CONCURRENCY, npcs.length);
		state.running += n;
		for (let k = 0; k < n; k++) worker();
	}

	function failedIds() {
		return Object.keys(state.lines)
			.filter((k) => state.lines[k].indexOf(":!") > 0)
			.map(Number);
	}

	window.DUDrops = {
		start(npcs, opts) {
			state.lines = {};
			state.total = npcs.length;
			run(npcs, opts);
			return "started " + npcs.length;
		},
		retry(opts) {
			const ids = failedIds();
			ids.forEach((id) => delete state.lines[id]);
			run(ids, opts);
			return "retrying " + ids.length;
		},
		status() {
			const wait = Math.max(0, Math.round((state.until - Date.now()) / 1000));
			return (
				Object.keys(state.lines).length + "/" + state.total + ", failed " + failedIds().length +
				", cooldown " + wait + " s, running " + state.running
			);
		},
		chunk(n) {
			const text = Object.keys(state.lines)
				.map((k) => state.lines[k])
				.join("\n");
			return text.slice(n * CHUNK_CHARS, (n + 1) * CHUNK_CHARS);
		},
	};
	return "DUDrops ready";
})();
