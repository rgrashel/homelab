/**
 * Local SearXNG search provider for the DSH web seam.
 *
 * Zero-dependency ESM plugin (it lives in the profile directory, so DSH
 * packages are not importable from here). Registers the search provider
 * `searxng-local`, which queries a local SearXNG instance's JSON API.
 *
 * Entry config keys (env fallbacks shown):
 *   baseURL    SearXNG origin, default https://searxng.tail6fa71e.ts.net ($DSH_SEARXNG_BASE_URL)
 *   timeoutMs  request timeout, default 15000 ($DSH_SEARXNG_TIMEOUT_MS)
 *   maxResults max sources returned per search, default 10
 */

const PROVIDER_ID = "searxng-local";
const DEFAULT_BASE_URL = "https://searxng.tail6fa71e.ts.net";
const DEFAULT_TIMEOUT_MS = 15000;
const DEFAULT_MAX_RESULTS = 10;

class SearXNGSearchProvider {
	#baseURL;
	#timeoutMs;
	#maxResults;

	constructor({ baseURL, timeoutMs, maxResults }) {
		this.#baseURL = String(baseURL).replace(/\/+$/u, "");
		this.#timeoutMs = timeoutMs;
		this.#maxResults = maxResults;
	}

	get id() {
		return PROVIDER_ID;
	}

	/**
	 * Static availability: configured endpoint counts as available; connection
	 * failures surface as provider errors at call time.
	 */
	available() {
		return true;
	}

	async search(request, signal) {
		if (signal?.aborted === true) throw new Error("SearXNG search aborted");

		const url = new URL("/search", this.#baseURL);
		url.searchParams.set("q", request.query);
		url.searchParams.set("format", "json");

		const controller = new AbortController();
		const timer = setTimeout(
			() => controller.abort(new Error(`SearXNG at ${this.#baseURL} did not respond within ${this.#timeoutMs} ms`)),
			this.#timeoutMs,
		);
		const forwardAbort = () => controller.abort(signal.reason);
		signal?.addEventListener("abort", forwardAbort, { once: true });

		let response;
		try {
			response = await fetch(url, {
				method: "GET",
				headers: { accept: "application/json" },
				signal: controller.signal,
			});
		} catch (error) {
			clearTimeout(timer);
			signal?.removeEventListener("abort", forwardAbort);
			if (signal?.aborted === true) throw new Error("SearXNG search aborted");
			const reason = controller.signal.reason;
			throw new Error(
				`SearXNG search request to ${url} failed: ${reason instanceof Error ? reason.message : String(error)}`,
				{ cause: error },
			);
		}
		clearTimeout(timer);
		signal?.removeEventListener("abort", forwardAbort);

		if (!response.ok) {
			throw new Error(`SearXNG at ${this.#baseURL} answered HTTP ${response.status} for search; check that the JSON format is enabled on the instance`);
		}

		let body;
		try {
			body = await response.json();
		} catch (error) {
			throw new Error(`SearXNG at ${this.#baseURL} returned a non-JSON body; check that the JSON format is enabled on the instance`, { cause: error });
		}

		const sources = [];
		const seen = new Set();
		for (const item of body.results ?? []) {
			const itemUrl = typeof item.url === "string" ? item.url : "";
			if (itemUrl.length === 0 || seen.has(itemUrl)) continue;
			seen.add(itemUrl);
			const source = { url: itemUrl };
			if (typeof item.title === "string" && item.title.length > 0) source.title = item.title;
			if (typeof item.content === "string" && item.content.length > 0) source.snippet = item.content;
			if (typeof item.publishedDate === "string" && item.publishedDate.length > 0) source.publishedAt = item.publishedDate;
			sources.push(source);
			if (sources.length >= this.#maxResults) break;
		}

		if (sources.length === 0) {
			throw new Error(`SearXNG at ${this.#baseURL} returned no results for query ${JSON.stringify(request.query)}; check that at least one engine is enabled on the instance`);
		}

		return { sources, truncated: false };
	}
}

export const name = "web-search-searxng";
export const inject = ["web"];

export function apply(ctx, config) {
	const baseURL = config?.baseURL || process.env.DSH_SEARXNG_BASE_URL || DEFAULT_BASE_URL;
	const timeoutMs = Number(config?.timeoutMs ?? process.env.DSH_SEARXNG_TIMEOUT_MS ?? DEFAULT_TIMEOUT_MS);
	const maxResults = Number(config?.maxResults ?? DEFAULT_MAX_RESULTS);
	if (!Number.isFinite(timeoutMs) || timeoutMs <= 0) throw new Error("web-search-searxng: timeoutMs must be a positive number");
	if (!Number.isFinite(maxResults) || maxResults <= 0) throw new Error("web-search-searxng: maxResults must be a positive number");
	const provider = new SearXNGSearchProvider({ baseURL, timeoutMs, maxResults });
	ctx.web.registerSearchProvider(provider);
}
