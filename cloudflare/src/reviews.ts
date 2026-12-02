/**
 * MUXIS Public Website Reviews API (/api/reviews)
 *
 * Enforces strictly 1 review per client IP (via salted SHA-256 ip_hash UNIQUE index)
 * while allowing that IP to edit and resubmit its review at any time.
 */

import { CloudEnv, sha256Hex } from './cloud_auth';

type JsonFn = (data: unknown, status?: number, extraHeaders?: Record<string, string>) => Response;
type ErrFn = (message: string, status?: number) => Response;

interface ReviewRow {
  id: string;
  ip_hash: string;
  reviewer_name: string;
  reviewer_role: string;
  rating: number;
  comment: string;
  created_at: string;
  updated_at: string;
}

export interface PublicReviewDTO {
  id: string;
  reviewer_name: string;
  reviewer_role: string;
  rating: number;
  comment: string;
  created_at: string;
  updated_at: string;
  is_edited: boolean;
  is_mine: boolean;
}

let reviewSchemaEnsured = false;

async function ensureReviewsSchema(db: D1Database): Promise<void> {
  if (reviewSchemaEnsured) return;
  await db
    .prepare(
      `CREATE TABLE IF NOT EXISTS website_reviews (
        id TEXT PRIMARY KEY,
        ip_hash TEXT NOT NULL UNIQUE,
        reviewer_name TEXT NOT NULL,
        reviewer_role TEXT NOT NULL DEFAULT 'Listener',
        rating INTEGER NOT NULL CHECK(rating >= 1 AND rating <= 5),
        comment TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )`
    )
    .run();
  await db
    .prepare(`CREATE INDEX IF NOT EXISTS idx_website_reviews_updated ON website_reviews(updated_at DESC)`)
    .run();
  reviewSchemaEnsured = true;
}

async function resolveClientIpHash(request: Request, env: CloudEnv): Promise<string> {
  const cfIp = request.headers.get('CF-Connecting-IP')?.trim();
  const xff = request.headers.get('X-Forwarded-For')?.split(',')[0]?.trim();
  const clientIp = (cfIp || xff || 'unknown-client').toLowerCase();
  const salt = env.MUXIS_JWT_SECRET || 'muxis-public-review-ip-salt-v1';
  return sha256Hex(`muxis-review-v1:${salt}:${clientIp}`);
}

function cleanText(raw: unknown, maxLen: number, preserveNewlines = false): string {
  const s = typeof raw === 'string' ? raw : '';
  const stripped = preserveNewlines
    ? s.replace(/[\x00-\x09\x0B-\x1F\x7F]/g, '').replace(/\r\n/g, '\n')
    : s.replace(/[\x00-\x1F\x7F]+/g, ' ');
  return stripped.trim().slice(0, maxLen);
}

function serializeReview(row: ReviewRow, callerIpHash: string): PublicReviewDTO {
  return {
    id: row.id,
    reviewer_name: row.reviewer_name,
    reviewer_role: row.reviewer_role,
    rating: Number(row.rating),
    comment: row.comment,
    created_at: row.created_at,
    updated_at: row.updated_at,
    is_edited: Boolean(row.updated_at && row.created_at && row.updated_at !== row.created_at),
    is_mine: row.ip_hash === callerIpHash,
  };
}

async function buildReviewsPayload(
  db: D1Database,
  callerIpHash: string
): Promise<{
  totalCount: number;
  averageRating: number;
  breakdown: Record<number, number>;
  reviews: PublicReviewDTO[];
  myReview: PublicReviewDTO | null;
}> {
  const res = await db
    .prepare(
      `SELECT id, ip_hash, reviewer_name, reviewer_role, rating, comment, created_at, updated_at
       FROM website_reviews
       ORDER BY (ip_hash = ?) DESC, updated_at DESC
       LIMIT 200`
    )
    .bind(callerIpHash)
    .all<ReviewRow>();

  const rows = res.results ?? [];
  const breakdown: Record<number, number> = { 1: 0, 2: 0, 3: 0, 4: 0, 5: 0 };
  let sum = 0;
  let myReview: PublicReviewDTO | null = null;
  const reviews: PublicReviewDTO[] = [];

  for (const r of rows) {
    const rating = Math.min(5, Math.max(1, Math.round(Number(r.rating) || 5)));
    breakdown[rating] = (breakdown[rating] ?? 0) + 1;
    sum += rating;
    const dto = serializeReview(r, callerIpHash);
    if (dto.is_mine) myReview = dto;
    reviews.push(dto);
  }

  const totalCount = reviews.length;
  const averageRating = totalCount > 0 ? Math.round((sum / totalCount) * 10) / 10 : 0;

  return {
    totalCount,
    averageRating,
    breakdown,
    reviews,
    myReview,
  };
}

export async function handleReviewRoute(
  request: Request,
  env: CloudEnv,
  json: JsonFn,
  err: ErrFn
): Promise<Response | null> {
  const url = new URL(request.url);
  if (url.pathname !== '/api/reviews') {
    return null;
  }

  if (!env.DB) {
    return err('Database service is not configured.', 503);
  }

  await ensureReviewsSchema(env.DB);
  const ipHash = await resolveClientIpHash(request, env);

  if (request.method === 'GET') {
    const payload = await buildReviewsPayload(env.DB, ipHash);
    return json(payload, 200, { 'Cache-Control': 'no-store' });
  }

  if (request.method === 'POST' || request.method === 'PUT') {
    let body: {
      reviewer_name?: unknown;
      reviewer_role?: unknown;
      rating?: unknown;
      comment?: unknown;
    };
    try {
      body = await request.json();
    } catch {
      return err('Invalid JSON request body.', 400);
    }

    const reviewerName = cleanText(body.reviewer_name, 60);
    const reviewerRole = cleanText(body.reviewer_role, 40) || 'Listener';
    const comment = cleanText(body.comment, 800, true);
    const rating = Math.round(Number(body.rating));

    if (reviewerName.length < 2) {
      return err('Please enter your name (at least 2 characters).', 400);
    }
    if (!Number.isFinite(rating) || rating < 1 || rating > 5) {
      return err('Please select a star rating from 1 to 5.', 400);
    }
    if (comment.length < 5) {
      return err('Please write at least 5 characters in your review.', 400);
    }

    const now = new Date().toISOString();
    const existing = await env.DB
      .prepare(
        `SELECT id, ip_hash, reviewer_name, reviewer_role, rating, comment, created_at, updated_at
         FROM website_reviews
         WHERE ip_hash = ?`
      )
      .bind(ipHash)
      .first<ReviewRow>();

    let action: 'created' | 'updated';
    if (existing) {
      action = 'updated';
      await env.DB
        .prepare(
          `UPDATE website_reviews
           SET reviewer_name = ?, reviewer_role = ?, rating = ?, comment = ?, updated_at = ?
           WHERE ip_hash = ?`
        )
        .bind(reviewerName, reviewerRole, rating, comment, now, ipHash)
        .run();
    } else {
      action = 'created';
      const id = crypto.randomUUID();
      await env.DB
        .prepare(
          `INSERT INTO website_reviews (id, ip_hash, reviewer_name, reviewer_role, rating, comment, created_at, updated_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?)`
        )
        .bind(id, ipHash, reviewerName, reviewerRole, rating, comment, now, now)
        .run();
    }

    const payload = await buildReviewsPayload(env.DB, ipHash);
    return json(
      {
        ok: true,
        action,
        review: payload.myReview,
        ...payload,
      },
      action === 'created' ? 201 : 200,
      { 'Cache-Control': 'no-store' }
    );
  }

  return err('Method not allowed', 405);
}
