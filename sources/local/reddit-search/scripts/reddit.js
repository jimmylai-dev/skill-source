#!/usr/bin/env node
// reddit-search: Brave (discovery) + Arctic Shift (full text & comments)
// No Reddit credentials required. Node 18+ (native fetch).

const BRAVE_ENDPOINT = "https://api.search.brave.com/res/v1/web/search";
const ARCTIC = "https://arctic-shift.photon-reddit.com/api";
const UA = "reddit-search-skill/1.0";

// ---------- args ----------
function parseArgs(argv) {
	const o = {
		query: null,
		sub: null,
		num: 5,
		comments: 8,
		freshness: null,
		mode: "search",
		json: false,
		sort: "desc",
	};
	const rest = [];
	for (let i = 0; i < argv.length; i++) {
		const a = argv[i];
		if (a === "-r" || a === "--subreddit") o.sub = argv[++i].replace(/^\/?r\//, "");
		else if (a === "-n" || a === "--num") o.num = Math.min(20, parseInt(argv[++i], 10) || 5);
		else if (a === "-c" || a === "--comments") o.comments = parseInt(argv[++i], 10) || 0;
		else if (a === "--no-comments") o.comments = 0;
		else if (a === "--freshness") o.freshness = argv[++i];
		else if (a === "--browse") o.mode = "browse";
		else if (a === "--thread") { o.mode = "thread"; o.query = argv[++i]; }
		else if (a === "--json") o.json = true;
		else if (a === "--sort") o.sort = argv[++i];
		else if (a === "-h" || a === "--help") o.mode = "help";
		else rest.push(a);
	}
	if (!o.query && rest.length) o.query = rest.join(" ");
	return o;
}

const HELP = `reddit-search — search Reddit without hitting Reddit's anti-bot wall

USAGE
  reddit.js "<query>" [options]           Search via Brave, enrich via Arctic Shift
  reddit.js --browse -r <subreddit>       List recent posts in a subreddit
  reddit.js --thread <url|post_id>        Dump one thread + its comments

OPTIONS
  -r, --subreddit <name>   Restrict to a subreddit (e.g. rust, or r/rust)
  -n, --num <N>            Number of posts (default 5, max 20)
  -c, --comments <K>       Top comments per post (default 8, 0 to disable)
      --no-comments        Same as -c 0
      --freshness <p>      pd | pw | pm | py | YYYY-MM-DDtoYYYY-MM-DD  (search mode)
      --sort <desc|asc>    Browse ordering (default desc = newest)
      --json               Raw JSON output
  -h, --help               This help

NOTES
  * Requires BRAVE_API_KEY for search mode. --browse and --thread need no key.
  * Post scores come from Arctic Shift's /posts/ids (accurate).
    Comment scores are archive snapshots and are often unreliable.

EXAMPLES
  reddit.js "best rust web framework" -r rust -n 5
  reddit.js "moving to obsidian" --freshness py -c 5
  reddit.js --browse -r LocalLLaMA -n 10
  reddit.js --thread https://www.reddit.com/r/rust/comments/1oik7id/xyz/
`;

// ---------- helpers ----------
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function getJSON(url) {
	const res = await fetch(url, { headers: { "User-Agent": UA, Accept: "application/json" } });
	if (!res.ok) throw new Error(`HTTP ${res.status} for ${url}`);
	return res.json();
}

function postIdFrom(input) {
	if (!input) return null;
	const m = String(input).match(/comments\/([a-z0-9]+)/i);
	if (m) return m[1];
	if (/^t3_/.test(input)) return input.slice(3);
	if (/^[a-z0-9]{5,10}$/i.test(input)) return input;
	return null;
}

function decode(s) {
	return String(s ?? "")
		.replace(/<\/?strong>/g, "")
		.replace(/&#x27;/g, "'")
		.replace(/&quot;/g, '"')
		.replace(/&amp;/g, "&")
		.replace(/&lt;/g, "<")
		.replace(/&gt;/g, ">")
		.replace(/&nbsp;/g, " ");
}

function clip(s, n) {
	const t = decode(s).replace(/\s*\n\s*\n\s*/g, "\n").trim();
	return t.length > n ? t.slice(0, n).trimEnd() + "…" : t;
}

function when(utc) {
	if (!utc) return "";
	const d = new Date(utc * 1000);
	const days = Math.floor((Date.now() - d) / 86400000);
	const ago = days < 1 ? "today" : days < 30 ? `${days}d ago` : days < 365 ? `${Math.floor(days / 30)}mo ago` : `${Math.floor(days / 365)}y ago`;
	return `${d.toISOString().slice(0, 10)} (${ago})`;
}

// ---------- data sources ----------
async function braveSearch({ query, sub, num, freshness }) {
	const key = process.env.BRAVE_API_KEY;
	if (!key) {
		console.error("Error: BRAVE_API_KEY is not set.\nUse --browse -r <sub> or --thread <url> for keyless access.");
		process.exit(1);
	}
	const site = sub ? `site:reddit.com/r/${sub}` : "site:reddit.com";
	const u = new URL(BRAVE_ENDPOINT);
	u.searchParams.set("q", `${site} ${query}`);
	u.searchParams.set("count", String(Math.min(20, num * 2)));
	if (freshness) u.searchParams.set("freshness", freshness);

	const res = await fetch(u, {
		headers: { Accept: "application/json", "X-Subscription-Token": key, "User-Agent": UA },
	});
	if (res.status === 401 || res.status === 403) {
		console.error(`Error: Brave API rejected the key (HTTP ${res.status}). Check BRAVE_API_KEY.`);
		process.exit(1);
	}
	if (res.status === 429) {
		console.error("Error: Brave API rate limit hit (free tier is 1 req/sec, 2000/month).");
		process.exit(1);
	}
	if (!res.ok) throw new Error(`Brave HTTP ${res.status}`);

	const data = await res.json();
	const seen = new Set();
	const out = [];
	for (const r of data.web?.results ?? []) {
		const id = postIdFrom(r.url);
		if (!id || seen.has(id)) continue;
		seen.add(id);
		out.push({ id, url: r.url, title: decode(r.title).replace(/^r\/\S+ on Reddit:\s*/, ""), snippet: decode(r.description) });
		if (out.length >= num) break;
	}
	return out;
}

async function fetchPosts(ids) {
	if (!ids.length) return new Map();
	try {
		const d = await getJSON(`${ARCTIC}/posts/ids?ids=${ids.join(",")}`);
		return new Map((d.data ?? []).map((p) => [p.id, p]));
	} catch (e) {
		console.error(`Warning: Arctic Shift post lookup failed: ${e.message}`);
		process.exitCode = 2;
		return new Map();
	}
}

async function browseSub({ sub, num, sort }) {
	if (!sub) {
		console.error("Error: --browse requires -r <subreddit>");
		process.exit(1);
	}
	const d = await getJSON(`${ARCTIC}/posts/search?subreddit=${encodeURIComponent(sub)}&limit=${num}&sort=${sort}`);
	return (d.data ?? []).map((p) => ({ id: p.id, url: `https://www.reddit.com${p.permalink}`, title: decode(p.title), snippet: "" }));
}

async function fetchComments(postId, k) {
	if (!k) return [];
	try {
		const d = await getJSON(`${ARCTIC}/comments/search?link_id=${postId}&limit=100`);
		const rows = (d.data ?? []).filter((c) => c.body && !/^\[(removed|deleted)\]$/.test(c.body.trim()));
		rows.sort((a, b) => (b.score ?? 0) - (a.score ?? 0) || (b.body?.length ?? 0) - (a.body?.length ?? 0));
		const selected = rows.slice(0, k);
		selected.archivedCount = rows.length;
		return selected;
	} catch (e) {
		console.error(`Warning: Arctic Shift comment lookup failed: ${e.message}`);
		process.exitCode = 2;
		return Object.assign([], { failed: true });
	}
}

// ---------- render ----------
function render(items, opts) {
	const lines = [];
	if (!items.length) {
		lines.push("No results.");
		if (opts.mode === "search") lines.push("Try dropping -r, widening --freshness, or using fewer keywords.");
		return lines.join("\n");
	}
	items.forEach((it, i) => {
		const p = it.post;
		lines.push(`\n=== [${i + 1}] ${it.title} ===`);
		const archivedCount = it.comments?.archivedCount ?? it.comments?.length ?? 0;
		const staleMetadata = p && (p.score ?? 0) <= 1 && (p.num_comments ?? 0) === 0 && archivedCount > 0;
		if (p) {
			const sub = p.subreddit ? `r/${p.subreddit}` : "";
			if (staleMetadata) lines.push(`${sub}  |  ▲?  |  ${archivedCount}+ comments (metadata not yet archived)  |  ${when(p.created_utc)}`);
			else lines.push(`${sub}  |  ▲${p.score ?? "?"}  |  ${p.num_comments ?? "?"} comments  |  ${when(p.created_utc)}`);
		}
		lines.push(it.url);
		const body = p?.selftext?.trim();
		if (body) lines.push(`\n${clip(body, 900)}`);
		else if (it.snippet) lines.push(`\n${clip(it.snippet, 400)}`);
		else if (p?.url && !p.url.includes("reddit.com")) lines.push(`\nLink post → ${p.url}`);

		if (it.comments?.length) {
			if (staleMetadata) {
				lines.push(`\n--- ${it.comments.length} archived comments (scores not yet archived) ---`);
				for (const c of it.comments) lines.push(`  u/${c.author}: ${clip(c.body, 500).replace(/\n/g, "\n     ")}`);
			} else {
				lines.push(`\n--- top ${it.comments.length} comments (archive scores, treat as rough) ---`);
				for (const c of it.comments) lines.push(`  [▲${c.score ?? "?"}] u/${c.author}: ${clip(c.body, 500).replace(/\n/g, "\n     ")}`);
			}
		} else if (opts.comments > 0) {
			lines.push(it.comments?.failed
				? `\n(comments unavailable — the archive request failed)`
				: `\n(no comments retrieved — thread may be too new or not archived)`);
		}
	});
	return lines.join("\n");
}

// ---------- main ----------
(async () => {
	const opts = parseArgs(process.argv.slice(2));

	if (opts.mode === "help" || (!opts.query && opts.mode !== "browse")) {
		console.log(HELP);
		process.exit(opts.mode === "help" ? 0 : 1);
	}

	let items;
	if (opts.mode === "browse") items = await browseSub(opts);
	else if (opts.mode === "thread") {
		const id = postIdFrom(opts.query);
		if (!id) {
			console.error(`Error: could not parse a post id from "${opts.query}"`);
			process.exit(1);
		}
		items = [{ id, url: `https://www.reddit.com/comments/${id}`, title: `(thread ${id})`, snippet: "" }];
		if (!opts.comments) opts.comments = 30;
	} else items = await braveSearch(opts);

	const posts = await fetchPosts(items.map((i) => i.id));
	for (const it of items) {
		it.post = posts.get(it.id);
		if (it.post?.title) it.title = decode(it.post.title);
	}

	for (const it of items) {
		it.comments = await fetchComments(it.id, opts.comments);
		await sleep(120); // be polite to Arctic Shift
	}

	if (opts.json) console.log(JSON.stringify(items, null, 2));
	else console.log(render(items, opts));
})().catch((e) => {
	console.error(`Error: ${e.message}`);
	process.exit(1);
});
