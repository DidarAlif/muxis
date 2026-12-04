/**
 * MUXIS Public Ecosystem Stats & Telemetry API (/api/public/stats, /api/public/track-download, /api/public/visit)
 *
 * Tracks and aggregates real verifiable data across:
 * 1. GitHub repo (DidarAlif/muxis): stars, forks, watchers, releases, and cumulative binary downloads per OS.
 * 2. Live website downloads (D1 website_download_events): installer/package clicks per platform & asset.
 * 3. Active users & devices across all platforms (D1 users, user_devices, and deduplicated website_visitors).
 */

import { CloudEnv, sha256Hex } from './cloud_auth';

type JsonFn = (data: unknown, status?: number, extraHeaders?: Record<string, string>) => Response;
type ErrFn = (message: string, status?: number) => Response;

export interface StatsEnv extends CloudEnv {
  GITHUB_TOKEN?: string;
}

const GITHUB_OWNER_REPO = 'DidarAlif/muxis';
const GITHUB_CACHE_KEY = 'github_muxis_stats_v1';
const CACHE_TTL_MS = 5 * 60 * 1000; // 5 minutes standard refresh
const MANUAL_REFRESH_COOLDOWN_MS = 30 * 1000; // 30s cooldown on ?refresh=1

const TRACKABLE_PLATFORMS = new Set(['windows', 'android', 'ios', 'macos', 'linux', 'pwa', 'other']);

const ASSET_PLATFORM_MAP: Record<string, string> = {
  'windows-exe': 'windows',
  'windows-zip': 'windows',
  'android-apk': 'android',
  'android-aab': 'android',
  'ios-ipa': 'ios',
  'ios-zip': 'ios',
  'macos-dmg': 'macos',
  'linux-tar': 'linux',
  'pwa-app': 'pwa',
};

interface GitHubRepoSnapshot {
  stars: number;
  forks: number;
  watchers: number;
  openIssues: number;
  releasesCount: number;
  releaseDownloadsTotal: number;
  checksumDownloads: number;
  releaseDownloadsByPlatform: {
    windows: number;
    android: number;
    ios: number;
    macos: number;
    linux: number;
  };
  latestTag: string;
  latestName: string;
  latestPublishedAt: string;
  latestDownloads: number;
  fetchedAt: string;
}

let statsSchemaEnsured = false;

async function ensurePublicStatsSchema(db: D1Database): Promise<void> {
  if (statsSchemaEnsured) return;
  await db.batch([
    db.prepare(
      `CREATE TABLE IF NOT EXISTS website_download_events (
        id TEXT PRIMARY KEY,
        platform TEXT NOT NULL,
        asset_key TEXT NOT NULL,
        version TEXT NOT NULL DEFAULT '',
        page_path TEXT NOT NULL DEFAULT '/',
        ip_hash TEXT NOT NULL,
        created_at TEXT NOT NULL
      )`
    ),
    db.prepare(`CREATE INDEX IF NOT EXISTS idx_wde_platform ON website_download_events(platform, created_at DESC)`),
    db.prepare(`CREATE INDEX IF NOT EXISTS idx_wde_asset ON website_download_events(asset_key)`),
    db.prepare(
      `CREATE TABLE IF NOT EXISTS website_visitors (
        visitor_id TEXT PRIMARY KEY,
        platform TEXT NOT NULL,
        surface TEXT NOT NULL DEFAULT 'website',
        client_version TEXT NOT NULL DEFAULT '',
        first_seen_at TEXT NOT NULL,
        last_seen_at TEXT NOT NULL,
        visits INTEGER NOT NULL DEFAULT 1
      )`
    ),
    db.prepare(`CREATE INDEX IF NOT EXISTS idx_wv_platform_surface ON website_visitors(platform, surface)`),
    db.prepare(
      `CREATE TABLE IF NOT EXISTS public_github_cache (
        cache_key TEXT PRIMARY KEY,
        payload_json TEXT NOT NULL,
        fetched_at TEXT NOT NULL
      )`
    ),
  ]);
  statsSchemaEnsured = true;
}

function normalizePlatform(raw: unknown): string {
  const s = typeof raw === 'string' ? raw.trim().toLowerCase() : '';
  if (s === 'web' || s === 'pwa' || s === 'browser') return 'pwa';
  if (s === 'win' || s === 'win32' || s === 'windows') return 'windows';
  if (s === 'mac' || s === 'darwin' || s === 'macos') return 'macos';
  if (s === 'linux' || s === 'x11') return 'linux';
  if (s === 'android') return 'android';
  if (s === 'ios' || s === 'iphone' || s === 'ipad') return 'ios';
  return TRACKABLE_PLATFORMS.has(s) ? s : 'other';
}

function cleanStr(raw: unknown, maxLen: number): string {
  if (typeof raw !== 'string') return '';
  return raw.replace(/[\x00-\x1F\x7F]+/g, ' ').trim().slice(0, maxLen);
}

async function resolveVisitorIpHash(request: Request, env: StatsEnv): Promise<string> {
  const cfIp = request.headers.get('CF-Connecting-IP')?.trim();
  const xff = request.headers.get('X-Forwarded-For')?.split(',')[0]?.trim();
  const ip = (cfIp || xff || 'unknown-client').toLowerCase();
  const salt = env.MUXIS_JWT_SECRET || 'muxis-public-stats-ip-salt-v1';
  return sha256Hex(`muxis-stats-v1:${salt}:${ip}`);
}

function inferPlatformFromUA(ua: string): string {
  if (/iPhone|iPad|iPod/i.test(ua)) return 'ios';
  if (/Android/i.test(ua)) return 'android';
  if (/Windows/i.test(ua)) return 'windows';
  if (/Mac OS X|Macintosh/i.test(ua)) return 'macos';
  if (/Linux/i.test(ua)) return 'linux';
  return 'other';
}

function classifyReleaseAssetPlatform(name: string): 'windows' | 'android' | 'ios' | 'macos' | 'linux' | 'checksums' | null {
  if (/checksums/i.test(name)) return 'checksums';
  if (/Windows/i.test(name)) return 'windows';
  if (/Android/i.test(name)) return 'android';
  if (/iOS/i.test(name)) return 'ios';
  if (/macOS/i.test(name)) return 'macos';
  if (/Linux/i.test(name)) return 'linux';
  return null;
}

async function fetchLiveGitHubSnapshot(env: StatsEnv): Promise<GitHubRepoSnapshot> {
  const headers: Record<string, string> = {
    Accept: 'application/vnd.github+json',
    'User-Agent': 'Muxis-Public-Stats-Worker/1.2.29',
  };
  if (env.GITHUB_TOKEN) {
    headers.Authorization = `Bearer ${env.GITHUB_TOKEN}`;
  }

  const [repoRes, relPage1Res] = await Promise.all([
    fetch(`https://api.github.com/repos/${GITHUB_OWNER_REPO}`, { headers }),
    fetch(`https://api.github.com/repos/${GITHUB_OWNER_REPO}/releases?per_page=100&page=1`, { headers }),
  ]);

  if (!repoRes.ok) {
    throw new Error(`GitHub repo API returned ${repoRes.status}`);
  }
  if (!relPage1Res.ok) {
    throw new Error(`GitHub releases API returned ${relPage1Res.status}`);
  }

  const repoData = (await repoRes.json()) as {
    stargazers_count?: number;
    forks_count?: number;
    subscribers_count?: number;
    open_issues_count?: number;
  };

  type GhAsset = { name?: string; download_count?: number };
  type GhRelease = {
    tag_name?: string;
    name?: string;
    published_at?: string;
    draft?: boolean;
    assets?: GhAsset[];
  };

  const releases = (await relPage1Res.json()) as GhRelease[];
  if (Array.isArray(releases) && releases.length === 100) {
    const relPage2Res = await fetch(`https://api.github.com/repos/${GITHUB_OWNER_REPO}/releases?per_page=100&page=2`, {
      headers,
    });
    if (relPage2Res.ok) {
      const page2 = (await relPage2Res.json()) as GhRelease[];
      if (Array.isArray(page2) && page2.length > 0) releases.push(...page2);
    }
  }

  const byPlatform = { windows: 0, android: 0, ios: 0, macos: 0, linux: 0 };
  let releaseDownloadsTotal = 0;
  let checksumDownloads = 0;
  let latestTag = '';
  let latestName = '';
  let latestPublishedAt = '';
  let latestDownloads = 0;

  const publishedReleases = (Array.isArray(releases) ? releases : []).filter((r) => !r.draft);

  publishedReleases.forEach((rel, idx) => {
    let relBinaries = 0;
    for (const asset of rel.assets ?? []) {
      const count = Math.max(0, Number(asset.download_count || 0));
      const cat = classifyReleaseAssetPlatform(asset.name || '');
      if (cat === 'checksums') {
        checksumDownloads += count;
      } else if (cat) {
        byPlatform[cat] += count;
        releaseDownloadsTotal += count;
        relBinaries += count;
      }
    }
    if (idx === 0) {
      latestTag = rel.tag_name || '';
      latestName = rel.name || rel.tag_name || '';
      latestPublishedAt = rel.published_at || '';
      latestDownloads = relBinaries;
    }
  });

  return {
    stars: Math.max(0, Number(repoData.stargazers_count || 0)),
    forks: Math.max(0, Number(repoData.forks_count || 0)),
    watchers: Math.max(0, Number(repoData.subscribers_count || 0)),
    openIssues: Math.max(0, Number(repoData.open_issues_count || 0)),
    releasesCount: publishedReleases.length,
    releaseDownloadsTotal,
    checksumDownloads,
    releaseDownloadsByPlatform: byPlatform,
    latestTag,
    latestName,
    latestPublishedAt,
    latestDownloads,
    fetchedAt: new Date().toISOString(),
  };
}

async function getGitHubStats(
  db: D1Database,
  env: StatsEnv,
  forceRefresh: boolean
): Promise<{ snapshot: GitHubRepoSnapshot | null; live: boolean; stale: boolean; error: string | null }> {
  const cachedRow = await db
    .prepare(`SELECT payload_json, fetched_at FROM public_github_cache WHERE cache_key = ?`)
    .bind(GITHUB_CACHE_KEY)
    .first<{ payload_json: string; fetched_at: string }>();

  let cachedSnapshot: GitHubRepoSnapshot | null = null;
  let cacheAgeMs = Infinity;
  if (cachedRow?.payload_json) {
    try {
      cachedSnapshot = JSON.parse(cachedRow.payload_json) as GitHubRepoSnapshot;
      const t = Date.parse(cachedRow.fetched_at);
      if (!Number.isNaN(t)) cacheAgeMs = Math.max(0, Date.now() - t);
    } catch {
      cachedSnapshot = null;
    }
  }

  const ttlToCheck = forceRefresh ? MANUAL_REFRESH_COOLDOWN_MS : CACHE_TTL_MS;
  if (cachedSnapshot && cacheAgeMs < ttlToCheck) {
    return { snapshot: cachedSnapshot, live: false, stale: false, error: null };
  }

  try {
    const fresh = await fetchLiveGitHubSnapshot(env);
    await db
      .prepare(
        `INSERT INTO public_github_cache (cache_key, payload_json, fetched_at)
         VALUES (?, ?, ?)
         ON CONFLICT(cache_key) DO UPDATE SET payload_json = excluded.payload_json, fetched_at = excluded.fetched_at`
      )
      .bind(GITHUB_CACHE_KEY, JSON.stringify(fresh), fresh.fetchedAt)
      .run();
    return { snapshot: fresh, live: true, stale: false, error: null };
  } catch (err) {
    const msg = err instanceof Error ? err.message : 'GitHub fetch failed';
    if (cachedSnapshot) {
      return { snapshot: cachedSnapshot, live: false, stale: true, error: msg };
    }
    return { snapshot: null, live: false, stale: true, error: msg };
  }
}

async function getWebsiteDownloadAggregates(db: D1Database): Promise<{
  totalClicks: number;
  byPlatform: Record<string, number>;
  byAsset: Record<string, number>;
}> {
  const [platRes, assetRes] = await Promise.all([
    db
      .prepare(`SELECT LOWER(platform) AS platform, COUNT(*) AS clicks FROM website_download_events GROUP BY LOWER(platform)`)
      .all<{ platform: string; clicks: number }>(),
    db
      .prepare(`SELECT asset_key, COUNT(*) AS clicks FROM website_download_events GROUP BY asset_key`)
      .all<{ asset_key: string; clicks: number }>(),
  ]);

  const byPlatform: Record<string, number> = {
    windows: 0,
    android: 0,
    ios: 0,
    macos: 0,
    linux: 0,
    pwa: 0,
  };
  let totalClicks = 0;

  for (const r of platRes.results ?? []) {
    const p = normalizePlatform(r.platform);
    const c = Number(r.clicks || 0);
    if (p in byPlatform) byPlatform[p] += c;
    totalClicks += c;
  }

  const byAsset: Record<string, number> = {};
  for (const r of assetRes.results ?? []) {
    byAsset[r.asset_key] = Number(r.clicks || 0);
  }

  return { totalClicks, byPlatform, byAsset };
}

async function getUserAndDeviceAggregates(db: D1Database) {
  const [usersRow, devRes, visRes] = await Promise.all([
    db.prepare(`SELECT COUNT(*) AS total FROM users`).first<{ total: number }>().catch(() => ({ total: 0 })),
    db
      .prepare(
        `SELECT LOWER(platform) AS platform, COUNT(DISTINCT user_id) AS unique_users, COUNT(*) AS devices
         FROM user_devices
         GROUP BY LOWER(platform)`
      )
      .all<{ platform: string; unique_users: number; devices: number }>()
      .catch(() => ({ results: [] as Array<{ platform: string; unique_users: number; devices: number }> })),
    db
      .prepare(
        `SELECT LOWER(platform) AS platform, LOWER(surface) AS surface,
                COUNT(*) AS unique_visitors, COALESCE(SUM(visits), 0) AS total_visits
         FROM website_visitors
         GROUP BY LOWER(platform), LOWER(surface)`
      )
      .all<{ platform: string; surface: string; unique_visitors: number; total_visits: number }>()
      .catch(() => ({ results: [] as Array<{ platform: string; surface: string; unique_visitors: number; total_visits: number }> })),
  ]);

  const syncedByPlatform: Record<string, { uniqueUsers: number; devices: number }> = {
    windows: { uniqueUsers: 0, devices: 0 },
    android: { uniqueUsers: 0, devices: 0 },
    ios: { uniqueUsers: 0, devices: 0 },
    macos: { uniqueUsers: 0, devices: 0 },
    linux: { uniqueUsers: 0, devices: 0 },
    pwa: { uniqueUsers: 0, devices: 0 },
  };
  let syncedDevicesTotal = 0;

  for (const r of devRes.results ?? []) {
    const p = normalizePlatform(r.platform);
    const u = Number(r.unique_users || 0);
    const d = Number(r.devices || 0);
    if (p in syncedByPlatform) {
      syncedByPlatform[p].uniqueUsers += u;
      syncedByPlatform[p].devices += d;
    }
    syncedDevicesTotal += d;
  }

  const visitorsByPlatform: Record<string, { uniqueVisitors: number; pwaVisitors: number; totalVisits: number }> = {
    windows: { uniqueVisitors: 0, pwaVisitors: 0, totalVisits: 0 },
    android: { uniqueVisitors: 0, pwaVisitors: 0, totalVisits: 0 },
    ios: { uniqueVisitors: 0, pwaVisitors: 0, totalVisits: 0 },
    macos: { uniqueVisitors: 0, pwaVisitors: 0, totalVisits: 0 },
    linux: { uniqueVisitors: 0, pwaVisitors: 0, totalVisits: 0 },
    pwa: { uniqueVisitors: 0, pwaVisitors: 0, totalVisits: 0 },
  };
  let siteVisitorsTotal = 0;
  let pwaVisitorsTotal = 0;
  let totalPageVisits = 0;

  for (const r of visRes.results ?? []) {
    const p = normalizePlatform(r.platform);
    const uv = Number(r.unique_visitors || 0);
    const tv = Number(r.total_visits || 0);
    siteVisitorsTotal += uv;
    totalPageVisits += tv;
    if (r.surface === 'pwa') {
      pwaVisitorsTotal += uv;
      visitorsByPlatform.pwa.uniqueVisitors += uv;
      visitorsByPlatform.pwa.pwaVisitors += uv;
      visitorsByPlatform.pwa.totalVisits += tv;
    }
    if (p in visitorsByPlatform && p !== 'pwa') {
      visitorsByPlatform[p].uniqueVisitors += uv;
      visitorsByPlatform[p].totalVisits += tv;
      if (r.surface === 'pwa') {
        visitorsByPlatform[p].pwaVisitors += uv;
      }
    }
  }

  return {
    cloudAccounts: Number(usersRow?.total || 0),
    syncedDevicesTotal,
    syncedByPlatform,
    siteVisitorsTotal,
    pwaVisitorsTotal,
    totalPageVisits,
    visitorsByPlatform,
  };
}

export async function handlePublicStatsRoute(
  request: Request,
  env: StatsEnv,
  json: JsonFn,
  err: ErrFn
): Promise<Response | null> {
  const url = new URL(request.url);
  const path = url.pathname;

  if (
    path !== '/api/public/stats' &&
    path !== '/api/public/track-download' &&
    path !== '/api/public/visit'
  ) {
    return null;
  }

  if (!env.DB) {
    return err('Database service is not configured.', 503);
  }

  await ensurePublicStatsSchema(env.DB);

  // 1. Public aggregated stats endpoint
  if (path === '/api/public/stats' && request.method === 'GET') {
    const forceRefresh = url.searchParams.get('refresh') === '1';
    const [ghResult, websiteDownloads, users] = await Promise.all([
      getGitHubStats(env.DB, env, forceRefresh),
      getWebsiteDownloadAggregates(env.DB),
      getUserAndDeviceAggregates(env.DB),
    ]);

    const ghByPlat = ghResult.snapshot?.releaseDownloadsByPlatform ?? {
      windows: 0,
      android: 0,
      ios: 0,
      macos: 0,
      linux: 0,
    };

    const platformBreakdown = (['windows', 'android', 'ios', 'macos', 'linux'] as const).map((plat) => ({
      platform: plat,
      githubDownloads: ghByPlat[plat],
      websiteClicks: websiteDownloads.byPlatform[plat] || 0,
      syncedDevices: users.syncedByPlatform[plat]?.devices || 0,
      syncedUsers: users.syncedByPlatform[plat]?.uniqueUsers || 0,
      uniqueVisitors: users.visitorsByPlatform[plat]?.uniqueVisitors || 0,
      pwaVisitors: users.visitorsByPlatform[plat]?.pwaVisitors || 0,
    }));

    return json(
      {
        ok: true,
        repo: GITHUB_OWNER_REPO,
        repoUrl: `https://github.com/${GITHUB_OWNER_REPO}`,
        generatedAt: new Date().toISOString(),
        github: ghResult.snapshot
          ? {
              ...ghResult.snapshot,
              live: ghResult.live,
              stale: ghResult.stale,
              error: ghResult.error,
            }
          : {
              stars: null,
              forks: null,
              watchers: null,
              openIssues: null,
              releasesCount: null,
              releaseDownloadsTotal: null,
              checksumDownloads: null,
              releaseDownloadsByPlatform: null,
              latestTag: null,
              latestName: null,
              latestPublishedAt: null,
              latestDownloads: null,
              fetchedAt: null,
              live: false,
              stale: true,
              error: ghResult.error || 'GitHub API unavailable',
            },
        websiteDownloads,
        users,
        platforms: platformBreakdown,
      },
      200,
      {
        'Cache-Control': forceRefresh ? 'no-store' : 'public, max-age=60, s-maxage=60',
      }
    );
  }

  // 2. Track download event from website CTAs
  if (path === '/api/public/track-download' && request.method === 'POST') {
    let body: { asset_key?: unknown; platform?: unknown; version?: unknown; page_path?: unknown } = {};
    try {
      const text = await request.text();
      if (text) body = JSON.parse(text) as typeof body;
    } catch {
      return err('Invalid JSON request body.', 400);
    }

    const assetKey = cleanStr(body.asset_key, 40).toLowerCase() || 'unknown';
    const mappedPlatform = ASSET_PLATFORM_MAP[assetKey];
    const platform = mappedPlatform || normalizePlatform(body.platform || inferPlatformFromUA(request.headers.get('User-Agent') || ''));
    const version = cleanStr(body.version, 24) || '1.2.29';
    const pagePath = cleanStr(body.page_path, 80) || '/';
    const ipHash = await resolveVisitorIpHash(request, env);
    const now = new Date().toISOString();

    await env.DB
      .prepare(
        `INSERT INTO website_download_events (id, platform, asset_key, version, page_path, ip_hash, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?)`
      )
      .bind(crypto.randomUUID(), platform, assetKey, version, pagePath, ipHash, now)
      .run();

    const updated = await getWebsiteDownloadAggregates(env.DB);
    return json(
      {
        ok: true,
        recorded: { platform, asset_key: assetKey, version, created_at: now },
        websiteDownloads: updated,
      },
      201,
      { 'Cache-Control': 'no-store' }
    );
  }

  // 3. Track unique visitor / PWA / client platform presence
  if (path === '/api/public/visit' && request.method === 'POST') {
    let body: { client_id?: unknown; platform?: unknown; surface?: unknown; version?: unknown } = {};
    try {
      const text = await request.text();
      if (text) body = JSON.parse(text) as typeof body;
    } catch {
      return err('Invalid JSON request body.', 400);
    }

    const ua = request.headers.get('User-Agent') || '';
    const platform = normalizePlatform(body.platform || inferPlatformFromUA(ua));
    const rawSurface = cleanStr(body.surface, 20).toLowerCase();
    const surface = rawSurface === 'pwa' || rawSurface === 'app' ? rawSurface : 'website';
    const clientVersion = cleanStr(body.version, 24) || '1.2.29';
    const ipHash = await resolveVisitorIpHash(request, env);
    const clientToken = cleanStr(body.client_id, 64);
    const visitorId = await sha256Hex(
      clientToken.length >= 8
        ? `muxis-cid-v1:${clientToken}:${surface}`
        : `muxis-ip-v1:${ipHash}:${platform}:${surface}`
    );
    const now = new Date().toISOString();

    await env.DB
      .prepare(
        `INSERT INTO website_visitors (visitor_id, platform, surface, client_version, first_seen_at, last_seen_at, visits)
         VALUES (?, ?, ?, ?, ?, ?, 1)
         ON CONFLICT(visitor_id) DO UPDATE SET
           platform = excluded.platform,
           client_version = excluded.client_version,
           last_seen_at = excluded.last_seen_at,
           visits = website_visitors.visits + 1`
      )
      .bind(visitorId, platform, surface, clientVersion, now, now)
      .run();

    return json({ ok: true, platform, surface }, 200, { 'Cache-Control': 'no-store' });
  }

  return err('Method not allowed', 405);
}
