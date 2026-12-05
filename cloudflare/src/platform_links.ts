/**
 * MUXIS Streaming Platform Links & Sync Engine (YouTube Music, Spotify, SoundCloud).
 * Persists connected streaming hubs, playlists, liked songs & curated recommendations
 * per MUXIS Cloud user inside Cloudflare D1 and proxies SoundCloud/Spotify streams.
 */

import {
  CloudEnv,
  UserRow,
  base64UrlEncode,
  constantTimeEqual,
  htmlPage,
  isApprovalRequired,
  serializeUser,
  sha256Hex,
  verifyJwt,
} from './cloud_auth';
import { StreamTrackDTO, extractResponsiveItems } from './stream_api';

export type StreamingPlatform = 'youtube' | 'spotify' | 'soundcloud';

export interface PlatformPlaylistDTO {
  id: string;
  title: string;
  description: string;
  artworkUrl: string | null;
  trackCount: number;
  tracks: StreamTrackDTO[];
}

export interface PlatformHubResponse {
  platform: StreamingPlatform;
  isConnected: boolean;
  displayName: string | null;
  avatarUrl: string | null;
  planBadge: string | null;
  authMode: string | null;
  playlists: PlatformPlaylistDTO[];
  likedTracks: StreamTrackDTO[];
  recommendedTracks: StreamTrackDTO[];
  updatedAt: string | null;
}

interface ConnectionRow {
  id: string;
  user_id: string;
  platform: StreamingPlatform;
  is_connected: number;
  display_name: string | null;
  avatar_url: string | null;
  plan_badge: string | null;
  credential_json: string | null;
  playlists_json: string;
  liked_tracks_json: string;
  recommended_tracks_json: string;
  updated_at: string;
}

interface StoredCredential {
  mode: string;
  profileUrl?: string;
  cookie?: string;
  sapisid?: string;
  accessToken?: string;
  refreshToken?: string;
  expiresAt?: number;
  clientId?: string;
  clientSecret?: string;
  oauthCode?: string;
  codeVerifier?: string;
  redirectUri?: string;
}

const BROWSER_UA =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
const YT_MUSIC_ORIGIN = 'https://music.youtube.com';
const SC_API_V2 = 'https://api-v2.soundcloud.com';

const WEB_REMIX_CTX = {
  client: {
    clientName: 'WEB_REMIX',
    clientVersion: '1.20260114.03.00',
    hl: 'en',
    gl: 'US',
  },
};

let cachedScClientId: string | null = null;
let cachedScClientIdAt = 0;

function emptyHub(platform: StreamingPlatform): PlatformHubResponse {
  return {
    platform,
    isConnected: false,
    displayName: null,
    avatarUrl: null,
    planBadge: null,
    authMode: null,
    playlists: [],
    likedTracks: [],
    recommendedTracks: [],
    updatedAt: null,
  };
}

function safeJsonParse<T>(raw: string | null | undefined, fallback: T): T {
  if (!raw) return fallback;
  try {
    return JSON.parse(raw) as T;
  } catch {
    return fallback;
  }
}

function upgradeScArt(url?: string | null, fallback?: string | null): string | null {
  const raw = (url && url.trim()) || (fallback && fallback.trim()) || '';
  if (!raw || raw.toLowerCase().includes('default_avatar')) {
    const fb = (fallback && fallback.trim()) || '';
    if (!fb || fb.toLowerCase().includes('default_avatar')) return null;
    return fb.replace('-large.', '-t500x500.');
  }
  return raw.replace('-large.', '-t500x500.');
}

/**
 * Dynamically extracts a live SoundCloud web `client_id` from SoundCloud's public bundle scripts.
 */
export async function getSoundCloudClientId(forceRefresh = false): Promise<string | null> {
  if (!forceRefresh && cachedScClientId && Date.now() - cachedScClientIdAt < 1000 * 60 * 60 * 4) {
    return cachedScClientId;
  }
  try {
    const pageRes = await fetch('https://soundcloud.com', {
      headers: { 'User-Agent': BROWSER_UA },
      signal: AbortSignal.timeout(8000),
    });
    if (!pageRes.ok) return cachedScClientId;
    const html = await pageRes.text();
    const assetMatches = [...html.matchAll(/https:\/\/[a-z0-9.-]*sndcdn\.com\/assets\/[^"'\s]+\.js/g)].map((m) => m[0]);
    for (const scriptUrl of assetMatches.reverse().slice(0, 12)) {
      try {
        const jsRes = await fetch(scriptUrl, {
          headers: { 'User-Agent': BROWSER_UA },
          signal: AbortSignal.timeout(6000),
        });
        if (!jsRes.ok) continue;
        const jsText = await jsRes.text();
        const match = jsText.match(/client_id\s*[:=]\s*["']([a-zA-Z0-9_-]{20,45})["']/);
        if (match && match[1]) {
          cachedScClientId = match[1];
          cachedScClientIdAt = Date.now();
          return cachedScClientId;
        }
      } catch {}
    }
  } catch {}
  return cachedScClientId;
}

function normalizeScTrack(raw: unknown): StreamTrackDTO | null {
  if (!raw || typeof raw !== 'object') return null;
  const outer = raw as Record<string, unknown>;
  const m = (outer.track && typeof outer.track === 'object' ? outer.track : outer) as Record<string, unknown>;
  const id = m.id;
  const title = typeof m.title === 'string' ? m.title.trim() : '';
  if (!id || !title) return null;
  const user = (m.user && typeof m.user === 'object' ? m.user : {}) as Record<string, unknown>;
  const artist = typeof user.username === 'string' && user.username.trim() ? user.username.trim() : 'SoundCloud Artist';
  const art = upgradeScArt(m.artwork_url as string | undefined, user.avatar_url as string | undefined);
  const durMs = typeof m.duration === 'number' ? m.duration : 180000;
  const policy = typeof m.policy === 'string' ? m.policy.toUpperCase() : '';
  return {
    id: `sc-${id}`,
    title,
    artist,
    album: (typeof m.genre === 'string' && m.genre.trim()) || 'SoundCloud',
    durationSec: Math.max(15, Math.round(durMs / 1000)),
    artworkUrl: art,
    source: 'soundcloud',
    audioFormat: policy === 'SNIP' ? 'SoundCloud Preview' : 'SoundCloud Stream',
  };
}

function normalizeScPlaylist(raw: unknown): PlatformPlaylistDTO | null {
  if (!raw || typeof raw !== 'object') return null;
  const outer = raw as Record<string, unknown>;
  const m = (
    outer.playlist && typeof outer.playlist === 'object'
      ? outer.playlist
      : outer.system_playlist && typeof outer.system_playlist === 'object'
        ? outer.system_playlist
        : outer
  ) as Record<string, unknown>;
  const id = m.id ? String(m.id) : '';
  const title = typeof m.title === 'string' ? m.title.trim() : '';
  if (!id || !title) return null;
  const rawTracks = Array.isArray(m.tracks) ? m.tracks : [];
  const tracks = rawTracks.map(normalizeScTrack).filter((t): t is StreamTrackDTO => Boolean(t));
  const user = (m.user && typeof m.user === 'object' ? m.user : {}) as Record<string, unknown>;
  const art = upgradeScArt(
    (m.artwork_url as string | undefined) || (m.calculated_artwork_url as string | undefined),
    (tracks[0]?.artworkUrl ?? (user.avatar_url as string | undefined)) || null
  );
  return {
    id,
    title,
    description:
      (typeof m.description === 'string' && m.description.trim()) ||
      (typeof user.username === 'string' && user.username) ||
      'SoundCloud Set',
    artworkUrl: art,
    trackCount: typeof m.track_count === 'number' ? m.track_count : tracks.length,
    tracks,
  };
}

export async function searchSoundCloudTracks(query: string): Promise<StreamTrackDTO[]> {
  if (!query.trim()) return [];
  for (const force of [false, true]) {
    const cid = await getSoundCloudClientId(force);
    if (!cid) continue;
    try {
      const res = await fetch(
        `${SC_API_V2}/search/tracks?q=${encodeURIComponent(query.trim())}&limit=24&client_id=${encodeURIComponent(cid)}`,
        {
          headers: {
            'User-Agent': BROWSER_UA,
            Origin: 'https://soundcloud.com',
            Referer: 'https://soundcloud.com/',
          },
          signal: AbortSignal.timeout(8000),
        }
      );
      if ((res.status === 401 || res.status === 403) && !force) continue;
      if (!res.ok) return [];
      const data = (await res.json()) as { collection?: unknown[] };
      return (data.collection ?? []).map(normalizeScTrack).filter((t): t is StreamTrackDTO => Boolean(t));
    } catch {
      if (force) return [];
    }
  }
  return [];
}

export interface SoundCloudResolvedDownload {
  url: string;
  protocol: 'progressive' | 'hls';
  mimeType: string;
}

export async function resolveSoundCloudDownloadTarget(
  numericOrScId: string,
  oauthToken?: string
): Promise<SoundCloudResolvedDownload | null> {
  const cleanId = numericOrScId.replace(/^sc-/, '').trim();
  if (!/^\d+$/.test(cleanId)) return null;

  for (const force of [false, true]) {
    const cid = await getSoundCloudClientId(force);
    if (!cid) continue;

    const scHeaders: Record<string, string> = {
      'User-Agent': BROWSER_UA,
      Origin: 'https://soundcloud.com',
      Referer: 'https://soundcloud.com/',
    };
    if (oauthToken) scHeaders.Authorization = `OAuth ${oauthToken}`;

    try {
      const trackRes = await fetch(`${SC_API_V2}/tracks/${cleanId}?client_id=${encodeURIComponent(cid)}`, {
        headers: scHeaders,
        signal: AbortSignal.timeout(8000),
      });
      if ((trackRes.status === 401 || trackRes.status === 403) && !force) continue;
      if (!trackRes.ok) return null;
      const trackObj = (await trackRes.json()) as {
        policy?: string;
        media?: { transcodings?: Array<{ url?: string; quality?: string; format?: { protocol?: string; mime_type?: string } }> };
      };
      if (trackObj.policy?.toUpperCase() === 'SNIP') {
        return null;
      }

      const trans = [...(trackObj.media?.transcodings ?? [])];
      const rank = (t: { quality?: string; format?: { protocol?: string; mime_type?: string } }): number => {
        const proto = t.format?.protocol ?? '';
        const mime = (t.format?.mime_type ?? '').toLowerCase();
        const q = (t.quality ?? '').toLowerCase();
        let score = 0;
        if (q === 'hq') score += 100;
        if (proto === 'progressive') score += 45; // Single-file progressive when HQ/available
        if (mime.includes('mp4a') || mime.includes('aac')) score += 40; // 160kbps AAC CMAF higher bitrate than 128k MP3
        if (mime.includes('opus')) score += 20;
        if (q === 'lq') score -= 30;
        return score;
      };
      trans.sort((a, b) => rank(b) - rank(a));

      for (const item of trans) {
        if (!item.url) continue;
        const sep = item.url.includes('?') ? '&' : '?';
        const urlRes = await fetch(`${item.url}${sep}client_id=${encodeURIComponent(cid)}`, {
          headers: scHeaders,
          signal: AbortSignal.timeout(6000),
        });
        if (!urlRes.ok) continue;
        const d = (await urlRes.json()) as { url?: string };
        if (d.url) {
          const proto = item.format?.protocol === 'progressive' && !d.url.includes('.m3u8')
            ? 'progressive'
            : 'hls';
          return {
            url: d.url,
            protocol: proto,
            mimeType: item.format?.mime_type || 'audio/mp4',
          };
        }
      }
      return null;
    } catch {
      if (force) return null;
    }
  }
  return null;
}

export async function assembleSoundCloudHlsDownload(
  m3u8Url: string,
  corsHeaders: Record<string, string>,
  rawFilename?: string,
  asAttachment = true
): Promise<Response | null> {
  try {
    const manifestRes = await fetch(m3u8Url, {
      headers: { 'User-Agent': BROWSER_UA },
      signal: AbortSignal.timeout(9000),
    });
    if (!manifestRes.ok) return null;
    const manifest = await manifestRes.text();
    const base = new URL(m3u8Url);
    const segments: string[] = [];

    const mapMatch = manifest.match(/#EXT-X-MAP:URI="([^"]+)"/i);
    if (mapMatch?.[1]) {
      segments.push(new URL(mapMatch[1], base).toString());
    }
    for (const rawLine of manifest.split(/\r?\n/)) {
      const line = rawLine.trim();
      if (!line || line.startsWith('#')) continue;
      segments.push(new URL(line, base).toString());
    }
    if (segments.length === 0) return null;

    const isMp4 = Boolean(mapMatch) || segments.some((s) => /\.m4[as](?:\?|$)/i.test(s));
    const ext = isMp4 ? 'm4a' : 'mp3';
    const contentType = isMp4 ? 'audio/mp4' : 'audio/mpeg';
    const safeName = `${sanitizeScDownloadName(rawFilename || 'MUXIS_SoundCloud')}.${ext}`;

    const stream = new ReadableStream<Uint8Array>({
      async start(controller) {
        try {
          for (const segUrl of segments) {
            const segRes = await fetch(segUrl, {
              headers: { 'User-Agent': BROWSER_UA },
              signal: AbortSignal.timeout(15000),
            });
            if (!segRes.ok) {
              throw new Error(`Segment fetch failed (${segRes.status})`);
            }
            const buf = new Uint8Array(await segRes.arrayBuffer());
            if (buf.byteLength > 0) controller.enqueue(buf);
          }
          controller.close();
        } catch (err) {
          controller.error(err);
        }
      },
    });

    const headers = new Headers(corsHeaders);
    headers.set('Content-Type', contentType);
    headers.set('Content-Disposition', `${asAttachment ? 'attachment' : 'inline'}; filename="${safeName}"`);
    headers.set(
      'Access-Control-Expose-Headers',
      'Content-Disposition, Content-Type, Content-Length, Content-Range'
    );
    headers.set('Cache-Control', 'no-store');
    return new Response(stream, { status: 200, headers });
  } catch {
    return null;
  }
}

function sanitizeScDownloadName(raw: string): string {
  const clean = raw
    .replace(/\.[a-z0-9]{2,5}$/i, '')
    .replace(/[<>:"/\\|?*\x00-\x1f]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  return (clean || 'MUXIS_SoundCloud').slice(0, 96);
}

export async function resolveSoundCloudStreamUrl(
  numericOrScId: string,
  oauthToken?: string,
  progressiveOnly = false
): Promise<string | null> {
  const cleanId = numericOrScId.replace(/^sc-/, '').trim();
  if (!/^\d+$/.test(cleanId)) return null;
  const cid = await getSoundCloudClientId();
  if (!cid) return null;

  const scHeaders: Record<string, string> = {
    'User-Agent': BROWSER_UA,
    Origin: 'https://soundcloud.com',
    Referer: 'https://soundcloud.com/',
  };
  if (oauthToken) scHeaders.Authorization = `OAuth ${oauthToken}`;

  try {
    const trackRes = await fetch(`${SC_API_V2}/tracks/${cleanId}?client_id=${encodeURIComponent(cid)}`, {
      headers: scHeaders,
      signal: AbortSignal.timeout(7000),
    });
    if (!trackRes.ok) return null;
    const trackObj = (await trackRes.json()) as {
      policy?: string;
      media?: { transcodings?: Array<{ url?: string; format?: { protocol?: string } }> };
    };
    if (progressiveOnly && trackObj.policy?.toUpperCase() === 'SNIP') {
      return null;
    }
    const trans = trackObj.media?.transcodings ?? [];
    const progressive = trans.filter((t) => t.format?.protocol === 'progressive');
    const ordered = progressiveOnly
      ? progressive
      : [
          ...progressive,
          ...trans.filter((t) => t.format?.protocol !== 'progressive'),
        ];
    for (const item of ordered) {
      if (!item.url) continue;
      const sep = item.url.includes('?') ? '&' : '?';
      const urlRes = await fetch(`${item.url}${sep}client_id=${encodeURIComponent(cid)}`, {
        headers: scHeaders,
        signal: AbortSignal.timeout(6000),
      });
      if (!urlRes.ok) continue;
      const d = (await urlRes.json()) as { url?: string };
      if (d.url) return d.url;
    }
  } catch {}
  return null;
}

async function fetchScCharts(cid: string): Promise<StreamTrackDTO[]> {
  try {
    const res = await fetch(
      `${SC_API_V2}/mixed-selections?limit=6&client_id=${encodeURIComponent(cid)}`,
      {
        headers: { 'User-Agent': BROWSER_UA, Origin: 'https://soundcloud.com', Referer: 'https://soundcloud.com/' },
        signal: AbortSignal.timeout(7000),
      }
    );
    if (res.ok) {
      const data = (await res.json()) as {
        collection?: Array<{ items?: { collection?: unknown[] } }>;
      };
      const out: StreamTrackDTO[] = [];
      const seen = new Set<string>();
      for (const shelf of data.collection ?? []) {
        for (const item of shelf.items?.collection ?? []) {
          const obj = item as Record<string, unknown>;
          if (obj.kind === 'track') {
            const tr = normalizeScTrack(obj);
            if (tr && !seen.has(tr.id)) {
              seen.add(tr.id);
              out.push(tr);
            }
          } else {
            const pl = normalizeScPlaylist(obj);
            if (pl) {
              for (const tr of pl.tracks) {
                if (!seen.has(tr.id)) {
                  seen.add(tr.id);
                  out.push(tr);
                }
              }
            }
          }
          if (out.length >= 20) break;
        }
        if (out.length >= 20) break;
      }
      if (out.length > 0) return out;
    }
  } catch {}
  return await searchSoundCloudTracks('trending top hits');
}

async function connectSoundCloud(cred: StoredCredential): Promise<{
  displayName: string;
  avatarUrl: string | null;
  planBadge: string;
  playlists: PlatformPlaylistDTO[];
  likedTracks: StreamTrackDTO[];
  recommendedTracks: StreamTrackDTO[];
}> {
  const cid = await getSoundCloudClientId();
  if (!cid) throw new Error('Unable to initialize SoundCloud API gateway right now.');

  const headers: Record<string, string> = {
    'User-Agent': BROWSER_UA,
    Origin: 'https://soundcloud.com',
    Referer: 'https://soundcloud.com/',
  };

  if (cred.mode === 'oauth_pkce' && cred.oauthCode && cred.codeVerifier && cred.clientId && cred.redirectUri) {
    const tokenRes = await fetch('https://secure.soundcloud.com/oauth/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded', Accept: 'application/json' },
      body: new URLSearchParams({
        grant_type: 'authorization_code',
        client_id: cred.clientId.trim(),
        ...(cred.clientSecret ? { client_secret: cred.clientSecret.trim() } : {}),
        redirect_uri: cred.redirectUri.trim(),
        code_verifier: cred.codeVerifier.trim(),
        code: cred.oauthCode.trim(),
      }).toString(),
      signal: AbortSignal.timeout(8000),
    });
    if (!tokenRes.ok) {
      throw new Error('SoundCloud OAuth sign-in exchange failed. Verify Client ID / Redirect URI or try Profile URL.');
    }
    const td = (await tokenRes.json()) as { access_token?: string };
    if (!td.access_token) throw new Error('SoundCloud OAuth did not return an access token.');
    cred.mode = 'oauth_token';
    cred.accessToken = td.access_token;
    delete cred.oauthCode;
    delete cred.codeVerifier;
  }

  if (cred.mode === 'oauth_token' && cred.accessToken) {
    const tok = cred.accessToken.trim().replace(/^OAuth\s+/i, '').replace(/^Bearer\s+/i, '');
    headers.Authorization = `OAuth ${tok}`;
    let meRes = await fetch(`${SC_API_V2}/me?client_id=${encodeURIComponent(cid)}`, {
      headers,
      signal: AbortSignal.timeout(7000),
    });
    if (!meRes.ok && (meRes.status === 401 || meRes.status === 403)) {
      headers.Authorization = `Bearer ${tok}`;
      meRes = await fetch(`${SC_API_V2}/me?client_id=${encodeURIComponent(cid)}`, {
        headers,
        signal: AbortSignal.timeout(7000),
      });
    }
    if (!meRes.ok) throw new Error('SoundCloud OAuth token rejected (expired or invalid).');
    const me = (await meRes.json()) as { id?: number | string; full_name?: string; username?: string; avatar_url?: string };
    const displayName = (me.full_name || me.username || '').trim();
    if (!displayName) throw new Error('Could not read SoundCloud profile.');
    const meId = me.id ? String(me.id) : '';

    const [plRes, likesRes, likesAltRes, uidLikesRes, charts] = await Promise.all([
      fetch(`${SC_API_V2}/me/library/all?limit=40&client_id=${encodeURIComponent(cid)}`, { headers }).catch(() => null),
      fetch(`${SC_API_V2}/me/track_likes?limit=50&client_id=${encodeURIComponent(cid)}`, { headers }).catch(() => null),
      fetch(`${SC_API_V2}/me/likes/tracks?limit=50&client_id=${encodeURIComponent(cid)}`, { headers }).catch(() => null),
      meId
        ? fetch(`${SC_API_V2}/users/${encodeURIComponent(meId)}/track_likes?limit=50&client_id=${encodeURIComponent(cid)}`, { headers }).catch(() => null)
        : Promise.resolve(null),
      fetchScCharts(cid),
    ]);
    const playlists: PlatformPlaylistDTO[] = [];
    if (plRes?.ok) {
      const pd = (await plRes.json()) as { collection?: unknown[] };
      for (const item of pd.collection ?? []) {
        const pl = normalizeScPlaylist(item);
        if (pl) playlists.push(pl);
      }
    }
    const likedTracks: StreamTrackDTO[] = [];
    const seenLikes = new Set<string>();
    for (const lRes of [likesRes, likesAltRes, uidLikesRes]) {
      if (!lRes?.ok) continue;
      const ld = (await lRes.json()) as { collection?: unknown[] };
      for (const item of ld.collection ?? []) {
        const tr = normalizeScTrack(item);
        if (tr && !seenLikes.has(tr.id)) {
          seenLikes.add(tr.id);
          likedTracks.push(tr);
        }
      }
      if (likedTracks.length > 0) break;
    }
    return {
      displayName,
      avatarUrl: upgradeScArt(me.avatar_url),
      planBadge: 'OAuth Linked',
      playlists,
      likedTracks,
      recommendedTracks: charts.length ? charts : likedTracks.slice(0, 12),
    };
  }

  let rawUrl = (cred.profileUrl || '').trim();
  if (!rawUrl) throw new Error('Enter your SoundCloud profile URL, @handle, or playlist link.');
  if (!rawUrl.startsWith('http')) {
    rawUrl = `https://soundcloud.com/${rawUrl.replace(/^@/, '')}`;
  }
  const resolveRes = await fetch(
    `${SC_API_V2}/resolve?url=${encodeURIComponent(rawUrl)}&client_id=${encodeURIComponent(cid)}`,
    { headers, signal: AbortSignal.timeout(8000) }
  );
  if (!resolveRes.ok) {
    throw new Error('Could not find that SoundCloud profile or playlist URL. Check that it is public.');
  }
  const resolved = (await resolveRes.json()) as Record<string, unknown>;
  const kind = String(resolved.kind || '').toLowerCase();

  if (kind === 'user') {
    const uid = resolved.id;
    const displayName = String(resolved.full_name || resolved.username || 'SoundCloud Creator').trim();
    const avatarUrl = upgradeScArt(resolved.avatar_url as string | undefined);
    const [plRes, likesRes, altLikesRes, tracksRes, charts] = await Promise.all([
      fetch(`${SC_API_V2}/users/${uid}/playlists?limit=30&client_id=${encodeURIComponent(cid)}`, { headers }).catch(() => null),
      fetch(`${SC_API_V2}/users/${uid}/track_likes?limit=40&client_id=${encodeURIComponent(cid)}`, { headers }).catch(() => null),
      fetch(`${SC_API_V2}/users/${uid}/likes?limit=40&client_id=${encodeURIComponent(cid)}`, { headers }).catch(() => null),
      fetch(`${SC_API_V2}/users/${uid}/tracks?limit=24&client_id=${encodeURIComponent(cid)}`, { headers }).catch(() => null),
      fetchScCharts(cid),
    ]);
    const playlists: PlatformPlaylistDTO[] = [];
    if (plRes?.ok) {
      const pd = (await plRes.json()) as { collection?: unknown[] };
      for (const item of pd.collection ?? []) {
        const pl = normalizeScPlaylist(item);
        if (pl) playlists.push(pl);
      }
    }
    const likedTracks: StreamTrackDTO[] = [];
    for (const lr of [likesRes, altLikesRes]) {
      if (!lr?.ok) continue;
      const ld = (await lr.json()) as { collection?: unknown[] };
      for (const item of ld.collection ?? []) {
        const tr = normalizeScTrack(item);
        if (tr) likedTracks.push(tr);
      }
      if (likedTracks.length > 0) break;
    }
    let userTracks: StreamTrackDTO[] = [];
    if (tracksRes?.ok) {
      const td = (await tracksRes.json()) as { collection?: unknown[] };
      userTracks = (td.collection ?? []).map(normalizeScTrack).filter((t): t is StreamTrackDTO => Boolean(t));
    }
    if (!likedTracks.length && userTracks.length) likedTracks.push(...userTracks);
    return {
      displayName,
      avatarUrl,
      planBadge: 'Public Hub Sync',
      playlists,
      likedTracks,
      recommendedTracks: userTracks.length ? userTracks : charts,
    };
  }

  if (kind === 'playlist') {
    const pl = normalizeScPlaylist(resolved);
    if (!pl) throw new Error('SoundCloud playlist had no readable tracks.');
    const charts = await fetchScCharts(cid);
    return {
      displayName: pl.title,
      avatarUrl: pl.artworkUrl,
      planBadge: `${pl.trackCount} Tracks Set`,
      playlists: [pl],
      likedTracks: pl.tracks.slice(0, 25),
      recommendedTracks: charts,
    };
  }

  const single = normalizeScTrack(resolved);
  if (!single) throw new Error('Unsupported SoundCloud link type. Try a profile or set URL.');
  const charts = await fetchScCharts(cid);
  return {
    displayName: single.artist,
    avatarUrl: single.artworkUrl,
    planBadge: 'Track Linked',
    playlists: [],
    likedTracks: [single],
    recommendedTracks: [single, ...charts.slice(0, 12)],
  };
}

async function computeSapisidAuthHeader(cookieStr: string, explicitSapisid?: string): Promise<string | null> {
  let sap = (explicitSapisid || '').trim();
  if (!sap) {
    const match = cookieStr.match(/(?:__Secure-3PAPISID|SAPISID)=([^;\s]+)/i);
    if (match) sap = match[1];
  }
  if (!sap) return null;
  const ts = Math.floor(Date.now() / 1000);
  const digest = await crypto.subtle.digest('SHA-1', new TextEncoder().encode(`${ts} ${sap} ${YT_MUSIC_ORIGIN}`));
  const hex = Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
  return `SAPISIDHASH ${ts}_${hex}`;
}

function extractYtPlaylistsFromBrowse(data: unknown): PlatformPlaylistDTO[] {
  const out: PlatformPlaylistDTO[] = [];
  const seen = new Set<string>();
  function walk(node: unknown) {
    if (Array.isArray(node)) {
      node.forEach(walk);
      return;
    }
    if (!node || typeof node !== 'object') return;
    const obj = node as Record<string, unknown>;
    const twoRow = obj.musicTwoRowItemRenderer as Record<string, unknown> | undefined;
    if (twoRow) {
      const browseId =
        (((twoRow.navigationEndpoint as Record<string, unknown>)?.browseEndpoint as Record<string, unknown>)
          ?.browseId as string) || '';
      const runs = (((twoRow.title as Record<string, unknown>)?.runs as Array<{ text?: string }>) ?? []);
      const title = runs[0]?.text?.trim() || '';
      const isCollection =
        browseId.startsWith('VL') ||
        browseId.startsWith('PL') ||
        browseId.startsWith('RD') ||
        browseId.startsWith('MPREb_') ||
        browseId.startsWith('OLAK5uy_');
      if (browseId && title && isCollection && !seen.has(browseId)) {
        seen.add(browseId);
        const subRuns = (((twoRow.subtitle as Record<string, unknown>)?.runs as Array<{ text?: string }>) ?? []);
        const sub = subRuns.map((r) => r.text ?? '').join('').trim();
        const thumbs =
          (((twoRow.thumbnailRenderer as Record<string, unknown>)?.musicThumbnailRenderer as Record<string, unknown>)
            ?.thumbnail as Record<string, unknown>)?.thumbnails as Array<{ url?: string }> | undefined;
        const isAlbum = browseId.startsWith('MPREb_') || browseId.startsWith('OLAK5uy_');
        out.push({
          id: browseId,
          title,
          description: sub || (isAlbum ? 'YouTube Music Album' : 'YouTube Music Playlist'),
          artworkUrl: thumbs?.length ? thumbs[thumbs.length - 1].url ?? null : null,
          trackCount: 0,
          tracks: [],
        });
      }
    }
    for (const v of Object.values(obj)) {
      if (v && typeof v === 'object') walk(v);
    }
  }
  walk(data);
  return out;
}

function extractYtTwoRowTracks(data: unknown): StreamTrackDTO[] {
  const out: StreamTrackDTO[] = [];
  const seen = new Set<string>();
  function walk(node: unknown) {
    if (Array.isArray(node)) {
      node.forEach(walk);
      return;
    }
    if (!node || typeof node !== 'object') return;
    const obj = node as Record<string, unknown>;
    const twoRow = obj.musicTwoRowItemRenderer as Record<string, unknown> | undefined;
    if (twoRow) {
      const nav = twoRow.navigationEndpoint as Record<string, unknown> | undefined;
      const vid =
        ((nav?.watchEndpoint as Record<string, unknown>)?.videoId as string) ||
        ((((((twoRow.thumbnailOverlay as Record<string, unknown>)?.musicItemThumbnailOverlayRenderer as Record<string, unknown>)
          ?.content as Record<string, unknown>)?.musicPlayButtonRenderer as Record<string, unknown>)
          ?.playNavigationEndpoint as Record<string, unknown>)?.watchEndpoint as Record<string, unknown>)?.videoId as string;
      const runs = (((twoRow.title as Record<string, unknown>)?.runs as Array<{ text?: string }>) ?? []);
      const title = runs[0]?.text?.trim() || '';
      if (vid && title && !seen.has(vid)) {
        seen.add(vid);
        const subRuns = (((twoRow.subtitle as Record<string, unknown>)?.runs as Array<{ text?: string }>) ?? []);
        const subTokens = subRuns
          .map((r) => (r.text ?? '').trim())
          .filter((t) => t && !['•', '·', 'song', 'video', 'single', 'ep', 'album'].includes(t.toLowerCase()));
        const artist = subTokens[0] || 'YouTube Music';
        const thumbs =
          (((twoRow.thumbnailRenderer as Record<string, unknown>)?.musicThumbnailRenderer as Record<string, unknown>)
            ?.thumbnail as Record<string, unknown>)?.thumbnails as Array<{ url?: string }> | undefined;
        out.push({
          id: `yt-${vid}`,
          title,
          artist,
          album: 'YouTube Music Featured',
          durationSec: 210,
          artworkUrl: thumbs?.length ? thumbs[thumbs.length - 1].url ?? null : null,
          source: 'youtube',
          audioFormat: 'AAC Audio',
        });
      }
    }
    for (const v of Object.values(obj)) {
      if (v && typeof v === 'object') walk(v);
    }
  }
  walk(data);
  return out;
}

function mergeYtPlaylists(primary: PlatformPlaylistDTO[], secondary: PlatformPlaylistDTO[], maxTotal = 45): PlatformPlaylistDTO[] {
  const out: PlatformPlaylistDTO[] = [];
  const seen = new Set<string>();
  for (const list of [primary, secondary]) {
    for (const p of list) {
      const normKey = p.id.replace(/^VL/, '');
      if (!p.id || seen.has(p.id) || seen.has(normKey)) continue;
      seen.add(p.id);
      seen.add(normKey);
      out.push(p);
      if (out.length >= maxTotal) return out;
    }
  }
  return out;
}

function mergeYtTracks(groups: StreamTrackDTO[][], maxTotal = 50): StreamTrackDTO[] {
  const out: StreamTrackDTO[] = [];
  const seen = new Set<string>();
  for (const g of groups) {
    for (const t of g) {
      if (!t.id || !seen.add(t.id)) continue;
      out.push(t);
      if (out.length >= maxTotal) return out;
    }
  }
  return out;
}

async function fetchYtEdgeMixes(baseHeaders: Record<string, string>): Promise<{
  playlists: PlatformPlaylistDTO[];
  tracks: StreamTrackDTO[];
}> {
  const queries = [
    { id: 'yt-mix-top', title: 'YouTube Music Top Hits', q: 'Top Music Hits 2026 official audio', desc: 'Global YouTube Music Trending' },
    { id: 'yt-mix-chill', title: 'YouTube Music Chill & Lofi Mix', q: 'Lofi Chill Electronic Beats', desc: 'Curated YouTube Music Focus' },
  ];
  const results = await Promise.all(
    queries.map((item) =>
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/search`, {
        method: 'POST',
        headers: baseHeaders,
        body: JSON.stringify({
          context: WEB_REMIX_CTX,
          query: item.q,
          params: 'EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D',
        }),
        signal: AbortSignal.timeout(7000),
      })
        .then(async (r) => (r.ok ? extractResponsiveItems(await r.json()).slice(0, 15) : []))
        .catch(() => [] as StreamTrackDTO[])
    )
  );
  const playlists: PlatformPlaylistDTO[] = [];
  const tracks: StreamTrackDTO[] = [];
  const seen = new Set<string>();
  queries.forEach((item, idx) => {
    const list = results[idx] || [];
    if (list.length) {
      playlists.push({
        id: item.id,
        title: item.title,
        description: item.desc,
        artworkUrl: list[0].artworkUrl ?? null,
        trackCount: list.length,
        tracks: list,
      });
      for (const t of list) {
        if (seen.add(t.id)) tracks.push(t);
      }
    }
  });
  return { playlists, tracks };
}

async function connectYouTubeMusic(cred: StoredCredential): Promise<{
  displayName: string;
  avatarUrl: string | null;
  planBadge: string;
  playlists: PlatformPlaylistDTO[];
  likedTracks: StreamTrackDTO[];
  recommendedTracks: StreamTrackDTO[];
}> {
  const baseHeaders: Record<string, string> = {
    'Content-Type': 'application/json',
    Origin: YT_MUSIC_ORIGIN,
    Referer: `${YT_MUSIC_ORIGIN}/`,
    'User-Agent': BROWSER_UA,
  };

  if (cred.mode === 'oauth_token' && cred.accessToken) {
    const ytBearer = cred.accessToken.trim().replace(/^Bearer\s+/i, '');
    const gHeaders = { Authorization: `Bearer ${ytBearer}`, Accept: 'application/json' };
    const [uiRes, chRes, plRes, lmRes, likeRes, homeFeedRes, exploreRes, chartsRes] = await Promise.all([
      fetch('https://www.googleapis.com/oauth2/v3/userinfo', {
        headers: gHeaders,
        signal: AbortSignal.timeout(6000),
      }).catch(() => null),
      fetch('https://www.googleapis.com/youtube/v3/channels?part=snippet&mine=true', {
        headers: gHeaders,
        signal: AbortSignal.timeout(7000),
      }).catch(() => null),
      fetch('https://www.googleapis.com/youtube/v3/playlists?part=snippet,contentDetails&mine=true&maxResults=35', {
        headers: gHeaders,
        signal: AbortSignal.timeout(7000),
      }).catch(() => null),
      fetch('https://www.googleapis.com/youtube/v3/playlistItems?part=snippet,contentDetails&playlistId=LM&maxResults=35', {
        headers: gHeaders,
        signal: AbortSignal.timeout(7000),
      }).catch(() => null),
      fetch('https://www.googleapis.com/youtube/v3/videos?part=snippet,contentDetails&myRating=like&maxResults=35', {
        headers: gHeaders,
        signal: AbortSignal.timeout(7000),
      }).catch(() => null),
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
        method: 'POST',
        headers: baseHeaders,
        body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'FEmusic_home' }),
      }).catch(() => null),
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
        method: 'POST',
        headers: baseHeaders,
        body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'FEmusic_explore' }),
      }).catch(() => null),
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
        method: 'POST',
        headers: baseHeaders,
        body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'FEmusic_charts' }),
      }).catch(() => null),
    ]);

    const userInfo = uiRes?.ok
      ? ((await uiRes.json()) as { name?: string; email?: string; picture?: string })
      : null;

    if (!userInfo && !chRes?.ok && !plRes?.ok && !likeRes?.ok && !lmRes?.ok) {
      throw new Error('Google sign-in token expired or invalid. Please sign in with Google again.');
    }

    if (!chRes?.ok && !plRes?.ok && !likeRes?.ok && !lmRes?.ok) {
      const errText = plRes ? await plRes.text().catch(() => '') : '';
      if (errText.includes('ACCESS_TOKEN_SCOPE_INSUFFICIENT') || errText.includes('insufficientPermissions')) {
        throw new Error(
          'Google Sign-In completed without YouTube read access (youtube.readonly). Tap Reconnect Google and check "View your YouTube account" on the consent screen — or link a YouTube Playlist URL / Cookie.'
        );
      }
      if (errText.includes('accessNotConfigured') || errText.includes('API has not been used')) {
        throw new Error(
          'YouTube Data API v3 is not enabled on the Google Cloud project yet. Enable youtube.googleapis.com in GCP Console or paste a YouTube Playlist URL / Cookie.'
        );
      }
      throw new Error('Could not read your YouTube Music library from Google. Please grant YouTube permission or try Cookie / Playlist Link.');
    }

    const chJson = chRes?.ok
      ? ((await chRes.json()) as { items?: Array<{ snippet?: { title?: string; thumbnails?: { default?: { url?: string }; high?: { url?: string } } } }> })
      : null;
    const chItem = chJson?.items?.[0]?.snippet;

    const plJson = plRes?.ok
      ? ((await plRes.json()) as {
          items?: Array<{
            id?: string;
            snippet?: { title?: string; description?: string; thumbnails?: { high?: { url?: string }; medium?: { url?: string } } };
            contentDetails?: { itemCount?: number };
          }>;
        })
      : null;
    const personalPlaylists: PlatformPlaylistDTO[] = (plJson?.items ?? [])
      .filter((p) => p.id && p.snippet?.title)
      .map((p) => ({
        id: p.id!,
        title: p.snippet!.title!,
        description: p.snippet?.description || 'Your YouTube Music Playlist',
        artworkUrl: p.snippet?.thumbnails?.high?.url || p.snippet?.thumbnails?.medium?.url || null,
        trackCount: p.contentDetails?.itemCount ?? 0,
        tracks: [],
      }));

    if (personalPlaylists.length) {
      await Promise.all(
        personalPlaylists.slice(0, 6).map(async (pl) => {
          const itemRes = await fetch(
            `https://www.googleapis.com/youtube/v3/playlistItems?part=snippet,contentDetails&playlistId=${encodeURIComponent(pl.id)}&maxResults=30`,
            { headers: gHeaders, signal: AbortSignal.timeout(7000) }
          ).catch(() => null);
          if (!itemRes?.ok) return;
          const fp = (await itemRes.json()) as {
            items?: Array<{
              snippet?: {
                title?: string;
                videoOwnerChannelTitle?: string;
                channelTitle?: string;
                resourceId?: { videoId?: string };
                thumbnails?: { high?: { url?: string }; medium?: { url?: string } };
              };
            }>;
          };
          pl.tracks = (fp.items ?? [])
            .filter((it) => it.snippet?.resourceId?.videoId && it.snippet?.title && it.snippet.title !== 'Private video')
            .map((it) => ({
              id: `yt-${it.snippet!.resourceId!.videoId}`,
              title: it.snippet!.title!,
              artist: (it.snippet!.videoOwnerChannelTitle || it.snippet!.channelTitle || 'YouTube Music').replace(/\s*-\s*Topic$/i, ''),
              album: pl.title,
              durationSec: 210,
              artworkUrl: it.snippet!.thumbnails?.high?.url || it.snippet!.thumbnails?.medium?.url || null,
              source: 'youtube',
              audioFormat: 'YouTube Google OAuth',
            }));
          if (pl.tracks.length && !pl.artworkUrl) {
            pl.artworkUrl = pl.tracks[0].artworkUrl ?? null;
          }
          pl.trackCount = Math.max(pl.trackCount, pl.tracks.length);
        })
      );
    }

    const lmJson = lmRes?.ok
      ? ((await lmRes.json()) as {
          items?: Array<{
            snippet?: {
              title?: string;
              videoOwnerChannelTitle?: string;
              channelTitle?: string;
              resourceId?: { videoId?: string };
              thumbnails?: { high?: { url?: string }; medium?: { url?: string } };
            };
          }>;
        })
      : null;
    const lmLikedTracks: StreamTrackDTO[] = (lmJson?.items ?? [])
      .filter((it) => it.snippet?.resourceId?.videoId && it.snippet?.title && it.snippet.title !== 'Private video')
      .map((it) => ({
        id: `yt-${it.snippet!.resourceId!.videoId}`,
        title: it.snippet!.title!,
        artist: (it.snippet!.videoOwnerChannelTitle || it.snippet!.channelTitle || 'YouTube Music').replace(/\s*-\s*Topic$/i, ''),
        album: 'YouTube Liked Music',
        durationSec: 210,
        artworkUrl: it.snippet!.thumbnails?.high?.url || it.snippet!.thumbnails?.medium?.url || null,
        source: 'youtube',
        audioFormat: 'YouTube Liked Music',
      }));

    const likeJson = likeRes?.ok
      ? ((await likeRes.json()) as {
          items?: Array<{
            id?: string;
            snippet?: { title?: string; channelTitle?: string; thumbnails?: { high?: { url?: string }; medium?: { url?: string } } };
          }>;
        })
      : null;
    const ratedLikedTracks: StreamTrackDTO[] = (likeJson?.items ?? [])
      .filter((v) => v.id && v.snippet?.title)
      .map((v) => ({
        id: `yt-${v.id}`,
        title: v.snippet!.title!,
        artist: (v.snippet!.channelTitle || 'YouTube Creator').replace(/\s*-\s*Topic$/i, ''),
        album: 'YouTube Liked Music',
        durationSec: 210,
        artworkUrl: v.snippet!.thumbnails?.high?.url || v.snippet!.thumbnails?.medium?.url || null,
        source: 'youtube',
        audioFormat: 'YouTube Google OAuth',
      }));

    const likedTracks = mergeYtTracks([lmLikedTracks, ratedLikedTracks], 50);

    const homeFeedRaw = homeFeedRes?.ok ? await homeFeedRes.json() : null;
    const exploreRaw = exploreRes?.ok ? await exploreRes.json() : null;
    const chartsRaw = chartsRes?.ok ? await chartsRes.json() : null;

    const homeFeaturedPlaylists = homeFeedRaw ? extractYtPlaylistsFromBrowse(homeFeedRaw).slice(0, 14) : [];
    const exploreFeaturedPlaylists = exploreRaw ? extractYtPlaylistsFromBrowse(exploreRaw).slice(0, 10) : [];
    const exploreTwoRowTracks = exploreRaw ? extractYtTwoRowTracks(exploreRaw).slice(0, 20) : [];
    const exploreRespTracks = exploreRaw ? extractResponsiveItems(exploreRaw).slice(0, 16) : [];
    const chartTracks = chartsRaw ? extractResponsiveItems(chartsRaw).slice(0, 20) : [];

    const edgeMix =
      !personalPlaylists.length && !homeFeaturedPlaylists.length
        ? await fetchYtEdgeMixes(baseHeaders)
        : { playlists: [], tracks: [] };

    const playlists = mergeYtPlaylists(
      personalPlaylists,
      [...homeFeaturedPlaylists, ...exploreFeaturedPlaylists, ...edgeMix.playlists],
      45
    );

    const recommendedTracks = mergeYtTracks(
      [exploreTwoRowTracks, exploreRespTracks, chartTracks, edgeMix.tracks, personalPlaylists[0]?.tracks ?? [], likedTracks],
      30
    );

    const finalLiked = likedTracks.length ? likedTracks : recommendedTracks.slice(0, 20);
    const hasPersonalYtApi = Boolean(chRes?.ok || plRes?.ok || likeRes?.ok || lmRes?.ok);

    return {
      displayName: chItem?.title || userInfo?.name || userInfo?.email || 'YouTube Music Account',
      avatarUrl: chItem?.thumbnails?.high?.url || chItem?.thumbnails?.default?.url || userInfo?.picture || null,
      planBadge: hasPersonalYtApi ? 'Google YouTube Linked' : 'Google Account · YT Hub',
      playlists,
      likedTracks: finalLiked,
      recommendedTracks,
    };
  }

  if (cred.mode === 'google_hub') {
    const [homeRes, exploreRes, chartsRes, edgeMix] = await Promise.all([
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
        method: 'POST',
        headers: baseHeaders,
        body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'FEmusic_home' }),
      }).catch(() => null),
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
        method: 'POST',
        headers: baseHeaders,
        body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'FEmusic_explore' }),
      }).catch(() => null),
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
        method: 'POST',
        headers: baseHeaders,
        body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'FEmusic_charts' }),
      }).catch(() => null),
      fetchYtEdgeMixes(baseHeaders),
    ]);
    const homeRaw = homeRes?.ok ? await homeRes.json() : null;
    const exploreRaw = exploreRes?.ok ? await exploreRes.json() : null;
    const chartsRaw = chartsRes?.ok ? await chartsRes.json() : null;
    const homePls = homeRaw ? extractYtPlaylistsFromBrowse(homeRaw).slice(0, 12) : [];
    const explorePls = exploreRaw ? extractYtPlaylistsFromBrowse(exploreRaw).slice(0, 8) : [];
    const exploreTracks = exploreRaw ? extractYtTwoRowTracks(exploreRaw).slice(0, 18) : [];
    const chartTracks = chartsRaw ? extractResponsiveItems(chartsRaw).slice(0, 20) : [];
    const playlists = mergeYtPlaylists(homePls, [...explorePls, ...edgeMix.playlists], 30);
    const tracks = mergeYtTracks([exploreTracks, chartTracks, edgeMix.tracks], 30);
    return {
      displayName: cred.profileUrl?.trim() || 'YouTube Music Listener',
      avatarUrl: cred.sapisid?.startsWith('http') ? cred.sapisid : (tracks[0]?.artworkUrl ?? null),
      planBadge: 'Google Account · YT Hub',
      playlists,
      likedTracks: tracks,
      recommendedTracks: tracks,
    };
  }

  if (cred.mode === 'cookie' && cred.cookie) {
    const cookieHeader = cred.cookie.trim();
    const auth = await computeSapisidAuthHeader(cookieHeader, cred.sapisid);
    if (!auth) throw new Error('Missing SAPISID / __Secure-3PAPISID value in pasted YouTube cookie.');
    const headers = { ...baseHeaders, Cookie: cookieHeader, Authorization: auth };

    const [acctRes, plRes, likedRes, lmRes, homeFeedRes, exploreRes, chartsRes] = await Promise.all([
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/account/account_menu`, {
        method: 'POST',
        headers,
        body: JSON.stringify({ context: WEB_REMIX_CTX }),
      }).catch(() => null),
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
        method: 'POST',
        headers,
        body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'FEmusic_liked_playlists' }),
      }).catch(() => null),
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
        method: 'POST',
        headers,
        body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'FEmusic_liked_videos' }),
      }).catch(() => null),
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
        method: 'POST',
        headers,
        body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'VLLM' }),
      }).catch(() => null),
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
        method: 'POST',
        headers,
        body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'FEmusic_home' }),
      }).catch(() => null),
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
        method: 'POST',
        headers: baseHeaders,
        body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'FEmusic_explore' }),
      }).catch(() => null),
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
        method: 'POST',
        headers: baseHeaders,
        body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'FEmusic_charts' }),
      }).catch(() => null),
    ]);

    let displayName = '';
    let avatarUrl: string | null = null;
    if (acctRes?.ok) {
      const aJson = JSON.stringify(await acctRes.json());
      const nameMatch = aJson.match(/"accountName":\{"runs":\[\{"text":"([^"]+)"/);
      const imgMatch = aJson.match(/"accountPhoto":\{"thumbnails":\[\{"url":"([^"]+)"/);
      if (nameMatch) displayName = nameMatch[1];
      if (imgMatch) avatarUrl = imgMatch[1];
    }
    const personalPls = plRes?.ok ? extractYtPlaylistsFromBrowse(await plRes.json()) : [];
    if (personalPls.length) {
      await Promise.all(
        personalPls.slice(0, 4).map(async (pl) => {
          const r = await fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
            method: 'POST',
            headers,
            body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: pl.id }),
            signal: AbortSignal.timeout(6000),
          }).catch(() => null);
          if (r?.ok) {
            pl.tracks = extractResponsiveItems(await r.json()).slice(0, 35);
            pl.trackCount = Math.max(pl.trackCount, pl.tracks.length);
            if (!pl.artworkUrl && pl.tracks[0]?.artworkUrl) pl.artworkUrl = pl.tracks[0].artworkUrl;
          }
        })
      );
    }
    const homeRaw = homeFeedRes?.ok ? await homeFeedRes.json() : null;
    const exploreRaw = exploreRes?.ok ? await exploreRes.json() : null;
    const chartsRaw = chartsRes?.ok ? await chartsRes.json() : null;
    const homePls = homeRaw ? extractYtPlaylistsFromBrowse(homeRaw).slice(0, 12) : [];
    const homeTwoRow = homeRaw ? extractYtTwoRowTracks(homeRaw).slice(0, 18) : [];
    const exploreTwoRow = exploreRaw ? extractYtTwoRowTracks(exploreRaw).slice(0, 18) : [];
    const playlists = mergeYtPlaylists(personalPls, homePls, 40);

    const likedFromBrowse = likedRes?.ok ? extractResponsiveItems(await likedRes.json()).slice(0, 35) : [];
    const likedFromLm = lmRes?.ok ? extractResponsiveItems(await lmRes.json()).slice(0, 35) : [];
    const likedTracks = mergeYtTracks([likedFromLm, likedFromBrowse], 45);
    const recommendedTracks = mergeYtTracks(
      [homeTwoRow, exploreTwoRow, chartsRaw ? extractResponsiveItems(chartsRaw).slice(0, 20) : [], likedTracks],
      30
    );
    if (!displayName && !personalPls.length && !likedTracks.length) {
      throw new Error('Could not verify YouTube session cookies (cookies may be expired or logged out).');
    }
    return {
      displayName: displayName || 'YouTube Music Account',
      avatarUrl,
      planBadge: 'Session Linked',
      playlists,
      likedTracks: likedTracks.length ? likedTracks : recommendedTracks.slice(0, 20),
      recommendedTracks,
    };
  }

  const raw = (cred.profileUrl || '').trim();
  if (!raw) throw new Error('Paste a YouTube Music playlist URL (list=...) or channel URL / @handle.');
  let browseId = '';
  let listId = '';
  try {
    const u = new URL(raw.startsWith('http') ? raw : `https://music.youtube.com/${raw}`);
    listId = u.searchParams.get('list') || '';
    const chMatch = u.pathname.match(/\/channel\/(UC[a-zA-Z0-9_-]+)/);
    const plMatch = u.pathname.match(/\/browse\/([a-zA-Z0-9_-]+)/);
    if (listId) browseId = listId.startsWith('VL') ? listId : `VL${listId}`;
    else if (chMatch) browseId = chMatch[1];
    else if (plMatch) browseId = plMatch[1];
  } catch {
    if (/^(PL|VL|RD|OLAK|UU)[a-zA-Z0-9_-]+$/.test(raw)) {
      listId = raw;
      browseId = raw.startsWith('VL') ? raw : `VL${raw}`;
    } else if (/^UC[a-zA-Z0-9_-]+$/.test(raw)) {
      browseId = raw;
    }
  }

  if (!browseId) {
    // Attempt @handle lookup via YT search
    const cleanQ = raw.replace(/^https?:\/\/[^/]+\//, '').replace(/^@/, '').trim();
    if (!cleanQ) throw new Error('Enter a valid YouTube Music playlist URL, channel ID, or search handle.');
    const [searchRes, chartsRes] = await Promise.all([
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/search`, {
        method: 'POST',
        headers: baseHeaders,
        body: JSON.stringify({ context: WEB_REMIX_CTX, query: cleanQ }),
      }).catch(() => null),
      fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
        method: 'POST',
        headers: baseHeaders,
        body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'FEmusic_charts' }),
      }).catch(() => null),
    ]);
    const searchTracks = searchRes?.ok ? extractResponsiveItems(await searchRes.json()).slice(0, 20) : [];
    const chartTracks = chartsRes?.ok ? extractResponsiveItems(await chartsRes.json()).slice(0, 20) : [];
    if (!searchTracks.length) throw new Error('No YouTube Music tracks matched that link or query.');
    return {
      displayName: cleanQ,
      avatarUrl: searchTracks[0]?.artworkUrl ?? null,
      planBadge: 'YT Hub Linked',
      playlists: [
        {
          id: `yt-custom-${cleanQ.toLowerCase().replace(/[^a-z0-9]/g, '-')}`,
          title: `${cleanQ} Mix`,
          description: 'YouTube Music Curated Link',
          artworkUrl: searchTracks[0]?.artworkUrl ?? null,
          trackCount: searchTracks.length,
          tracks: searchTracks,
        },
      ],
      likedTracks: searchTracks,
      recommendedTracks: chartTracks,
    };
  }

  const [browseRes, chartsRes] = await Promise.all([
    fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
      method: 'POST',
      headers: baseHeaders,
      body: JSON.stringify({ context: WEB_REMIX_CTX, browseId }),
      signal: AbortSignal.timeout(8000),
    }).catch(() => null),
    fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
      method: 'POST',
      headers: baseHeaders,
      body: JSON.stringify({ context: WEB_REMIX_CTX, browseId: 'FEmusic_charts' }),
      signal: AbortSignal.timeout(7000),
    }).catch(() => null),
  ]);

  if (!browseRes?.ok) throw new Error('Could not load that YouTube Music playlist/channel (ensure it is public or unlisted).');
  const bData = (await browseRes.json()) as Record<string, unknown>;
  const tracks = extractResponsiveItems(bData).slice(0, 35);
  const subPlaylists = extractYtPlaylistsFromBrowse(bData);
  const charts = chartsRes?.ok ? extractResponsiveItems(await chartsRes.json()).slice(0, 20) : [];
  const rawStr = JSON.stringify(bData);
  const titleMatch = rawStr.match(/"header":\{[^{}]*"title":\{"runs":\[\{"text":"([^"]+)"/);
  const hubTitle = titleMatch ? titleMatch[1] : listId ? 'YouTube Music Playlist' : 'YouTube Music Channel';
  const cover = tracks[0]?.artworkUrl ?? subPlaylists[0]?.artworkUrl ?? null;

  const playlists: PlatformPlaylistDTO[] = tracks.length
    ? [
        {
          id: browseId,
          title: hubTitle,
          description: 'Synced from YouTube Music',
          artworkUrl: cover,
          trackCount: tracks.length,
          tracks,
        },
        ...subPlaylists,
      ]
    : subPlaylists;

  if (!tracks.length && !playlists.length) {
    throw new Error('YouTube playlist/channel contains no playable music tracks.');
  }

  return {
    displayName: hubTitle,
    avatarUrl: cover,
    planBadge: `${tracks.length} Tracks Linked`,
    playlists,
    likedTracks: tracks,
    recommendedTracks: charts.length ? charts : tracks.slice(0, 15),
  };
}

async function fetchSpotifyTokenFromClientCreds(clientId: string, clientSecret: string): Promise<string> {
  const basic = btoa(`${clientId.trim()}:${clientSecret.trim()}`);
  const res = await fetch('https://accounts.spotify.com/api/token', {
    method: 'POST',
    headers: {
      Authorization: `Basic ${basic}`,
      'Content-Type': 'application/x-www-form-urlencoded',
    },
    body: 'grant_type=client_credentials',
    signal: AbortSignal.timeout(7000),
  });
  if (!res.ok) throw new Error('Spotify Client ID or Client Secret rejected by Spotify Accounts.');
  const d = (await res.json()) as { access_token?: string };
  if (!d.access_token) throw new Error('Spotify did not issue an access token.');
  return d.access_token;
}

function mapSpotifyTrackObj(raw: unknown): StreamTrackDTO | null {
  if (!raw || typeof raw !== 'object') return null;
  const r = raw as Record<string, unknown>;
  const tr = (r.track && typeof r.track === 'object' ? r.track : r) as Record<string, unknown>;
  const id = typeof tr.id === 'string' ? tr.id : '';
  const name = typeof tr.name === 'string' ? tr.name.trim() : '';
  if (!name) return null;
  const artistsArr = Array.isArray(tr.artists) ? (tr.artists as Array<{ name?: string }>) : [];
  const artist = artistsArr.map((a) => a.name).filter(Boolean).join(', ') || 'Spotify Artist';
  const albumObj = (tr.album && typeof tr.album === 'object' ? tr.album : {}) as {
    name?: string;
    images?: Array<{ url?: string }>;
  };
  const artwork = albumObj.images?.[0]?.url ?? null;
  const durMs = typeof tr.duration_ms === 'number' ? tr.duration_ms : 200000;
  const preview = typeof tr.preview_url === 'string' ? tr.preview_url : undefined;
  return {
    id: id ? `sp-${id}` : `sp-${btoa(encodeURIComponent(`${name}-${artist}`)).slice(0, 14)}`,
    title: name,
    artist,
    album: albumObj.name || 'Spotify',
    durationSec: Math.max(15, Math.round(durMs / 1000)),
    artworkUrl: artwork,
    source: 'spotify',
    audioFormat: preview ? 'Spotify Preview / Bridge' : 'Spotify Audio Bridge',
    streamUrl: preview,
  };
}

async function scrapeSpotifyPublicUrl(rawUrl: string): Promise<{
  displayName: string;
  avatarUrl: string | null;
  playlists: PlatformPlaylistDTO[];
  tracks: StreamTrackDTO[];
}> {
  const userMatch = rawUrl.match(/open\.spotify\.com\/user\/([^/?#]+)/i);
  if (userMatch) {
    const uid = decodeURIComponent(userMatch[1]);
    const pageRes = await fetch(`https://open.spotify.com/user/${encodeURIComponent(uid)}`, {
      headers: { 'User-Agent': BROWSER_UA },
      signal: AbortSignal.timeout(8000),
    });
    if (!pageRes.ok) throw new Error('Could not reach that Spotify profile URL (ensure the profile is public).');
    const html = await pageRes.text();
    const titleMatch = html.match(/<meta property="og:title" content="([^"]+)"/i);
    const imgMatch = html.match(/<meta property="og:image" content="([^"]+)"/i);
    const plIds = [...new Set([...html.matchAll(/spotify\.com\/playlist\/([a-zA-Z0-9]+)/g)].map((m) => m[1]))].slice(0, 8);
    const playlists: PlatformPlaylistDTO[] = [];
    const tracks: StreamTrackDTO[] = [];
    for (const plId of plIds.slice(0, 3)) {
      try {
        const sub = await scrapeSpotifyPublicUrl(`https://open.spotify.com/playlist/${plId}`);
        playlists.push(...sub.playlists);
        tracks.push(...sub.tracks);
      } catch {}
    }
    if (!playlists.length && !titleMatch) {
      throw new Error('Could not read public Spotify playlists from that user profile (try pasting a direct playlist link or sign in with OAuth).');
    }
    return {
      displayName: titleMatch ? titleMatch[1].replace(/\s*\|\s*Spotify$/i, '').trim() : uid,
      avatarUrl: imgMatch ? imgMatch[1] : playlists[0]?.artworkUrl ?? null,
      playlists,
      tracks: tracks.slice(0, 35),
    };
  }

  const match = rawUrl.match(/open\.spotify\.com\/(playlist|album|artist|track)\/([a-zA-Z0-9]+)/i);
  if (!match) {
    throw new Error('Paste a valid Spotify Profile, Playlist, Album, Artist, or Track link (open.spotify.com/...).');
  }
  const kind = match[1].toLowerCase();
  const id = match[2];
  const embedRes = await fetch(`https://open.spotify.com/embed/${kind}/${id}`, {
    headers: { 'User-Agent': BROWSER_UA },
    signal: AbortSignal.timeout(8000),
  });
  if (!embedRes.ok) {
    throw new Error('Could not reach Spotify for that link (make sure the playlist is Public).');
  }
  const html = await embedRes.text();
  const nextDataMatch = html.match(/<script id="__NEXT_DATA__" type="application\/json">([\s\S]*?)<\/script>/);
  if (!nextDataMatch) {
    throw new Error('Unable to read public Spotify metadata (try linking via Spotify Access Token or Client ID).');
  }
  const nextJson = JSON.parse(nextDataMatch[1]) as {
    props?: {
      pageProps?: {
        state?: {
          data?: {
            entity?: {
              name?: string;
              title?: string;
              subtitle?: string;
              coverArt?: { sources?: Array<{ url?: string }> };
              trackList?: Array<{
                uri?: string;
                title?: string;
                subtitle?: string;
                duration?: number;
                audioPreview?: { url?: string };
              }>;
            };
          };
        };
      };
    };
  };
  const entity = nextJson.props?.pageProps?.state?.data?.entity;
  if (!entity) throw new Error('Spotify link did not contain public track metadata.');
  const title = (entity.title || entity.name || `Spotify ${kind}`).trim();
  const cover = entity.coverArt?.sources?.[0]?.url ?? null;
  const trackList = entity.trackList ?? [];
  const tracks: StreamTrackDTO[] = trackList
    .filter((t) => t.title)
    .map((t, idx) => ({
      id: `sp-${(t.uri || `${id}-${idx}`).split(':').pop()}`,
      title: t.title!,
      artist: t.subtitle || entity.subtitle || 'Spotify Artist',
      album: title,
      durationSec: t.duration ? Math.max(15, Math.round(t.duration / 1000)) : 200,
      artworkUrl: cover,
      source: 'spotify',
      audioFormat: t.audioPreview?.url ? 'Spotify Preview / Bridge' : 'Spotify Audio Bridge',
      streamUrl: t.audioPreview?.url || undefined,
    }));

  if (!tracks.length) throw new Error('No readable tracks found in that public Spotify link.');

  return {
    displayName: title,
    avatarUrl: cover,
    playlists: [
      {
        id,
        title,
        description: entity.subtitle || 'Imported from Spotify',
        artworkUrl: cover,
        trackCount: tracks.length,
        tracks,
      },
    ],
    tracks,
  };
}

async function connectSpotify(cred: StoredCredential): Promise<{
  displayName: string;
  avatarUrl: string | null;
  planBadge: string;
  playlists: PlatformPlaylistDTO[];
  likedTracks: StreamTrackDTO[];
  recommendedTracks: StreamTrackDTO[];
}> {
  if (cred.mode === 'bridge') {
    const curatedIds = [
      '37i9dQZF1DXcBWIGoYBM5M', // Today's Top Hits
      '37i9dQZF1DX4WYpdgoIcn6', // Chill Hits
      '37i9dQZF1DWWQRwui0ExPn', // lofi beats
      '37i9dQZF1DX4dyzvuaRJ0n', // mint
    ];
    const settled = await Promise.all(
      curatedIds.map((id) => scrapeSpotifyPublicUrl(`https://open.spotify.com/playlist/${id}`).catch(() => null))
    );
    const playlists: PlatformPlaylistDTO[] = [];
    const tracks: StreamTrackDTO[] = [];
    const seen = new Set<string>();

    if (cred.profileUrl) {
      try {
        const customPub = await scrapeSpotifyPublicUrl(cred.profileUrl);
        playlists.push(...customPub.playlists);
        for (const t of customPub.tracks) {
          if (seen.add(t.id)) tracks.push(t);
        }
      } catch {}
    }

    for (const res of settled) {
      if (!res) continue;
      for (const pl of res.playlists) {
        if (!playlists.some((p) => p.id === pl.id)) playlists.push(pl);
      }
      for (const t of res.tracks) {
        if (seen.add(t.id) && tracks.length < 40) tracks.push(t);
      }
    }

    if (!playlists.length) {
      throw new Error('Spotify Bridge is temporarily unreachable. Try pasting a specific Spotify playlist link.');
    }

    return {
      displayName: 'Spotify Hi-Fi Bridge',
      avatarUrl: playlists[0]?.artworkUrl ?? null,
      planBadge: 'SPOTIFY BRIDGE LIVE',
      playlists,
      likedTracks: tracks,
      recommendedTracks: playlists[0]?.tracks?.slice(0, 18) ?? tracks.slice(0, 18),
    };
  }

  if (cred.mode === 'profile_url' && cred.profileUrl) {
    const pub = await scrapeSpotifyPublicUrl(cred.profileUrl);
    return {
      displayName: pub.displayName,
      avatarUrl: pub.avatarUrl,
      planBadge: 'Public Playlist Bridge',
      playlists: pub.playlists,
      likedTracks: pub.tracks,
      recommendedTracks: pub.tracks.slice(0, 16),
    };
  }

  let token = (cred.accessToken || '').trim().replace(/^Bearer\s+/i, '');
  let planBadge = 'Spotify Linked';
  let displayName = 'Spotify Account';
  let avatarUrl: string | null = null;
  const playlists: PlatformPlaylistDTO[] = [];
  let likedTracks: StreamTrackDTO[] = [];

  if (!token && cred.clientId && cred.oauthCode && cred.codeVerifier && cred.redirectUri) {
    const tokenParams = new URLSearchParams({
      client_id: cred.clientId.trim(),
      grant_type: 'authorization_code',
      code: cred.oauthCode.trim(),
      redirect_uri: cred.redirectUri.trim(),
      code_verifier: cred.codeVerifier.trim(),
    });
    if (cred.clientSecret) {
      tokenParams.set('client_secret', cred.clientSecret.trim());
    }
    const pkceRes = await fetch('https://accounts.spotify.com/api/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: tokenParams.toString(),
      signal: AbortSignal.timeout(8000),
    });
    if (!pkceRes.ok) {
      const errText = await pkceRes.text().catch(() => '');
      throw new Error(
        `Spotify OAuth code exchange failed (${pkceRes.status}). ${
          errText.includes('redirect_uri') ? `Ensure Redirect URI matches ${cred.redirectUri.trim()}` : ''
        }`.trim()
      );
    }
    const pd = (await pkceRes.json()) as { access_token?: string; refresh_token?: string; expires_in?: number };
    if (!pd.access_token) throw new Error('Spotify did not return an access token.');
    token = pd.access_token;
    cred.accessToken = token;
    if (pd.refresh_token) cred.refreshToken = pd.refresh_token;
    if (pd.expires_in) cred.expiresAt = Date.now() + Math.max(60, pd.expires_in - 60) * 1000;
    delete cred.oauthCode;
    delete cred.codeVerifier;
    planBadge = 'Spotify OAuth';
  } else if (cred.refreshToken && cred.clientId && (!token || (cred.expiresAt && Date.now() >= cred.expiresAt))) {
    const refRes = await fetch('https://accounts.spotify.com/api/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        grant_type: 'refresh_token',
        refresh_token: cred.refreshToken,
        client_id: cred.clientId.trim(),
      }).toString(),
      signal: AbortSignal.timeout(7000),
    }).catch(() => null);
    if (refRes?.ok) {
      const rd = (await refRes.json()) as { access_token?: string; refresh_token?: string; expires_in?: number };
      if (rd.access_token) {
        token = rd.access_token;
        cred.accessToken = rd.access_token;
        if (rd.refresh_token) cred.refreshToken = rd.refresh_token;
        if (rd.expires_in) cred.expiresAt = Date.now() + Math.max(60, rd.expires_in - 60) * 1000;
      }
    }
  } else if (!token && cred.clientId && cred.clientSecret) {
    token = await fetchSpotifyTokenFromClientCreds(cred.clientId, cred.clientSecret);
    cred.accessToken = token;
    cred.expiresAt = Date.now() + 55 * 60 * 1000;
    planBadge = 'Spotify App Bridge';
  }
  if (!token) {
    throw new Error('Provide Spotify Client ID (for Login Redirect), Client ID + Secret, Access Token, or use Spotify Bridge.');
  }

  const spHeaders = { Authorization: `Bearer ${token}` };
  const meRes = await fetch('https://api.spotify.com/v1/me', { headers: spHeaders, signal: AbortSignal.timeout(7000) }).catch(() => null);
  if (meRes?.ok) {
    const me = (await meRes.json()) as {
      display_name?: string;
      product?: string;
      images?: Array<{ url?: string }>;
    };
    displayName = me.display_name || 'Spotify User';
    avatarUrl = me.images?.[0]?.url ?? null;
    if (me.product) planBadge = `Spotify ${me.product.toUpperCase()}`;

    const [plRes, likesRes, topRes] = await Promise.all([
      fetch('https://api.spotify.com/v1/me/playlists?limit=25', { headers: spHeaders }).catch(() => null),
      fetch('https://api.spotify.com/v1/me/tracks?limit=30', { headers: spHeaders }).catch(() => null),
      fetch('https://api.spotify.com/v1/me/top/tracks?limit=16', { headers: spHeaders }).catch(() => null),
    ]);
    const topTracks = topRes?.ok
      ? (((await topRes.json()) as { items?: unknown[] }).items ?? []).map(mapSpotifyTrackObj).filter((t): t is StreamTrackDTO => Boolean(t))
      : [];
    if (plRes?.ok) {
      const pd = (await plRes.json()) as {
        items?: Array<{
          id?: string;
          name?: string;
          description?: string;
          images?: Array<{ url?: string }>;
          tracks?: { total?: number };
        }>;
      };
      for (const item of pd.items ?? []) {
        if (!item.id || !item.name) continue;
        playlists.push({
          id: item.id,
          title: item.name,
          description: item.description || 'Spotify Playlist',
          artworkUrl: item.images?.[0]?.url ?? null,
          trackCount: item.tracks?.total ?? 0,
          tracks: [],
        });
      }
      for (const pl of playlists.slice(0, 2)) {
        const ptRes = await fetch(`https://api.spotify.com/v1/playlists/${encodeURIComponent(pl.id)}/tracks?limit=30`, {
          headers: spHeaders,
        }).catch(() => null);
        if (ptRes?.ok) {
          const pt = (await ptRes.json()) as { items?: unknown[] };
          pl.tracks = (pt.items ?? []).map(mapSpotifyTrackObj).filter((t): t is StreamTrackDTO => Boolean(t));
        }
      }
    }
    if (likesRes?.ok) {
      const ld = (await likesRes.json()) as { items?: unknown[] };
      likedTracks = (ld.items ?? []).map(mapSpotifyTrackObj).filter((t): t is StreamTrackDTO => Boolean(t));
    }
    return {
      displayName,
      avatarUrl: avatarUrl || likedTracks[0]?.artworkUrl || playlists[0]?.artworkUrl || null,
      planBadge,
      playlists,
      likedTracks,
      recommendedTracks: topTracks.length ? topTracks : (playlists[0]?.tracks?.length ? playlists[0].tracks.slice(0, 16) : likedTracks.slice(0, 16)),
    };
  } else {
    // Client-credentials token: verify via public Spotify browse/search API
    const searchRes = await fetch('https://api.spotify.com/v1/search?q=electronic%20chill&type=track&limit=18', {
      headers: spHeaders,
      signal: AbortSignal.timeout(7000),
    });
    if (!searchRes.ok) throw new Error('Spotify token rejected or expired. Generate a fresh token or use a Public Playlist link.');
    const sd = (await searchRes.json()) as { tracks?: { items?: unknown[] } };
    likedTracks = (sd.tracks?.items ?? []).map(mapSpotifyTrackObj).filter((t): t is StreamTrackDTO => Boolean(t));
    displayName = 'Spotify Catalog Bridge';
    if (cred.profileUrl) {
      try {
        const pub = await scrapeSpotifyPublicUrl(cred.profileUrl);
        playlists.push(...pub.playlists);
      } catch {}
    }
  }

  return {
    displayName,
    avatarUrl: avatarUrl || likedTracks[0]?.artworkUrl || playlists[0]?.artworkUrl || null,
    planBadge,
    playlists,
    likedTracks,
    recommendedTracks: playlists[0]?.tracks?.length ? playlists[0].tracks.slice(0, 16) : likedTracks.slice(0, 16),
  };
}

function rowToHub(row: ConnectionRow): PlatformHubResponse {
  const cred = safeJsonParse<StoredCredential | null>(row.credential_json, null);
  const playlists = safeJsonParse<PlatformPlaylistDTO[]>(row.playlists_json, []);
  const likedTracks = safeJsonParse<StreamTrackDTO[]>(row.liked_tracks_json, []);
  let recommendedTracks = safeJsonParse<StreamTrackDTO[]>(row.recommended_tracks_json, []);
  if (!recommendedTracks.length) {
    recommendedTracks = playlists.find((p) => p.tracks?.length)?.tracks.slice(0, 18) ?? likedTracks.slice(0, 18);
  }
  return {
    platform: row.platform,
    isConnected: Number(row.is_connected) === 1,
    displayName: row.display_name,
    avatarUrl: row.avatar_url,
    planBadge: row.plan_badge,
    authMode: cred?.mode ?? null,
    playlists,
    likedTracks,
    recommendedTracks,
    updatedAt: row.updated_at,
  };
}

function sanitizeAppRedirectUrl(raw?: string | null): string {
  const fallback = 'https://muxis.pages.dev/app/';
  if (!raw || typeof raw !== 'string') return fallback;
  try {
    const u = new URL(raw.trim());
    if (
      u.origin === 'https://muxis.pages.dev' ||
      u.hostname.endsWith('.muxis.pages.dev') ||
      u.hostname === 'localhost' ||
      u.hostname === '127.0.0.1'
    ) {
      return `${u.origin}${u.pathname}`;
    }
  } catch {}
  return fallback;
}

function normalizeSyncedTrack(raw: unknown, defaultSource: StreamingPlatform = 'spotify'): StreamTrackDTO | null {
  if (!raw || typeof raw !== 'object') return null;
  const r = raw as Record<string, unknown>;
  const id = String(r.id ?? '').trim();
  const title = String(r.title ?? '').trim();
  if (!id || !title) return null;
  const srcRaw = String(r.source ?? '').trim().toLowerCase();
  const source: StreamTrackDTO['source'] =
    srcRaw === 'youtube' || srcRaw === 'spotify' || srcRaw === 'soundcloud' || srcRaw === 'audius' || srcRaw === 'publicdomain'
      ? (srcRaw === 'publicdomain' ? 'publicDomain' : srcRaw)
      : id.startsWith('yt-')
        ? 'youtube'
        : id.startsWith('sc-')
          ? 'soundcloud'
          : id.startsWith('aud-')
            ? 'audius'
            : defaultSource;
  const fallbackName = source === 'soundcloud' ? 'SoundCloud' : source === 'youtube' ? 'YouTube Music' : 'Spotify';
  return {
    id,
    title,
    artist: String(r.artist ?? `${fallbackName} Artist`).trim() || `${fallbackName} Artist`,
    album: String(r.album ?? fallbackName).trim() || fallbackName,
    durationSec: Math.max(0, Number(r.durationSec ?? 0) || 0),
    artworkUrl: typeof r.artworkUrl === 'string' && r.artworkUrl.startsWith('http') ? r.artworkUrl : null,
    source,
    audioFormat: String(
      r.audioFormat ??
        (source === 'soundcloud'
          ? 'SoundCloud HQ'
          : source === 'youtube'
            ? 'AAC Audio'
            : 'Spotify Hi-Fi Bridge (320kbps)')
    ),
  };
}

function normalizeSyncedPlaylist(raw: unknown, defaultSource: StreamingPlatform = 'spotify'): PlatformPlaylistDTO | null {
  if (!raw || typeof raw !== 'object') return null;
  const r = raw as Record<string, unknown>;
  const id = String(r.id ?? '').trim();
  const title = String(r.title ?? '').trim();
  if (!id || !title) return null;
  const tracks = Array.isArray(r.tracks)
    ? r.tracks.slice(0, 40).map((t) => normalizeSyncedTrack(t, defaultSource)).filter((t): t is StreamTrackDTO => Boolean(t))
    : [];
  const label = defaultSource === 'soundcloud' ? 'SoundCloud Set' : defaultSource === 'youtube' ? 'YouTube Playlist' : 'Spotify Playlist';
  return {
    id,
    title,
    description: String(r.description ?? label),
    artworkUrl: typeof r.artworkUrl === 'string' && r.artworkUrl.startsWith('http') ? r.artworkUrl : null,
    trackCount: Math.max(tracks.length, Number(r.trackCount ?? 0) || 0),
    tracks,
  };
}

async function upsertPlatformConnectionRow(
  db: D1Database,
  userId: string,
  platform: StreamingPlatform,
  cred: StoredCredential,
  result: {
    displayName: string;
    avatarUrl: string | null;
    planBadge: string;
    playlists: PlatformPlaylistDTO[];
    likedTracks: StreamTrackDTO[];
    recommendedTracks: StreamTrackDTO[];
  }
): Promise<PlatformHubResponse> {
  const now = new Date().toISOString();
  await db
    .prepare(
      `INSERT INTO streaming_connections
         (id, user_id, platform, is_connected, display_name, avatar_url, plan_badge, credential_json, playlists_json, liked_tracks_json, recommended_tracks_json, updated_at)
       VALUES (?, ?, ?, 1, ?, ?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT(user_id, platform) DO UPDATE SET
         is_connected = 1,
         display_name = excluded.display_name,
         avatar_url = excluded.avatar_url,
         plan_badge = excluded.plan_badge,
         credential_json = excluded.credential_json,
         playlists_json = excluded.playlists_json,
         liked_tracks_json = excluded.liked_tracks_json,
         recommended_tracks_json = excluded.recommended_tracks_json,
         updated_at = excluded.updated_at`
    )
    .bind(
      crypto.randomUUID(),
      userId,
      platform,
      result.displayName,
      result.avatarUrl,
      result.planBadge,
      JSON.stringify(cred),
      JSON.stringify(result.playlists),
      JSON.stringify(result.likedTracks),
      JSON.stringify(result.recommendedTracks ?? []),
      now
    )
    .run();

  const saved = await db
    .prepare('SELECT * FROM streaming_connections WHERE user_id = ? AND platform = ?')
    .bind(userId, platform)
    .first<ConnectionRow>();

  const hub = saved ? rowToHub(saved) : emptyHub(platform);
  return { ...hub, recommendedTracks: result.recommendedTracks };
}

async function upsertSpotifyConnectionRow(
  db: D1Database,
  userId: string,
  cred: StoredCredential,
  result: {
    displayName: string;
    avatarUrl: string | null;
    planBadge: string;
    playlists: PlatformPlaylistDTO[];
    likedTracks: StreamTrackDTO[];
    recommendedTracks: StreamTrackDTO[];
  }
): Promise<PlatformHubResponse> {
  return upsertPlatformConnectionRow(db, userId, 'spotify', cred, result);
}

export async function handlePlatformLinksRoute(
  request: Request,
  env: CloudEnv,
  json: (data: unknown, status?: number) => Response,
  err: (msg: string, status?: number) => Response
): Promise<Response | null> {
  const url = new URL(request.url);
  const path = url.pathname;

  if (!path.startsWith('/api/stream/links') && !path.startsWith('/api/auth/spotify/')) {
    return null;
  }

  const db = env.DB;
  const jwtSecret = env.MUXIS_JWT_SECRET;
  if (!db || !jwtSecret) {
    return err('Cloudflare D1 database or JWT secret not configured.', 503);
  }

  // 0. Public GET Spotify OAuth Callback (Spotify redirects popup or tab here directly)
  if (path === '/api/auth/spotify/callback' && request.method === 'GET') {
    const state = (url.searchParams.get('state') ?? '').trim();
    const code = (url.searchParams.get('code') ?? '').trim();
    const oauthErr = (url.searchParams.get('error') ?? '').trim();

    if (!state) {
      return htmlPage('MUXIS Spotify Error', 'Missing OAuth State', 'Return to MUXIS PWA and tap Sign In with Spotify again.', '#EF4444');
    }

    const row = await db
      .prepare('SELECT * FROM oauth_states WHERE state = ?')
      .bind(state)
      .first<{
        state: string;
        code_verifier: string;
        app_redirect: string | null;
        status: string;
        expires_at: string;
      }>();

    if (!row || row.status !== 'pending' || new Date(row.expires_at).getTime() < Date.now()) {
      return htmlPage('MUXIS Spotify Expired', 'Session Timed Out', 'This Spotify login session expired. Return to MUXIS PWA and try again.', '#EF4444');
    }

    const meta = safeJsonParse<{ userId?: string; clientId?: string; appRedirect?: string }>(row.app_redirect, {});
    const safeReturnBase = sanitizeAppRedirectUrl(meta.appRedirect);
    const makeReturnScript = (statusVal: string) => {
      const returnUrl = `${safeReturnBase}?sp_oauth=${encodeURIComponent(statusVal)}&state=${encodeURIComponent(state)}`;
      return `<script>(function(){
        var payload = { type: 'muxis_spotify_oauth', status: ${JSON.stringify(statusVal)}, state: ${JSON.stringify(state)} };
        try { if (window.opener && !window.opener.closed) window.opener.postMessage(payload, '*'); } catch (_) {}
        if (window.opener) {
          setTimeout(function(){ try { window.close(); } catch (_) {} }, 550);
        } else {
          setTimeout(function(){ window.location.replace(${JSON.stringify(returnUrl)}); }, 550);
        }
      })();</script>`;
    };

    if (oauthErr || !code || !meta.userId || !meta.clientId) {
      await db
        .prepare(`UPDATE oauth_states SET status = 'error', error_message = ? WHERE state = ?`)
        .bind(oauthErr || 'Spotify login was cancelled.', state)
        .run();
      return htmlPage(
        'Spotify Sign-In Cancelled',
        'Sign-In Cancelled',
        'Spotify authorization was not completed. Returning to MUXIS PWA...',
        '#EF4444',
        makeReturnScript('error')
      );
    }

    try {
      const callbackUrl = `${url.origin}/api/auth/spotify/callback`;
      const serverClientSecret =
        env.SPOTIFY_CLIENT_ID && env.SPOTIFY_CLIENT_SECRET && meta.clientId === env.SPOTIFY_CLIENT_ID
          ? env.SPOTIFY_CLIENT_SECRET
          : undefined;

      const cred: StoredCredential = {
        mode: 'oauth_pkce',
        clientId: meta.clientId,
        ...(serverClientSecret ? { clientSecret: serverClientSecret } : {}),
        oauthCode: code,
        codeVerifier: row.code_verifier,
        redirectUri: callbackUrl,
      };
      const result = await connectSpotify(cred);
      const hub = await upsertSpotifyConnectionRow(db, meta.userId, cred, result);

      await db
        .prepare(`UPDATE oauth_states SET status = 'complete', result_user_json = ? WHERE state = ?`)
        .bind(JSON.stringify(hub), state)
        .run();

      return htmlPage(
        'Spotify Connected — MUXIS',
        'Signed In with Spotify!',
        `Connected <strong>${(hub.displayName || 'Spotify Account').replace(/</g, '&lt;')}</strong> with ${hub.playlists.length} playlists and ${hub.likedTracks.length} tracks. Returning to MUXIS...`,
        '#1DB954',
        makeReturnScript('complete')
      );
    } catch (e: unknown) {
      const errMsg = e instanceof Error ? e.message : 'Spotify token exchange failed.';
      await db
        .prepare(`UPDATE oauth_states SET status = 'error', error_message = ? WHERE state = ?`)
        .bind(errMsg, state)
        .run();
      return htmlPage(
        'Spotify Sign-In Failed',
        'Could Not Connect Spotify',
        errMsg.replace(/</g, '&lt;'),
        '#EF4444',
        makeReturnScript('error')
      );
    }
  }

  const authHeader = request.headers.get('Authorization') ?? '';
  const bearer = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : '';
  const payload = bearer ? await verifyJwt(bearer, jwtSecret) : null;
  const userId = typeof payload?.sub === 'string' ? payload.sub : null;
  if (!userId) {
    return err('Sign in to MUXIS Cloud before linking streaming platforms.', 401);
  }

  if ((request.headers.get('X-Muxis-Client') ?? '').toLowerCase() === 'pwa') {
    const needApproval = await isApprovalRequired(db);
    if (needApproval) {
      const userRow = await db.prepare('SELECT * FROM users WHERE id = ?').bind(userId).first<UserRow>();
      if (!userRow) return err('User account not found.', 404);
      const s = serializeUser(userRow, env);
      if (!s.is_admin && s.pwa_approval_status !== 'approved') {
        return json({ error: 'Your PWA account is awaiting admin approval.', code: 'PWA_APPROVAL_REQUIRED' }, 403);
      }
    }
  }

  // 0b. POST Start Spotify Popup/Redirect OAuth Session
  if (path === '/api/auth/spotify/start' && request.method === 'POST') {
    let body: { clientId?: string; poll_secret?: string; app_redirect?: string };
    try {
      body = await request.json();
    } catch {
      return err('Invalid JSON request body.', 400);
    }
    const pollSecret = (body.poll_secret ?? '').trim();
    if (pollSecret.length < 16) return err('Missing poll_secret.', 400);

    const flagsRes = await db
      .prepare(`SELECT value FROM app_config_flags WHERE key = 'spotify_client_id'`)
      .first<{ value: string }>();
    const clientId = (body.clientId ?? '').trim() || (flagsRes?.value ?? '').trim() || (env.SPOTIFY_CLIENT_ID ?? '').trim();
    if (!clientId) {
      return err(
        'Spotify Client ID is not configured yet. Paste it once in Admin (/admin/) or in Spotify Sign-In settings.',
        400
      );
    }

    const enc = new TextEncoder();
    const state = `sp_oauth_${base64UrlEncode(crypto.getRandomValues(new Uint8Array(18)))}`;
    const codeVerifier = base64UrlEncode(crypto.getRandomValues(new Uint8Array(48)));
    const challengeDigest = await crypto.subtle.digest('SHA-256', enc.encode(codeVerifier));
    const codeChallenge = base64UrlEncode(new Uint8Array(challengeDigest));
    const pollSecretHash = await sha256Hex(pollSecret);
    const safeAppRedirect = sanitizeAppRedirectUrl(body.app_redirect);
    const now = new Date();
    const expires = new Date(now.getTime() + 10 * 60 * 1000).toISOString();

    await db
      .prepare(
        `INSERT INTO oauth_states (state, poll_secret_hash, code_verifier, app_redirect, status, expires_at, created_at)
         VALUES (?, ?, ?, ?, 'pending', ?, ?)`
      )
      .bind(
        state,
        pollSecretHash,
        codeVerifier,
        JSON.stringify({ userId, clientId, appRedirect: safeAppRedirect }),
        expires,
        now.toISOString()
      )
      .run();

    const callbackUrl = `${url.origin}/api/auth/spotify/callback`;
    const authUrl = new URL('https://accounts.spotify.com/authorize');
    authUrl.searchParams.set('client_id', clientId);
    authUrl.searchParams.set('response_type', 'code');
    authUrl.searchParams.set('redirect_uri', callbackUrl);
    authUrl.searchParams.set('code_challenge_method', 'S256');
    authUrl.searchParams.set('code_challenge', codeChallenge);
    authUrl.searchParams.set('state', state);
    authUrl.searchParams.set('show_dialog', 'true');
    authUrl.searchParams.set(
      'scope',
      'user-read-private user-read-email playlist-read-private playlist-read-collaborative user-library-read user-top-read'
    );

    return json({ auth_url: authUrl.toString(), state, callback_url: callbackUrl }, 200);
  }

  // 0c. POST Poll Spotify Popup/Redirect OAuth Session Completion
  if (path === '/api/auth/spotify/poll' && request.method === 'POST') {
    let body: { state?: string; poll_secret?: string };
    try {
      body = await request.json();
    } catch {
      return err('Invalid JSON request body.', 400);
    }
    const state = (body.state ?? '').trim();
    const pollSecret = (body.poll_secret ?? '').trim();
    if (!state || pollSecret.length < 16) return err('Missing state or poll_secret.', 400);

    const row = await db
      .prepare('SELECT * FROM oauth_states WHERE state = ?')
      .bind(state)
      .first<{
        poll_secret_hash: string;
        app_redirect: string | null;
        status: string;
        result_user_json: string | null;
        error_message: string | null;
        expires_at: string;
      }>();

    if (!row) return err('Invalid or already claimed OAuth state.', 404);
    const meta = safeJsonParse<{ userId?: string }>(row.app_redirect, {});
    if (meta.userId && meta.userId !== userId) return err('OAuth ticket belongs to a different user.', 403);

    const enc = new TextEncoder();
    const providedHash = await sha256Hex(pollSecret);
    if (!constantTimeEqual(enc.encode(providedHash), enc.encode(row.poll_secret_hash))) {
      return err('Unauthorized OAuth poll secret.', 403);
    }

    if (row.status === 'pending') {
      if (new Date(row.expires_at).getTime() < Date.now()) {
        await db.prepare('DELETE FROM oauth_states WHERE state = ?').bind(state).run();
        return json({ status: 'expired' }, 200);
      }
      return json({ status: 'pending' }, 200);
    }

    await db.prepare('DELETE FROM oauth_states WHERE state = ?').bind(state).run();
    if (row.status === 'error') {
      return json({ status: 'error', error: row.error_message ?? 'Spotify login failed.' }, 200);
    }

    const connection = row.result_user_json ? safeJsonParse<PlatformHubResponse | null>(row.result_user_json, null) : null;
    return json({ status: 'complete', connection }, 200);
  }

  // 1a. GET public/admin-configured OAuth Client IDs (non-secret PKCE IDs)
  if (path === '/api/stream/links/oauth-config' && request.method === 'GET') {
    const flagsRes = await db
      .prepare(`SELECT key, value FROM app_config_flags WHERE key IN ('spotify_client_id', 'soundcloud_client_id')`)
      .all<{ key: string; value: string }>();
    const map: Record<string, string> = {};
    for (const r of flagsRes.results ?? []) map[r.key] = r.value;
    return json(
      {
        spotifyClientId: map.spotify_client_id || env.SPOTIFY_CLIENT_ID || '',
        soundcloudClientId: map.soundcloud_client_id || '',
      },
      200
    );
  }

  // 1b. GET all connected streaming platforms for the signed-in user
  if (path === '/api/stream/links' && request.method === 'GET') {
    const rows = await db
      .prepare('SELECT * FROM streaming_connections WHERE user_id = ? AND is_connected = 1')
      .bind(userId)
      .all<ConnectionRow>();

    const out: Record<StreamingPlatform, PlatformHubResponse> = {
      youtube: emptyHub('youtube'),
      spotify: emptyHub('spotify'),
      soundcloud: emptyHub('soundcloud'),
    };
    for (const r of rows.results ?? []) {
      out[r.platform] = rowToHub(r);
    }
    return json({ links: out }, 200);
  }

  // 2. POST connect or update a streaming platform & persist synced data into D1
  if (path === '/api/stream/links/connect' && request.method === 'POST') {
    let body: {
      platform?: StreamingPlatform;
      mode?: string;
      profileUrl?: string;
      cookie?: string;
      sapisid?: string;
      accessToken?: string;
      clientId?: string;
      clientSecret?: string;
      oauthCode?: string;
      codeVerifier?: string;
      redirectUri?: string;
      displayName?: string;
      avatarUrl?: string | null;
      planBadge?: string;
      playlists?: unknown[];
      likedTracks?: unknown[];
      recommendedTracks?: unknown[];
    };
    try {
      body = await request.json();
    } catch {
      return err('Invalid JSON connection payload.', 400);
    }

    const platform = body.platform;
    if (platform !== 'youtube' && platform !== 'spotify' && platform !== 'soundcloud') {
      return err('Unsupported platform. Expected youtube, spotify, or soundcloud.', 400);
    }

    const cred: StoredCredential = {
      mode: body.mode || 'profile_url',
      profileUrl: body.profileUrl?.trim(),
      cookie: body.cookie?.trim(),
      sapisid: body.sapisid?.trim(),
      accessToken: body.accessToken?.trim(),
      clientId: body.clientId?.trim(),
      clientSecret: body.clientSecret?.trim(),
      oauthCode: body.oauthCode?.trim(),
      codeVerifier: body.codeVerifier?.trim(),
      redirectUri: body.redirectUri?.trim(),
    };

    try {
      if (cred.mode === 'desktop_sync') {
        const playlists = Array.isArray(body.playlists)
          ? body.playlists.slice(0, 50).map((p) => normalizeSyncedPlaylist(p, platform)).filter((p): p is PlatformPlaylistDTO => Boolean(p))
          : [];
        const likedTracks = Array.isArray(body.likedTracks)
          ? body.likedTracks.slice(0, 60).map((t) => normalizeSyncedTrack(t, platform)).filter((t): t is StreamTrackDTO => Boolean(t))
          : [];
        const recommendedTracks = Array.isArray(body.recommendedTracks)
          ? body.recommendedTracks.slice(0, 30).map((t) => normalizeSyncedTrack(t, platform)).filter((t): t is StreamTrackDTO => Boolean(t))
          : [];
        const defaultName =
          platform === 'spotify' ? 'Spotify Account' : (platform === 'soundcloud' ? 'SoundCloud Account' : 'YouTube Music Account');
        let resolvedRecs = recommendedTracks.length
          ? recommendedTracks
          : playlists.find((p) => p.tracks?.length)?.tracks.slice(0, 18) ?? likedTracks.slice(0, 18);
        if (!resolvedRecs.length && platform === 'soundcloud') {
          const cid = await getSoundCloudClientId().catch(() => null);
          if (cid) resolvedRecs = await fetchScCharts(cid).catch(() => []);
        } else if (!resolvedRecs.length && platform === 'youtube') {
          const ytMix = await fetchYtEdgeMixes({
            'Content-Type': 'application/json',
            Origin: YT_MUSIC_ORIGIN,
            Referer: `${YT_MUSIC_ORIGIN}/`,
            'User-Agent': BROWSER_UA,
          }).catch(() => ({ playlists: [], tracks: [] }));
          resolvedRecs = ytMix.tracks.slice(0, 18);
        }
        const syncedResult = {
          displayName: (body.displayName ?? '').trim() || defaultName,
          avatarUrl: typeof body.avatarUrl === 'string' && body.avatarUrl.startsWith('http') && !body.avatarUrl.toLowerCase().includes('default_avatar')
            ? body.avatarUrl
            : null,
          planBadge: (body.planBadge ?? '').trim() || `${platform.toUpperCase()} SYNCED`,
          playlists,
          likedTracks,
          recommendedTracks: resolvedRecs,
        };
        const savedHub = await upsertPlatformConnectionRow(db, userId, platform, cred, syncedResult);
        return json({ ok: true, connection: savedHub }, 200);
      }

      const result =
        platform === 'soundcloud'
          ? await connectSoundCloud(cred)
          : platform === 'youtube'
            ? await connectYouTubeMusic(cred)
            : await connectSpotify(cred);

      const now = new Date().toISOString();
      await db
        .prepare(
          `INSERT INTO streaming_connections
             (id, user_id, platform, is_connected, display_name, avatar_url, plan_badge, credential_json, playlists_json, liked_tracks_json, recommended_tracks_json, updated_at)
           VALUES (?, ?, ?, 1, ?, ?, ?, ?, ?, ?, ?, ?)
           ON CONFLICT(user_id, platform) DO UPDATE SET
             is_connected = 1,
             display_name = excluded.display_name,
             avatar_url = excluded.avatar_url,
             plan_badge = excluded.plan_badge,
             credential_json = excluded.credential_json,
             playlists_json = excluded.playlists_json,
             liked_tracks_json = excluded.liked_tracks_json,
             recommended_tracks_json = excluded.recommended_tracks_json,
             updated_at = excluded.updated_at`
        )
        .bind(
          crypto.randomUUID(),
          userId,
          platform,
          result.displayName,
          result.avatarUrl,
          result.planBadge,
          JSON.stringify(cred),
          JSON.stringify(result.playlists),
          JSON.stringify(result.likedTracks),
          JSON.stringify(result.recommendedTracks ?? []),
          now
        )
        .run();

      const saved = await db
        .prepare('SELECT * FROM streaming_connections WHERE user_id = ? AND platform = ?')
        .bind(userId, platform)
        .first<ConnectionRow>();

      const hub = saved ? rowToHub(saved) : emptyHub(platform);
      return json(
        { ok: true, connection: { ...hub, recommendedTracks: result.recommendedTracks } },
        200
      );
    } catch (e: unknown) {
      const msg = e instanceof Error ? e.message : `Failed to connect ${platform}.`;
      return err(msg, 400);
    }
  }

  // 3. POST re-sync an already-connected platform using its stored D1 credentials
  if (path === '/api/stream/links/sync' && request.method === 'POST') {
    let body: { platform?: StreamingPlatform };
    try {
      body = await request.json();
    } catch {
      return err('Invalid JSON payload.', 400);
    }
    const platform = body.platform;
    if (platform !== 'youtube' && platform !== 'spotify' && platform !== 'soundcloud') {
      return err('Invalid platform.', 400);
    }
    const row = await db
      .prepare('SELECT * FROM streaming_connections WHERE user_id = ? AND platform = ? AND is_connected = 1')
      .bind(userId, platform)
      .first<ConnectionRow>();
    if (!row) return err(`${platform} is not connected yet.`, 404);
    const cred = safeJsonParse<StoredCredential | null>(row.credential_json, null);
    if (!cred) return err(`Missing stored credentials for ${platform}. Please reconnect.`, 400);

    try {
      let result: {
        displayName: string;
        avatarUrl: string | null;
        planBadge: string;
        playlists: PlatformPlaylistDTO[];
        likedTracks: StreamTrackDTO[];
        recommendedTracks: StreamTrackDTO[];
      };

      if (cred.mode === 'desktop_sync') {
        const existingPls = safeJsonParse<PlatformPlaylistDTO[]>(row.playlists_json, []);
        const existingLiked = safeJsonParse<StreamTrackDTO[]>(row.liked_tracks_json, []);
        let liveRecs = safeJsonParse<StreamTrackDTO[]>(row.recommended_tracks_json, []);
        let mergedPls = existingPls;
        let mergedLiked = existingLiked;

        if (platform === 'soundcloud') {
          if (cred.accessToken) {
            const live = await connectSoundCloud({ mode: 'oauth_token', accessToken: cred.accessToken }).catch(() => null);
            if (live) {
              if (live.playlists.length) mergedPls = live.playlists;
              if (live.likedTracks.length) mergedLiked = live.likedTracks;
              if (live.recommendedTracks.length) liveRecs = live.recommendedTracks;
            }
          }
          if (!liveRecs.length) {
            const cid = await getSoundCloudClientId().catch(() => null);
            if (cid) liveRecs = await fetchScCharts(cid).catch(() => []);
          }
        } else if (platform === 'youtube') {
          const ytMix = await fetchYtEdgeMixes({
            'Content-Type': 'application/json',
            Origin: YT_MUSIC_ORIGIN,
            Referer: `${YT_MUSIC_ORIGIN}/`,
            'User-Agent': BROWSER_UA,
          }).catch(() => ({ playlists: [], tracks: [] }));
          if (ytMix.tracks.length) liveRecs = ytMix.tracks.slice(0, 18);
          if (!mergedPls.length && ytMix.playlists.length) mergedPls = ytMix.playlists;
        } else if (platform === 'spotify' && cred.accessToken) {
          const live = await connectSpotify({ ...cred, mode: 'oauth_token' }).catch(() => null);
          if (live) {
            if (live.playlists.length) mergedPls = live.playlists;
            if (live.likedTracks.length) mergedLiked = live.likedTracks;
            if (live.recommendedTracks.length) liveRecs = live.recommendedTracks;
          }
        }
        if (!liveRecs.length) {
          liveRecs = mergedPls.find((p) => p.tracks?.length)?.tracks.slice(0, 18) ?? mergedLiked.slice(0, 18);
        }
        result = {
          displayName: row.display_name || `${platform.toUpperCase()} Account`,
          avatarUrl: row.avatar_url,
          planBadge: row.plan_badge || `${platform.toUpperCase()} SYNCED`,
          playlists: mergedPls,
          likedTracks: mergedLiked,
          recommendedTracks: liveRecs,
        };
      } else {
        result =
          platform === 'soundcloud'
            ? await connectSoundCloud(cred)
            : platform === 'youtube'
              ? await connectYouTubeMusic(cred)
              : await connectSpotify(cred);
      }

      const now = new Date().toISOString();
      await db
        .prepare(
          `UPDATE streaming_connections
           SET display_name = ?, avatar_url = ?, plan_badge = ?, credential_json = ?, playlists_json = ?, liked_tracks_json = ?, recommended_tracks_json = ?, updated_at = ?
           WHERE user_id = ? AND platform = ?`
        )
        .bind(
          result.displayName,
          result.avatarUrl,
          result.planBadge,
          JSON.stringify(cred),
          JSON.stringify(result.playlists),
          JSON.stringify(result.likedTracks),
          JSON.stringify(result.recommendedTracks ?? []),
          now,
          userId,
          platform
        )
        .run();
      const fresh = await db
        .prepare('SELECT * FROM streaming_connections WHERE user_id = ? AND platform = ?')
        .bind(userId, platform)
        .first<ConnectionRow>();
      const hub = fresh ? rowToHub(fresh) : emptyHub(platform);
      return json(
        { ok: true, connection: { ...hub, recommendedTracks: result.recommendedTracks } },
        200
      );
    } catch (e: unknown) {
      return err(e instanceof Error ? e.message : `Sync failed for ${platform}.`, 400);
    }
  }

  // 4. POST disconnect a streaming platform cleanly
  if (path === '/api/stream/links/disconnect' && request.method === 'POST') {
    let body: { platform?: StreamingPlatform };
    try {
      body = await request.json();
    } catch {
      return err('Invalid JSON payload.', 400);
    }
    if (body.platform !== 'youtube' && body.platform !== 'spotify' && body.platform !== 'soundcloud') {
      return err('Invalid platform.', 400);
    }
    await db
      .prepare('DELETE FROM streaming_connections WHERE user_id = ? AND platform = ?')
      .bind(userId, body.platform)
      .run();
    return json({ ok: true, platform: body.platform }, 200);
  }

  // 5. GET live playlist tracks hydration on demand (saves back into D1 playlists_json)
  if (path === '/api/stream/links/playlist-tracks' && request.method === 'GET') {
    const platform = url.searchParams.get('platform') as StreamingPlatform | null;
    const playlistId = (url.searchParams.get('playlistId') ?? '').trim();
    if ((platform !== 'youtube' && platform !== 'spotify' && platform !== 'soundcloud') || !playlistId) {
      return err('Missing valid platform or playlistId.', 400);
    }

    const row = await db
      .prepare('SELECT * FROM streaming_connections WHERE user_id = ? AND platform = ? AND is_connected = 1')
      .bind(userId, platform)
      .first<ConnectionRow>();
    if (!row) return err(`${platform} is not connected.`, 404);

    const cred = safeJsonParse<StoredCredential | null>(row.credential_json, null);
    const playlists = safeJsonParse<PlatformPlaylistDTO[]>(row.playlists_json, []);
    const existingPl = playlists.find((p) => p.id === playlistId);
    if (existingPl && existingPl.tracks.length > 0) {
      return json({ ok: true, tracks: existingPl.tracks }, 200);
    }

    let hydrated: StreamTrackDTO[] = [];
    const playlistTitleParam = (url.searchParams.get('playlistTitle') ?? existingPl?.title ?? '').trim();
    try {
      if (platform === 'soundcloud') {
        const cid = await getSoundCloudClientId();
        if (cid) {
          const hdrs: Record<string, string> = {
            'User-Agent': BROWSER_UA,
            Origin: 'https://soundcloud.com',
            Referer: 'https://soundcloud.com/',
          };
          const cleanTok = cred?.accessToken ? cred.accessToken.trim().replace(/^(OAuth|Bearer)\s+/i, '') : '';
          const authHdrs = cleanTok ? { ...hdrs, Authorization: `OAuth ${cleanTok}` } : hdrs;
          const encId = encodeURIComponent(playlistId);
          const isSystemPl = playlistId.includes('system-playlists') || playlistId.startsWith('soundcloud:');
          let pObj: { tracks?: Array<Record<string, unknown>> } | null = null;

          if (isSystemPl) {
            const sysRes = await fetch(
              `${SC_API_V2}/system-playlists/${encId}?representation=full&client_id=${encodeURIComponent(cid)}`,
              { headers: hdrs, signal: AbortSignal.timeout(8000) }
            ).catch(() => null);
            if (sysRes?.ok) pObj = (await sysRes.json()) as { tracks?: Array<Record<string, unknown>> };
            if (!pObj && playlistId.includes(':')) {
              const slug = playlistId.split(':').pop()?.trim();
              if (slug) {
                const resUrl = `https://soundcloud.com/discover/sets/trending-by-genre:${slug}`;
                const rRes = await fetch(
                  `${SC_API_V2}/resolve?url=${encodeURIComponent(resUrl)}&client_id=${encodeURIComponent(cid)}`,
                  { headers: hdrs, signal: AbortSignal.timeout(7000) }
                ).catch(() => null);
                if (rRes?.ok) pObj = (await rRes.json()) as { tracks?: Array<Record<string, unknown>> };
              }
            }
          }

          if (!pObj) {
            const plRes = await fetch(
              `${SC_API_V2}/playlists/${encId}?representation=full&client_id=${encodeURIComponent(cid)}`,
              { headers: authHdrs, signal: AbortSignal.timeout(8000) }
            ).catch(() => null);
            if (plRes?.ok) pObj = (await plRes.json()) as { tracks?: Array<Record<string, unknown>> };
          }

          if (!pObj && !isSystemPl) {
            const sysRes = await fetch(
              `${SC_API_V2}/system-playlists/${encId}?representation=full&client_id=${encodeURIComponent(cid)}`,
              { headers: hdrs, signal: AbortSignal.timeout(8000) }
            ).catch(() => null);
            if (sysRes?.ok) pObj = (await sysRes.json()) as { tracks?: Array<Record<string, unknown>> };
          }

          if (pObj) {
            const missingIds: number[] = [];
            for (const raw of pObj.tracks ?? []) {
              const t = normalizeScTrack(raw);
              if (t) hydrated.push(t);
              else if (typeof raw.id === 'number') missingIds.push(raw.id);
            }
            if (missingIds.length) {
              for (let i = 0; i < Math.min(missingIds.length, 40); i += 40) {
                const chunk = missingIds.slice(i, i + 40);
                const trRes = await fetch(
                  `${SC_API_V2}/tracks?ids=${chunk.join(',')}&client_id=${encodeURIComponent(cid)}`,
                  { headers: authHdrs, signal: AbortSignal.timeout(7000) }
                ).catch(() => null);
                if (trRes?.ok) {
                  const arr = (await trRes.json()) as unknown[];
                  for (const item of arr) {
                    const tr = normalizeScTrack(item);
                    if (tr) hydrated.push(tr);
                  }
                }
              }
            }
          }

          if (!hydrated.length && isSystemPl && playlistTitleParam) {
            hydrated = (await searchSoundCloudTracks(`${playlistTitleParam} music`)).slice(0, 20);
          }
        }
      } else if (platform === 'spotify') {
        if (cred?.accessToken) {
          const ptRes = await fetch(
            `https://api.spotify.com/v1/playlists/${encodeURIComponent(playlistId)}/tracks?limit=40`,
            { headers: { Authorization: `Bearer ${cred.accessToken}` }, signal: AbortSignal.timeout(8000) }
          ).catch(() => null);
          if (ptRes?.ok) {
            const pt = (await ptRes.json()) as { items?: unknown[] };
            hydrated = (pt.items ?? []).map(mapSpotifyTrackObj).filter((t): t is StreamTrackDTO => Boolean(t));
          }
        }
        if (!hydrated.length) {
          const pub = await scrapeSpotifyPublicUrl(`https://open.spotify.com/playlist/${playlistId}`);
          hydrated = pub.tracks;
        }
      } else if (platform === 'youtube') {
        if (playlistId.startsWith('yt-mix-')) {
          const ytMix = await fetchYtEdgeMixes({
            'Content-Type': 'application/json',
            Origin: YT_MUSIC_ORIGIN,
            Referer: `${YT_MUSIC_ORIGIN}/`,
            'User-Agent': BROWSER_UA,
          });
          hydrated = ytMix.playlists.find((p) => p.id === playlistId)?.tracks ?? ytMix.tracks.slice(0, 15);
        } else if (cred?.mode === 'oauth_token' && cred.accessToken) {
          const gRes = await fetch(
            `https://www.googleapis.com/youtube/v3/playlistItems?part=snippet,contentDetails&playlistId=${encodeURIComponent(playlistId)}&maxResults=40`,
            { headers: { Authorization: `Bearer ${cred.accessToken}` }, signal: AbortSignal.timeout(8000) }
          ).catch(() => null);
          if (gRes?.ok) {
            const gp = (await gRes.json()) as {
              items?: Array<{
                snippet?: {
                  title?: string;
                  videoOwnerChannelTitle?: string;
                  channelTitle?: string;
                  resourceId?: { videoId?: string };
                  thumbnails?: { high?: { url?: string }; medium?: { url?: string } };
                };
              }>;
            };
            hydrated = (gp.items ?? [])
              .filter((it) => it.snippet?.resourceId?.videoId && it.snippet?.title && it.snippet.title !== 'Private video')
              .map((it) => ({
                id: `yt-${it.snippet!.resourceId!.videoId}`,
                title: it.snippet!.title!,
                artist: it.snippet!.videoOwnerChannelTitle || it.snippet!.channelTitle || 'YouTube Music',
                album: existingPl?.title || 'YouTube Playlist',
                durationSec: 210,
                artworkUrl: it.snippet!.thumbnails?.high?.url || it.snippet!.thumbnails?.medium?.url || null,
                source: 'youtube',
                audioFormat: 'YouTube Google OAuth',
              }));
          }
        }
        if (!hydrated.length) {
          const noPrefix =
            playlistId.startsWith('VL') ||
            playlistId.startsWith('UC') ||
            playlistId.startsWith('MPREb_') ||
            playlistId.startsWith('FEmusic_');
          const browseId = noPrefix ? playlistId : `VL${playlistId}`;
          const headers: Record<string, string> = {
            'Content-Type': 'application/json',
            Origin: YT_MUSIC_ORIGIN,
            Referer: `${YT_MUSIC_ORIGIN}/`,
            'User-Agent': BROWSER_UA,
          };
          if (cred?.cookie) {
            const auth = await computeSapisidAuthHeader(cred.cookie, cred.sapisid);
            if (auth) {
              headers.Cookie = cred.cookie;
              headers.Authorization = auth;
            }
          }
          const bRes = await fetch(`${YT_MUSIC_ORIGIN}/youtubei/v1/browse`, {
            method: 'POST',
            headers,
            body: JSON.stringify({ context: WEB_REMIX_CTX, browseId }),
            signal: AbortSignal.timeout(8000),
          }).catch(() => null);
          if (bRes?.ok) {
            const parsed = await bRes.json();
            const rawTracks = extractResponsiveItems(parsed);
            const fallbackTracks = rawTracks.length ? rawTracks : extractYtTwoRowTracks(parsed);
            hydrated = fallbackTracks.slice(0, 40).map((t) => ({
              ...t,
              album: t.album === 'Single' && existingPl?.title ? existingPl.title : t.album,
              artworkUrl: t.artworkUrl || existingPl?.artworkUrl || null,
            }));
          }
        }
      }
    } catch {}

    if (hydrated.length && existingPl) {
      existingPl.tracks = hydrated;
      existingPl.trackCount = Math.max(existingPl.trackCount || 0, hydrated.length);
      await db
        .prepare('UPDATE streaming_connections SET playlists_json = ?, updated_at = ? WHERE user_id = ? AND platform = ?')
        .bind(JSON.stringify(playlists), new Date().toISOString(), userId, platform)
        .run();
    }

    return json({ ok: true, tracks: hydrated }, 200);
  }

  // 6. POST append/import a playlist link into an already-connected Platform Hub
  if (path === '/api/stream/links/add-playlist' && request.method === 'POST') {
    let body: { platform?: StreamingPlatform; url?: string };
    try {
      body = await request.json();
    } catch {
      return err('Invalid JSON payload.', 400);
    }
    const platform = body.platform;
    const rawUrl = (body.url || '').trim();
    if ((platform !== 'youtube' && platform !== 'spotify' && platform !== 'soundcloud') || !rawUrl) {
      return err('Enter a valid playlist or profile URL.', 400);
    }
    const row = await db
      .prepare('SELECT * FROM streaming_connections WHERE user_id = ? AND platform = ? AND is_connected = 1')
      .bind(userId, platform)
      .first<ConnectionRow>();
    if (!row) return err(`Connect ${platform} first before importing playlists.`, 404);

    try {
      const imported =
        platform === 'spotify'
          ? await connectSpotify({ mode: 'profile_url', profileUrl: rawUrl })
          : platform === 'soundcloud'
            ? await connectSoundCloud({ mode: 'profile_url', profileUrl: rawUrl })
            : await connectYouTubeMusic({ mode: 'profile_url', profileUrl: rawUrl });

      const existing = safeJsonParse<PlatformPlaylistDTO[]>(row.playlists_json, []);
      const existingIds = new Set(existing.map((p) => p.id));
      const added = imported.playlists.filter((p) => !existingIds.has(p.id));
      const merged = [...added, ...existing];
      await db
        .prepare('UPDATE streaming_connections SET playlists_json = ?, updated_at = ? WHERE user_id = ? AND platform = ?')
        .bind(JSON.stringify(merged), new Date().toISOString(), userId, platform)
        .run();

      const fresh = await db
        .prepare('SELECT * FROM streaming_connections WHERE user_id = ? AND platform = ?')
        .bind(userId, platform)
        .first<ConnectionRow>();
      return json({ ok: true, connection: fresh ? rowToHub(fresh) : emptyHub(platform), addedCount: added.length }, 200);
    } catch (e: unknown) {
      return err(e instanceof Error ? e.message : 'Failed to import playlist URL.', 400);
    }
  }

  // 7. GET authenticated Spotify search (uses connected OAuth/App token first, falls back cleanly to Audio Bridge)
  if (path === '/api/stream/links/search' && request.method === 'GET') {
    const q = (url.searchParams.get('q') ?? '').trim();
    if (!q) return json({ tracks: [] }, 200);
    const spRow = await db
      .prepare("SELECT * FROM streaming_connections WHERE user_id = ? AND platform = 'spotify' AND is_connected = 1")
      .bind(userId)
      .first<ConnectionRow>();
    const cred = spRow ? safeJsonParse<StoredCredential | null>(spRow.credential_json, null) : null;
    if (cred && cred.accessToken) {
      let token = cred.accessToken;
      if (cred.refreshToken && cred.clientId && cred.expiresAt && Date.now() >= cred.expiresAt) {
        const refRes = await fetch('https://accounts.spotify.com/api/token', {
          method: 'POST',
          headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
          body: new URLSearchParams({
            grant_type: 'refresh_token',
            refresh_token: cred.refreshToken,
            client_id: cred.clientId.trim(),
          }).toString(),
          signal: AbortSignal.timeout(7000),
        }).catch(() => null);
        if (refRes?.ok) {
          const rd = (await refRes.json()) as { access_token?: string; refresh_token?: string; expires_in?: number };
          if (rd.access_token) {
            token = rd.access_token;
            cred.accessToken = token;
            if (rd.refresh_token) cred.refreshToken = rd.refresh_token;
            if (rd.expires_in) cred.expiresAt = Date.now() + Math.max(60, rd.expires_in - 60) * 1000;
            await db
              .prepare("UPDATE streaming_connections SET credential_json = ?, updated_at = ? WHERE user_id = ? AND platform = 'spotify'")
              .bind(JSON.stringify(cred), new Date().toISOString(), userId)
              .run();
          }
        }
      }
      const spRes = await fetch(
        `https://api.spotify.com/v1/search?q=${encodeURIComponent(q)}&type=track&limit=20`,
        { headers: { Authorization: `Bearer ${token}` }, signal: AbortSignal.timeout(7000) }
      ).catch(() => null);
      if (spRes?.ok) {
        const sd = (await spRes.json()) as { tracks?: { items?: unknown[] } };
        const spTracks = (sd.tracks?.items ?? []).map(mapSpotifyTrackObj).filter((t): t is StreamTrackDTO => Boolean(t));
        if (spTracks.length) return json({ tracks: spTracks }, 200);
      }
    }
    const [audRes, scTracks] = await Promise.all([
      fetch(`https://discoveryprovider.audius.co/v1/tracks/search?query=${encodeURIComponent(q)}&app_name=MUXIS&limit=10`, {
        signal: AbortSignal.timeout(5000),
      }).catch(() => null),
      searchSoundCloudTracks(q),
    ]);
    const tracks: StreamTrackDTO[] = [...scTracks];
    if (audRes?.ok) {
      const ad = (await audRes.json()) as {
        data?: Array<{ id?: string; title?: string; duration?: number; user?: { name?: string }; artwork?: { '480x480'?: string } }>;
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
    return json({ tracks: tracks.slice(0, 20) }, 200);
  }

  return err('Unsupported streaming link route.', 404);
}
