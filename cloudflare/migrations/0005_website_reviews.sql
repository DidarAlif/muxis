-- MUXIS Public Website Reviews (Strictly 1 review per IP, editable & resubmittable anytime)

CREATE TABLE IF NOT EXISTS website_reviews (
  id TEXT PRIMARY KEY,
  ip_hash TEXT NOT NULL UNIQUE,
  reviewer_name TEXT NOT NULL,
  reviewer_role TEXT NOT NULL DEFAULT 'Listener',
  rating INTEGER NOT NULL CHECK(rating >= 1 AND rating <= 5),
  comment TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_website_reviews_updated ON website_reviews(updated_at DESC);
