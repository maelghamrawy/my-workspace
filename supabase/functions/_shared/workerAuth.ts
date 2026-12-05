import { HttpError } from './supabaseClient.ts';

/**
 * Authenticates server-to-server calls from pg_cron / pg_net.
 * Owner sets NOTIFICATION_WORKER_SECRET as an Edge Function secret and stores
 * the same value in private.notification_worker_config (not a public GUC).
 *
 * Deploy worker functions with verify_jwt=false (config.toml / --no-verify-jwt);
 * keep JWT verification on user-facing notify-shopping.
 */

/** Constant-time UTF-8 string compare (length mismatch still returns false). */
export function secretsEqual(a: string, b: string): boolean {
  const encoder = new TextEncoder();
  const left = encoder.encode(a);
  const right = encoder.encode(b);
  const len = Math.max(left.length, right.length);
  let mismatch = left.length === right.length ? 0 : 1;
  for (let i = 0; i < len; i++) {
    const x = i < left.length ? left[i]! : 0;
    const y = i < right.length ? right[i]! : 0;
    mismatch |= x ^ y;
  }
  return mismatch === 0;
}

export function requireWorkerSecret(req: Request): void {
  const expected = Deno.env.get('NOTIFICATION_WORKER_SECRET')?.trim() ?? '';
  if (!expected) {
    throw new HttpError(
      500,
      'NOTIFICATION_WORKER_SECRET is not configured',
      'WORKER_SECRET_MISSING',
    );
  }

  const auth = req.headers.get('Authorization')?.trim() ?? '';
  const bearer = auth.toLowerCase().startsWith('bearer ')
    ? auth.slice(7).trim()
    : '';
  const headerSecret = req.headers.get('x-notification-secret')?.trim() ?? '';
  const provided = bearer || headerSecret;

  if (!provided || !secretsEqual(provided, expected)) {
    throw new HttpError(401, 'Invalid worker secret', 'UNAUTHORIZED');
  }
}
