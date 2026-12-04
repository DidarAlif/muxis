-- MUXIS Public Stats, Cross-Platform Download Events & Visitor Telemetry

CREATE TABLE IF NOT EXISTS website_download_events (
  id TEXT PRIMARY KEY,
  platform TEXT NOT NULL,
  asset_key TEXT NOT NULL,
  version TEXT NOT NULL DEFAULT '',
  page_path TEXT NOT NULL DEFAULT '/',
  ip_hash TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_wde_platform ON website_download_events(platform, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_wde_asset ON website_download_events(asset_key);

CREATE TABLE IF NOT EXISTS website_visitors (
  visitor_id TEXT PRIMARY KEY,
  platform TEXT NOT NULL,
  surface TEXT NOT NULL DEFAULT 'website',
  client_version TEXT NOT NULL DEFAULT '',
  first_seen_at TEXT NOT NULL,
  last_seen_at TEXT NOT NULL,
  visits INTEGER NOT NULL DEFAULT 1
);

CREATE INDEX IF NOT EXISTS idx_wv_platform_surface ON website_visitors(platform, surface);

CREATE TABLE IF NOT EXISTS public_github_cache (
  cache_key TEXT PRIMARY KEY,
  payload_json TEXT NOT NULL,
  fetched_at TEXT NOT NULL
);
