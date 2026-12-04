/**
 * MUXIS Cloudflare Worker Streaming, InnerTube Search & Lyrics Relay Module.
 * Bridges YouTube Music search/charts, Piped/Invidious/InnerTube audio URL resolution,
 * byte-range streaming proxy for iOS Safari, and LRCLIB synced lyrics lookup.
 */

import {
  assembleSoundCloudHlsDownload,
  resolveSoundCloudDownloadTarget,
  resolveSoundCloudStreamUrl,
  searchSoundCloudTracks,
} from './platform_links';

export interface StreamTrackDTO {
  id: string;
  title: string;
  artist: string;
  album: string;
  durationSec: number;
  artworkUrl: string | null;
  source: 'youtube' | 'audius' | 'soundcloud' | 'spotify' | 'publicDomain';
  audioFormat: string;
  streamUrl?: string;
}

const YT_MUSIC_ORIGIN = 'https://music.youtube.com';
const YT_SEARCH_URL = 'https://music.youtube.com/youtubei/v1/search';
const YT_BROWSE_URL = 'https://music.youtube.com/youtubei/v1/browse';
const YT_PLAYER_URL = 'https://www.youtube.com/youtubei/v1/player';

const WEB_REMIX_CTX = {
  client: {
    clientName: 'WEB_REMIX',
    clientVersion: '1.20260114.03.00',
    hl: 'en',
    gl: 'US',
  },
};

function parseDurSec(raw?: string): number {
  if (!raw) return 210;
  const parts = raw.split(':').map((n) => parseInt(n, 10));
  if (parts.some(Number.isNaN)) return 210;
  if (parts.length === 2) return parts[0] * 60 + parts[1];
  if (parts.length === 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
  return 210;
}

function extractThumb(thumbObj: unknown): string | null {
  if (!thumbObj || typeof thumbObj !== 'object') return null;
  const t = thumbObj as Record<string, unknown>;
  const list =
    ((t.musicThumbnailRenderer as Record<string, unknown>)?.thumbnail as Record<string, unknown>)?.thumbnails ??
    ((t.croppedSquareThumbnailRenderer as Record<string, unknown>)?.thumbnail as Record<string, unknown>)?.thumbnails ??
    t.thumbnails;
  if (!Array.isArray(list) || list.length === 0) return null;
  const last = list[list.length - 1] as Record<string, unknown> | undefined;
  return typeof last?.url === 'string' ? last.url : null;
}

export function extractResponsiveItems(data: unknown): StreamTrackDTO[] {
  const results: StreamTrackDTO[] = [];
  const seen = new Set<string>();

  function walk(node: unknown) {
    if (Array.isArray(node)) {
      node.forEach(walk);
      return;
    }
    if (!node || typeof node !== 'object') return;
    const obj = node as Record<string, unknown>;
    const r = obj.musicResponsiveListItemRenderer as Record<string, unknown> | undefined;
    if (r && Array.isArray(r.flexColumns)) {
      try {
        const col0 = ((r.flexColumns[0] as Record<string, unknown>)
          ?.musicResponsiveListItemFlexColumnRenderer as Record<string, unknown>)
          ?.text as Record<string, unknown>;
        const runs0 = Array.isArray(col0?.runs) ? (col0.runs as Array<Record<string, unknown>>) : [];
        const title = typeof runs0[0]?.text === 'string' ? runs0[0].text : '';
        const nav0 = runs0[0]?.navigationEndpoint as Record<string, unknown> | undefined;
        const vid =
          ((nav0?.watchEndpoint as Record<string, unknown>)?.videoId as string) ||
          ((r.playlistItemData as Record<string, unknown>)?.videoId as string) ||
          ((((((r.overlay as Record<string, unknown>)?.musicItemThumbnailOverlayRenderer as Record<string, unknown>)
            ?.content as Record<string, unknown>)?.musicPlayButtonRenderer as Record<string, unknown>)
            ?.playNavigationEndpoint as Record<string, unknown>)?.watchEndpoint as Record<string, unknown>)?.videoId as string;

        if (vid && title && !seen.has(vid)) {
          seen.add(vid);
          let artist = 'YouTube Music';
          let album = 'Single';
          let durSec = 210;
          if (r.flexColumns.length > 1) {
            const col1 = ((r.flexColumns[1] as Record<string, unknown>)
              ?.musicResponsiveListItemFlexColumnRenderer as Record<string, unknown>)
              ?.text as Record<string, unknown>;
            const runs1 = Array.isArray(col1?.runs) ? (col1.runs as Array<Record<string, unknown>>) : [];
            const tokens = runs1
              .map((x) => (typeof x.text === 'string' ? x.text.trim() : ''))
              .filter((t) => t && !['•', '·', 'song', 'video', 'ep', 'single', 'album'].includes(t.toLowerCase()));
            if (tokens.length > 0 && /^\d+:\d{2}(:\d{2})?$/.test(tokens[tokens.length - 1])) {
              durSec = parseDurSec(tokens.pop());
            }
            if (tokens.length > 0) artist = tokens[0];
            if (tokens.length > 1) album = tokens[1];
          }
          results.push({
            id: `yt-${vid}`,
            title,
            artist,
            album,
            durationSec: durSec,
            artworkUrl: extractThumb(r.thumbnail),
            source: 'youtube',
            audioFormat: 'AAC Audio',
          });
        }
      } catch {}
    }

    for (const val of Object.values(obj)) {
      if (val && typeof val === 'object') walk(val);
    }
  }

  walk(data);
  return results;
}

async function fetchWithHeaderTimeout(
  url: string,
  headers: HeadersInit,
  timeoutMs = 25000
): Promise<Response> {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), timeoutMs);
  try {
    const res = await fetch(url, { headers, signal: ctrl.signal });
    clearTimeout(timer);
    return res;
  } catch (e) {
    clearTimeout(timer);
    throw e;
  }
}

async function isPlayableAudioUrl(
  url: string,
  userAgent?: string,
  minTotalBytes = 0,
  requireFullGet = false,
  checkPast1Mb = false
): Promise<{ ok: boolean; status: number }> {
  try {
    const headers: Record<string, string> = {};
    if (!requireFullGet) headers['Range'] = 'bytes=0-1023';
    if (userAgent) headers['User-Agent'] = userAgent;
    const r = await fetch(url, {
      headers,
      signal: AbortSignal.timeout(4500),
    });
    await r.body?.cancel().catch(() => {});
    if (!(r.ok || r.status === 206)) return { ok: false, status: r.status };
    const ct = (r.headers.get('Content-Type') ?? '').toLowerCase();
    if (ct.includes('mpegurl') || ct.includes('text/') || ct.includes('html') || ct.includes('json')) {
      return { ok: false, status: r.status };
    }
    if (minTotalBytes > 0) {
      const cr = r.headers.get('Content-Range') ?? '';
      const totalMatch = cr.match(/\/(\d+)\s*$/);
      const totalBytes = totalMatch ? Number(totalMatch[1]) : Number(r.headers.get('Content-Length') ?? '0');
      if (Number.isFinite(totalBytes) && totalBytes > 0 && totalBytes < minTotalBytes) {
        return { ok: false, status: r.status };
      }
    }
    if (checkPast1Mb) {
      const r2Headers: Record<string, string> = { Range: 'bytes=2097152-2098175' };
      if (userAgent) r2Headers['User-Agent'] = userAgent;
      const r2 = await fetch(url, { headers: r2Headers, signal: AbortSignal.timeout(4000) });
      await r2.body?.cancel().catch(() => {});
      if (!(r2.ok || r2.status === 206 || r2.status === 416)) {
        return { ok: false, status: r2.status };
      }
    }
    return { ok: true, status: r.status };
  } catch {
    return { ok: false, status: 0 };
  }
}

interface ResolvedYtStream {
  url: string;
  userAgent?: string;
  via: string;
  hlsM3u8Url?: string;
}

const _ytResolveCache = new Map<string, { resolved: ResolvedYtStream; exp: number }>();

function cacheKeyYt(cleanId: string, forDownload: boolean): string {
  return `${cleanId}:${forDownload ? 'dl' : 'stream'}`;
}

async function getEdgeCachedYt(cleanId: string, forDownload = false): Promise<ResolvedYtStream | null> {
  const mem = _ytResolveCache.get(cacheKeyYt(cleanId, forDownload));
  if (mem && mem.exp > Date.now()) return mem.resolved;
  return null;
}

async function putEdgeCachedYt(cleanId: string, resolved: ResolvedYtStream, forDownload = false): Promise<void> {
  _ytResolveCache.set(cacheKeyYt(cleanId, forDownload), { resolved, exp: Date.now() + 10 * 60 * 1000 });
}

async function deleteEdgeCachedYt(cleanId: string, forDownload = false): Promise<void> {
  _ytResolveCache.delete(cacheKeyYt(cleanId, forDownload));
}

async function probeCandidateList(
  candidates: Array<{ url?: string; mimeType?: string }>,
  via: string,
  userAgent?: string,
  requireFullGet = false
): Promise<ResolvedYtStream | null> {
  for (const candidate of candidates) {
    if (!candidate.url) continue;
    const probe = await isPlayableAudioUrl(candidate.url, userAgent, 0, requireFullGet);
    if (probe.ok) {
      return { url: candidate.url, userAgent, via };
    }
  }
  return null;
}

interface InnerTubeClientSpec {
  clientName: string;
  clientVersion: string;
  androidSdkVersion?: number;
  endpoint: string;
  ua: string;
}

async function tryInnerTubeClient(
  cleanId: string,
  c: InnerTubeClientSpec,
  preferProgressive = false
): Promise<ResolvedYtStream | null> {
  try {
    const res = await fetch(c.endpoint, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': c.ua,
      },
      body: JSON.stringify({
        context: {
          client: {
            clientName: c.clientName,
            clientVersion: c.clientVersion,
            hl: 'en',
            gl: 'US',
            ...(c.androidSdkVersion ? { androidSdkVersion: c.androidSdkVersion } : {}),
          },
        },
        videoId: cleanId,
      }),
      signal: AbortSignal.timeout(4000),
    });
    if (!res.ok) return null;
    const json = (await res.json()) as {
      streamingData?: {
        formats?: Array<{ url?: string; mimeType?: string; itag?: number; bitrate?: number }>;
        adaptiveFormats?: Array<{ url?: string; mimeType?: string; audioQuality?: string; bitrate?: number }>;
      };
    };
    const sd = json.streamingData;
    if (!sd) return null;

    const audioCandidates = (sd.adaptiveFormats ?? [])
      .filter((f) => Boolean(f.url) && Boolean(f.mimeType?.startsWith('audio/')))
      .sort((a, b) => {
        const aMp4 = a.mimeType?.includes('audio/mp4') ? 1 : 0;
        const bMp4 = b.mimeType?.includes('audio/mp4') ? 1 : 0;
        if (aMp4 !== bMp4) return bMp4 - aMp4;
        return (b.bitrate ?? 0) - (a.bitrate ?? 0);
      });
    const progressiveCandidates = (sd.formats ?? [])
      .filter((f) => Boolean(f.url))
      .sort((a, b) => {
        const aMp4 = a.mimeType?.includes('mp4') ? 1 : 0;
        const bMp4 = b.mimeType?.includes('mp4') ? 1 : 0;
        if (aMp4 !== bMp4) return bMp4 - aMp4;
        return (b.bitrate ?? 0) - (a.bitrate ?? 0);
      });

    const ordered = preferProgressive
      ? [
          ...audioCandidates.slice(0, 1).map((a) => ({ ...a, _isAdaptive: true })),
          ...progressiveCandidates.slice(0, 2).map((a) => ({ ...a, _isAdaptive: false })),
          ...audioCandidates.slice(1, 2).map((a) => ({ ...a, _isAdaptive: true })),
        ]
      : [
          ...audioCandidates.slice(0, 2).map((a) => ({ ...a, _isAdaptive: true })),
          ...progressiveCandidates.slice(0, 1).map((a) => ({ ...a, _isAdaptive: false })),
        ];

    for (const candidate of ordered) {
      if (!candidate.url) continue;
      const probe = await isPlayableAudioUrl(
        candidate.url,
        c.ua,
        0,
        preferProgressive,
        candidate._isAdaptive
      );
      if (probe.ok) {
        return { url: candidate.url, userAgent: c.ua, via: c.clientName };
      }
    }
    return null;
  } catch {
    return null;
  }
}

async function resolveBridgeDownloadStream(
  query: string,
  requireFullGet = true
): Promise<ResolvedYtStream | null> {
  const cleanQ = query
    .replace(/\s*[(\[](?:official|music video|video|mv|lyrics?|audio|hd|4k|hq|remaster(?:ed)?|live|explicit)[^)\]]*[)\]]/gi, '')
    .replace(/\s+/g, ' ')
    .trim();
  if (!cleanQ) return null;

  const [audRes, scTracks] = await Promise.all([
    fetch(
      `https://discoveryprovider.audius.co/v1/tracks/search?query=${encodeURIComponent(cleanQ)}&app_name=MUXIS&limit=5`,
      { signal: AbortSignal.timeout(4000) }
    ).catch(() => null),
    searchSoundCloudTracks(cleanQ).catch(() => []),
  ]);

  const minBytes = requireFullGet ? 900_000 : 0;
  if (audRes?.ok) {
    const ad = (await audRes.json()) as { data?: Array<{ id?: string; duration?: number }> };
    for (const item of ad.data ?? []) {
      if (!item.id || (item.duration && item.duration < 45)) continue;
      const streamUrl = `https://discoveryprovider.audius.co/v1/tracks/${encodeURIComponent(item.id)}/stream?app_name=MUXIS`;
      const probe = await isPlayableAudioUrl(streamUrl, undefined, minBytes, requireFullGet);
      if (probe.ok) {
        return { url: streamUrl, via: 'audius-bridge' };
      }
    }
  }

  for (const sc of scTracks.filter((t) => t.audioFormat !== 'SoundCloud Preview').slice(0, 4)) {
    const scTarget = await resolveSoundCloudDownloadTarget(sc.id).catch(() => null);
    if (scTarget) {
      if (scTarget.protocol !== 'hls') {
        const probe = await isPlayableAudioUrl(scTarget.url, undefined, minBytes, requireFullGet);
        if (probe.ok) return { url: scTarget.url, via: 'soundcloud-bridge' };
      } else {
        return { url: scTarget.url, via: 'soundcloud-hls', hlsM3u8Url: scTarget.url };
      }
    }
  }

  return null;
}

async function tryOembedAudioBridge(
  cleanId: string,
  fallbackQuery = '',
  requireFullGet = false
): Promise<ResolvedYtStream | null> {
  try {
    let query = fallbackQuery.trim();
    if (!query) {
      const oeRes = await fetch(
        `https://www.youtube.com/oembed?url=${encodeURIComponent(`https://www.youtube.com/watch?v=${cleanId}`)}&format=json`,
        { signal: AbortSignal.timeout(3000) }
      );
      if (!oeRes.ok) return null;
      const oe = (await oeRes.json()) as { title?: string; author_name?: string };
      const cleanTitle = (oe.title ?? '')
        .replace(/\s*[(\[](?:official|music video|video|mv|lyrics?|audio|hd|4k|hq|remaster(?:ed)?|live)[^)\]]*[)\]]/gi, '')
        .trim();
      const cleanArtist = (oe.author_name ?? '')
        .replace(/\s*-\s*Topic$/i, '')
        .replace(/VEVO$/i, '')
        .trim();
      if (!cleanTitle) return null;
      query = `${cleanArtist} ${cleanTitle}`.trim();
    }
    return await resolveBridgeDownloadStream(query, requireFullGet);
  } catch {}
  return null;
}

async function resolveYtAudioUrl(
  videoId: string,
  options: { preferDownload?: boolean; fallbackQuery?: string } = {}
): Promise<ResolvedYtStream | null> {
  const cleanId = videoId.replace(/^yt-/, '').trim();
  if (!/^[a-zA-Z0-9_-]{8,16}$/.test(cleanId)) return null;
  const forDownload = Boolean(options.preferDownload);

  const cached = await getEdgeCachedYt(cleanId, forDownload);
  if (cached) return cached;

  const clients: InnerTubeClientSpec[] = [
    {
      clientName: 'ANDROID',
      clientVersion: '20.10.38',
      androidSdkVersion: 34,
      endpoint: YT_PLAYER_URL,
      ua: 'com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip',
    },
    {
      clientName: 'IOS',
      clientVersion: '20.10.4',
      endpoint: YT_PLAYER_URL,
      ua: 'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
    },
    {
      clientName: 'ANDROID_VR',
      clientVersion: '1.60.19',
      endpoint: YT_PLAYER_URL,
      ua: 'com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
    },
  ];

  // Try up to 2 parallel InnerTube rounds (Cloudflare edge IPs vary per subrequest connection)
  for (let round = 0; round < 2; round++) {
    try {
      const winner = await Promise.any(
        clients.map(async (c) => {
          const hit = await tryInnerTubeClient(cleanId, c, forDownload);
          if (!hit) throw new Error('miss');
          return hit;
        })
      );
      await putEdgeCachedYt(cleanId, winner, forDownload);
      return winner;
    } catch {}
  }

  // Fallback audio bridge via oEmbed + Audius/SoundCloud if datacenter IP hits LOGIN_REQUIRED
  const bridged = await tryOembedAudioBridge(cleanId, options.fallbackQuery ?? '', forDownload);
  if (bridged) {
    await putEdgeCachedYt(cleanId, bridged, forDownload);
    return bridged;
  }

  return null;
}

function extFromAudioMime(contentType: string): string {
  const ct = contentType.toLowerCase();
  if (ct.includes('mpeg') || ct.includes('mp3')) return 'mp3';
  if (ct.includes('flac')) return 'flac';
  if (ct.includes('ogg')) return 'ogg';
  if (ct.includes('opus')) return 'opus';
  if (ct.includes('webm')) return 'webm';
  if (ct.includes('aac')) return 'aac';
  if (ct.includes('wav')) return 'wav';
  return 'm4a';
}

function sanitizeDownloadBase(raw: string): string {
  const clean = raw
    .replace(/\.[a-z0-9]{2,5}$/i, '')
    .replace(/[<>:"/\\|?*\x00-\x1f]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  return (clean || 'MUXIS_Track').slice(0, 96);
}

function isSafeExternalAudioUrl(rawUrl: string): boolean {
  try {
    const parsed = new URL(rawUrl);
    if (parsed.protocol !== 'https:' && parsed.protocol !== 'http:') return false;
    const host = parsed.hostname.toLowerCase();
    if (
      host === 'localhost' ||
      host === '0.0.0.0' ||
      host.startsWith('127.') ||
      host.startsWith('10.') ||
      host.startsWith('192.168.') ||
      host.startsWith('169.254.') ||
      host.endsWith('.internal') ||
      host.endsWith('.local') ||
      host.includes(':')
    ) {
      return false;
    }
    return true;
  } catch {
    return false;
  }
}

function buildRelayAudioResponse(
  upstream: Response,
  corsHeaders: Record<string, string>,
  isDownload: boolean,
  rawFilename?: string
): Response {
  const upstreamCt = upstream.headers.get('Content-Type') || 'audio/mp4';
  const ext = extFromAudioMime(upstreamCt);
  const resHeaders = new Headers(corsHeaders);
  resHeaders.set(
    'Content-Type',
    isDownload && upstreamCt.toLowerCase().includes('video/mp4') ? 'audio/mp4' : upstreamCt
  );
  resHeaders.set('Accept-Ranges', 'bytes');
  const cl = upstream.headers.get('Content-Length');
  if (cl) resHeaders.set('Content-Length', cl);
  const cr = upstream.headers.get('Content-Range');
  if (cr) resHeaders.set('Content-Range', cr);

  if (isDownload) {
    const safeName = `${sanitizeDownloadBase(rawFilename || 'MUXIS_Track')}.${ext}`;
    resHeaders.set('Content-Disposition', `attachment; filename="${safeName}"`);
    resHeaders.set(
      'Access-Control-Expose-Headers',
      'Content-Disposition, Content-Type, Content-Length, Content-Range'
    );
    resHeaders.set('Cache-Control', 'no-store');
  }

  return new Response(upstream.body, {
    status: upstream.status,
    headers: resHeaders,
  });
}

export async function handleStreamRoute(
  request: Request,
  corsHeaders: Record<string, string>,
  json: (data: unknown, status?: number) => Response,
  err: (msg: string, status?: number) => Response
): Promise<Response | null> {
  const url = new URL(request.url);
  const path = url.pathname;

  if (!path.startsWith('/api/stream/')) {
    return null;
  }

  // 1. YouTube Music / Audius Trending Discovery
  if (path === '/api/stream/yt/home' && request.method === 'GET') {
    const ytHeaders = {
      'Content-Type': 'application/json',
      Origin: YT_MUSIC_ORIGIN,
      Referer: `${YT_MUSIC_ORIGIN}/`,
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
    };
    const [chartsTracks, mixTracks, audTracks] = await Promise.all([
      fetch(YT_BROWSE_URL, {
        method: 'POST',
        headers: ytHeaders,
        body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'FEmusic_charts' }),
        signal: AbortSignal.timeout(6500),
      })
        .then(async (r) => (r.ok ? extractResponsiveItems(await r.json()).slice(0, 14) : []))
        .catch(() => [] as StreamTrackDTO[]),
      fetch(YT_SEARCH_URL, {
        method: 'POST',
        headers: ytHeaders,
        body: JSON.stringify({
          context: WEB_REMIX_CTX,
          query: 'top global music hits official audio',
          params: 'EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D',
        }),
        signal: AbortSignal.timeout(6500),
      })
        .then(async (r) => (r.ok ? extractResponsiveItems(await r.json()).slice(0, 12) : []))
        .catch(() => [] as StreamTrackDTO[]),
      fetch('https://discoveryprovider.audius.co/v1/tracks/trending?app_name=MUXIS&limit=14', {
        signal: AbortSignal.timeout(6000),
      })
        .then(async (r) => {
          if (!r.ok) return [] as StreamTrackDTO[];
          const audData = (await r.json()) as {
            data?: Array<{
              id?: string;
              title?: string;
              duration?: number;
              user?: { name?: string };
              artwork?: { '480x480'?: string; '150x150'?: string };
            }>;
          };
          return (audData.data ?? [])
            .filter((item) => item.id && item.title)
            .map(
              (item): StreamTrackDTO => ({
                id: `aud-${item.id}`,
                title: item.title!,
                artist: item.user?.name || 'Audius Artist',
                album: 'Trending Open Stream',
                durationSec: Number(item.duration || 180),
                artworkUrl: item.artwork?.['480x480'] || item.artwork?.['150x150'] || null,
                source: 'audius',
                audioFormat: 'MP3 320kbps',
                streamUrl: `https://discoveryprovider.audius.co/v1/tracks/${encodeURIComponent(item.id!)}/stream?app_name=MUXIS`,
              })
            );
        })
        .catch(() => [] as StreamTrackDTO[]),
    ]);

    const tracks: StreamTrackDTO[] = [];
    const seen = new Set<string>();
    for (const item of [...chartsTracks, ...mixTracks, ...audTracks]) {
      if (!seen.has(item.id)) {
        seen.add(item.id);
        tracks.push(item);
      }
    }

    return json({ tracks }, 200);
  }

  // 2. Unified YouTube Music + Audius Streaming Search
  if (path === '/api/stream/yt/search' && request.method === 'GET') {
    const q = (url.searchParams.get('q') ?? '').trim();
    if (!q) return json({ tracks: [] }, 200);

    const tracks: StreamTrackDTO[] = [];
    const ytPromise = fetch(YT_SEARCH_URL, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Origin: YT_MUSIC_ORIGIN,
        Referer: `${YT_MUSIC_ORIGIN}/`,
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
      },
      body: JSON.stringify({
        context: WEB_REMIX_CTX,
        query: q,
        params: 'EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D',
      }),
      signal: AbortSignal.timeout(7000),
    })
      .then(async (r) => (r.ok ? extractResponsiveItems(await r.json()).slice(0, 15) : []))
      .catch(() => [] as StreamTrackDTO[]);

    const audPromise = fetch(
      `https://discoveryprovider.audius.co/v1/tracks/search?query=${encodeURIComponent(q)}&app_name=MUXIS&limit=12`,
      { signal: AbortSignal.timeout(6000) }
    )
      .then(async (r) => {
        if (!r.ok) return [] as StreamTrackDTO[];
        const d = (await r.json()) as {
          data?: Array<{
            id?: string;
            title?: string;
            duration?: number;
            user?: { name?: string };
            artwork?: { '480x480'?: string; '150x150'?: string };
          }>;
        };
        return (d.data ?? [])
          .filter((x) => x.id && x.title)
          .map(
            (x): StreamTrackDTO => ({
              id: `aud-${x.id}`,
              title: x.title!,
              artist: x.user?.name || 'Audius',
              album: 'Open Stream',
              durationSec: Number(x.duration || 180),
              artworkUrl: x.artwork?.['480x480'] || x.artwork?.['150x150'] || null,
              source: 'audius',
              audioFormat: 'MP3 320kbps',
              streamUrl: `https://discoveryprovider.audius.co/v1/tracks/${encodeURIComponent(x.id!)}/stream?app_name=MUXIS`,
            })
          );
      })
      .catch(() => [] as StreamTrackDTO[]);

    const [ytTracks, audTracks] = await Promise.all([ytPromise, audPromise]);
    tracks.push(...ytTracks, ...audTracks);
    return json({ tracks }, 200);
  }

  // 3. YouTube Stream Proxy (Resolves fresh direct stream + relays bytes/Range for iOS Safari & full downloads)
  if (path === '/api/stream/yt/audio' && request.method === 'GET') {
    const videoId = (url.searchParams.get('videoId') ?? '').trim();
    if (!videoId) return err('Missing videoId parameter.', 400);
    const cleanId = videoId.replace(/^yt-/, '').trim();
    const isDownload = url.searchParams.get('download') === '1';
    const wantFull = isDownload || !request.headers.get('Range');
    const fallbackQ = [url.searchParams.get('artist'), url.searchParams.get('title')].filter(Boolean).join(' ').trim();
    const filename = url.searchParams.get('filename') || url.searchParams.get('title') || cleanId;

    let resolved = await resolveYtAudioUrl(videoId, { preferDownload: wantFull, fallbackQuery: fallbackQ });
    if (!resolved) {
      return err('Could not resolve playable YouTube audio stream from upstream.', 502);
    }
    if (resolved.hlsM3u8Url) {
      const hlsResp = await assembleSoundCloudHlsDownload(resolved.hlsM3u8Url, corsHeaders, filename, isDownload);
      if (hlsResp) return hlsResp;
    }

    let upstream = await fetchWithHeaderTimeout(
      resolved.url,
      (() => {
        const h = new Headers();
        const range = request.headers.get('Range');
        if (range && !isDownload) h.set('Range', range);
        if (resolved.userAgent) h.set('User-Agent', resolved.userAgent);
        return h;
      })(),
      isDownload ? 25000 : 15000
    );
    if (!upstream.ok && upstream.status !== 206) {
      await deleteEdgeCachedYt(cleanId, wantFull);
      const fresh = await resolveYtAudioUrl(videoId, { preferDownload: true, fallbackQuery: fallbackQ });
      if (fresh) {
        resolved = fresh;
        upstream = await fetchWithHeaderTimeout(
          resolved.url,
          resolved.userAgent ? { 'User-Agent': resolved.userAgent } : {},
          isDownload ? 25000 : 15000
        );
      }
    }
    if (!upstream.ok && upstream.status !== 206) {
      return err(`Upstream media fetch failed (${upstream.status}).`, 502);
    }

    return buildRelayAudioResponse(upstream, corsHeaders, isDownload, filename);
  }

  // 4. SoundCloud Search & Audio Stream Relay (handles iOS Safari Range & CORS)
  if (path === '/api/stream/soundcloud/search' && request.method === 'GET') {
    const q = (url.searchParams.get('q') ?? '').trim();
    if (!q) return json({ tracks: [] }, 200);
    const tracks = await searchSoundCloudTracks(q);
    return json({ tracks }, 200);
  }

  if (path === '/api/stream/soundcloud/stream' && request.method === 'GET') {
    const trackId = (url.searchParams.get('trackId') ?? '').trim();
    if (!trackId) return err('Missing trackId parameter.', 400);
    const isDownload = url.searchParams.get('download') === '1';
    const wantHlsManifest = url.searchParams.get('format') === 'hls';
    const fallbackQ = [url.searchParams.get('artist'), url.searchParams.get('title')].filter(Boolean).join(' ').trim();
    const filename = url.searchParams.get('filename') || url.searchParams.get('title') || trackId;

    if (url.searchParams.get('mode') !== 'url' && !wantHlsManifest) {
      const scTarget = await resolveSoundCloudDownloadTarget(trackId);
      if (scTarget) {
        if (scTarget.protocol === 'hls') {
          const hlsResp = await assembleSoundCloudHlsDownload(scTarget.url, corsHeaders, filename, isDownload);
          if (hlsResp) return hlsResp;
        } else {
          const probe = await isPlayableAudioUrl(scTarget.url, undefined, isDownload ? 900_000 : 0, isDownload);
          if (probe.ok) {
            const reqH = new Headers();
            const range = request.headers.get('Range');
            if (range && !isDownload) reqH.set('Range', range);
            const up = await fetchWithHeaderTimeout(scTarget.url, reqH, isDownload ? 25000 : 15000);
            if (up.ok || up.status === 206) return buildRelayAudioResponse(up, corsHeaders, isDownload, filename);
          }
        }
      }
    }

    let target: ResolvedYtStream | null = null;
    const directUrl = await resolveSoundCloudStreamUrl(trackId, undefined, isDownload);
    if (directUrl) {
      const probe = await isPlayableAudioUrl(directUrl, undefined, isDownload ? 900_000 : 0, isDownload);
      if (probe.ok || !isDownload) {
        target = { url: directUrl, via: 'soundcloud' };
      }
    }
    if (!target && fallbackQ) {
      target = await resolveBridgeDownloadStream(fallbackQ, isDownload);
      if (target?.hlsM3u8Url) {
        const hlsResp = await assembleSoundCloudHlsDownload(target.hlsM3u8Url, corsHeaders, filename, isDownload);
        if (hlsResp) return hlsResp;
      }
    }
    if (!target) return err('SoundCloud stream unavailable for this track.', 502);
    if (url.searchParams.get('mode') === 'url') {
      return json({ streamUrl: target.url }, 200);
    }

    const reqHeaders = new Headers();
    const range = request.headers.get('Range');
    if (range && !isDownload) reqHeaders.set('Range', range);
    if (target.userAgent) reqHeaders.set('User-Agent', target.userAgent);
    const upstream = await fetchWithHeaderTimeout(target.url, reqHeaders, isDownload ? 25000 : 15000);
    if (!upstream.ok && upstream.status !== 206) {
      return err(`Upstream SoundCloud stream failed (${upstream.status}).`, 502);
    }
    return buildRelayAudioResponse(upstream, corsHeaders, isDownload, filename);
  }

  // 4b. Unified Local Device Download Relay across YouTube Music, Spotify, SoundCloud, Audius & Open Streams
  if (path === '/api/stream/download' && request.method === 'GET') {
    const rawId = (url.searchParams.get('id') ?? '').trim();
    const source = (url.searchParams.get('source') ?? '').trim().toLowerCase();
    const rawDirectUrl = (url.searchParams.get('url') ?? '').trim();
    const title = (url.searchParams.get('title') ?? '').trim();
    const artist = (url.searchParams.get('artist') ?? '').trim();
    const filename = (url.searchParams.get('filename') ?? `${artist ? `${artist} - ` : ''}${title}`).trim() || rawId || 'MUXIS_Track';
    const query = [artist, title].filter((x) => x && x.toLowerCase() !== 'unknown artist').join(' ').trim();

    let resolved: ResolvedYtStream | null = null;

    // 1) Direct safe external audio URL (Audius, FreeMusicArchive, archive.org, etc.)
    if (rawDirectUrl && isSafeExternalAudioUrl(rawDirectUrl)) {
      const check = await isPlayableAudioUrl(rawDirectUrl, undefined, 0, true);
      if (check.ok) {
        resolved = { url: rawDirectUrl, via: 'direct' };
      }
    }

    // 2) YouTube Music track
    if (!resolved && (source === 'youtube' || rawId.startsWith('yt-'))) {
      resolved = await resolveYtAudioUrl(rawId, { preferDownload: true, fallbackQuery: query });
    }

    // 3) SoundCloud highest quality (HQ progressive or 160kbps AAC HLS-to-M4A assembly, then bridge fallback)
    if (!resolved && (source === 'soundcloud' || rawId.startsWith('sc-'))) {
      const scTarget = await resolveSoundCloudDownloadTarget(rawId);
      if (scTarget) {
        if (scTarget.protocol === 'hls') {
          const hlsResp = await assembleSoundCloudHlsDownload(scTarget.url, corsHeaders, filename);
          if (hlsResp) return hlsResp;
        } else {
          const probe = await isPlayableAudioUrl(scTarget.url, undefined, 900_000, true);
          if (probe.ok) resolved = { url: scTarget.url, via: 'soundcloud' };
        }
      }
      if (!resolved && query) {
        resolved = await resolveBridgeDownloadStream(query, true);
      }
    }

    // 4) Spotify or any remaining catalog track -> Audius 320kbps / SoundCloud 160k / YouTube HQ
    if (!resolved && query) {
      resolved = await resolveBridgeDownloadStream(query, true);
      if (!resolved) {
        try {
          const ytSearch = await fetch(YT_SEARCH_URL, {
            method: 'POST',
            headers: {
              'Content-Type': 'application/json',
              Origin: YT_MUSIC_ORIGIN,
              Referer: `${YT_MUSIC_ORIGIN}/`,
              'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
            },
            body: JSON.stringify({ context: WEB_REMIX_CTX, query, params: 'EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D' }),
            signal: AbortSignal.timeout(6000),
          });
          if (ytSearch.ok) {
            const hits = extractResponsiveItems(await ytSearch.json());
            for (const hit of hits.slice(0, 3)) {
              const cand = await resolveYtAudioUrl(hit.id, { preferDownload: true, fallbackQuery: query });
              if (cand) {
                resolved = cand;
                break;
              }
            }
          }
        } catch {}
      }
    }

    if (!resolved) {
      return err('Could not resolve a downloadable audio file for this track.', 502);
    }
    if (resolved.hlsM3u8Url) {
      const hlsResp = await assembleSoundCloudHlsDownload(resolved.hlsM3u8Url, corsHeaders, filename, true);
      if (hlsResp) return hlsResp;
    }

    const reqHeaders = new Headers();
    if (resolved.userAgent) reqHeaders.set('User-Agent', resolved.userAgent);
    const upstream = await fetchWithHeaderTimeout(resolved.url, reqHeaders, 25000);
    if (!upstream.ok && upstream.status !== 206) {
      return err(`Upstream download fetch failed (${upstream.status}).`, 502);
    }
    return buildRelayAudioResponse(upstream, corsHeaders, true, filename);
  }

  // 5. Spotify Audio Bridge Search & Stream Resolver (matches title/artist to open playable streams)
  if (path === '/api/stream/spotify/bridge' && request.method === 'GET') {
    const title = (url.searchParams.get('title') ?? '').trim();
    const artist = (url.searchParams.get('artist') ?? '').trim();
    const q = `${artist} ${title}`.trim() || (url.searchParams.get('q') ?? '').trim();
    if (!q) return json({ tracks: [], streamUrl: null }, 200);

    const [audRes, scTracks] = await Promise.all([
      fetch(`https://discoveryprovider.audius.co/v1/tracks/search?query=${encodeURIComponent(q)}&app_name=MUXIS&limit=8`, {
        signal: AbortSignal.timeout(5000),
      }).catch(() => null),
      searchSoundCloudTracks(q),
    ]);

    const tracks: StreamTrackDTO[] = [...scTracks];
    if (audRes?.ok) {
      const ad = (await audRes.json()) as {
        data?: Array<{
          id?: string;
          title?: string;
          duration?: number;
          user?: { name?: string };
          artwork?: { '480x480'?: string };
        }>;
      };
      for (const x of ad.data ?? []) {
        if (!x.id || !x.title) continue;
        tracks.unshift({
          id: `aud-${x.id}`,
          title: x.title,
          artist: x.user?.name || 'Audius',
          album: 'Spotify Audio Bridge',
          durationSec: Number(x.duration || 180),
          artworkUrl: x.artwork?.['480x480'] || null,
          source: 'audius',
          audioFormat: 'Audio Bridge 320kbps',
          streamUrl: `https://discoveryprovider.audius.co/v1/tracks/${encodeURIComponent(x.id)}/stream?app_name=MUXIS`,
        });
      }
    }

    let playableUrl: string | null = tracks.find((t) => t.streamUrl)?.streamUrl ?? null;
    if (!playableUrl && scTracks.length) {
      playableUrl = `${url.origin}/api/stream/soundcloud/stream?trackId=${encodeURIComponent(scTracks[0].id)}`;
    }
    return json({ streamUrl: playableUrl, tracks: tracks.slice(0, 16) }, 200);
  }

  // 6. Synced Lyrics Lookup via LRCLIB
  if (path === '/api/stream/lyrics' && request.method === 'GET') {
    const rawTitle = (url.searchParams.get('title') ?? '').trim();
    const rawArtist = (url.searchParams.get('artist') ?? '').trim();
    const duration = (url.searchParams.get('duration') ?? '').trim();
    if (!rawTitle) return json({ syncedLyrics: null, plainLyrics: null }, 200);

    const cleanTitle = rawTitle
      .replace(/\s*[(\[](?:official|lyrics?|audio|hd|4k|hq|remaster(?:ed)?|live|feat\.?[^)\]]*)[)\]]/gi, '')
      .trim();
    const cleanArtist = rawArtist.replace(/\s*-\s*Topic$/i, '').split(/\s*(?:feat\.|ft\.|&|,)\s*/i)[0].trim();

    try {
      const qs = new URLSearchParams({ track_name: cleanTitle });
      if (cleanArtist && cleanArtist.toLowerCase() !== 'unknown artist') qs.set('artist_name', cleanArtist);
      if (duration && Number(duration) > 0) qs.set('duration', duration);

      const getRes = await fetch(`https://lrclib.net/api/get?${qs.toString()}`, {
        headers: { 'User-Agent': 'MUXIS/1.2.27 (Web Audio Player)' },
        signal: AbortSignal.timeout(5000),
      });
      if (getRes.ok) {
        const d = (await getRes.json()) as { syncedLyrics?: string; plainLyrics?: string; instrumental?: boolean };
        if (d.syncedLyrics || d.plainLyrics) {
          return json({
            syncedLyrics: d.syncedLyrics ?? null,
            plainLyrics: d.plainLyrics ?? null,
            instrumental: Boolean(d.instrumental),
          });
        }
      }

      const srRes = await fetch(
        `https://lrclib.net/api/search?q=${encodeURIComponent(`${cleanArtist} ${cleanTitle}`.trim())}`,
        { headers: { 'User-Agent': 'MUXIS/1.2.27 (Web Audio Player)' }, signal: AbortSignal.timeout(5000) }
      );
      if (srRes.ok) {
        const list = (await srRes.json()) as Array<{ syncedLyrics?: string; plainLyrics?: string; instrumental?: boolean }>;
        const match = list.find((x) => x.syncedLyrics) ?? list[0];
        if (match) {
          return json({
            syncedLyrics: match.syncedLyrics ?? null,
            plainLyrics: match.plainLyrics ?? null,
            instrumental: Boolean(match.instrumental),
          });
        }
      }
    } catch {}

    return json({ syncedLyrics: null, plainLyrics: null }, 200);
  }

  return err('Unsupported stream route.', 404);
}
