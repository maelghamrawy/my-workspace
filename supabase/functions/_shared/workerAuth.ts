import { HttpError } from './supabaseClient.ts';

/**
 * Authenticates server-to-server calls from pg_cron / pg_net.
 * Owner sets NOTIFICATION_WORKER_SECRET as an Edge Function secret and the
 * matching Vault secret `notification_worker_secret` (never a public GUC).
 *
 * Deploy worker functions with verify_jwt=false (config.toml / --no-verify-jwt);
 * keep JWT verification on user-facing notify-shopping.
 */

function timingSafeEqualBytes(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) {
    return false;
  }
  let mismatch = 0;
  for (let i = 0; i < a.length; i++) {
    mismatch |= a[i]! ^ b[i]!;
  }
  return mismatch === 0;
}

async function sha256Bytes(input: string): Promise<Uint8Array> {
  const digest = await crypto.subtle.digest(
    'SHA-256',
    new TextEncoder().encode(input),
  );
  return new Uint8Array(digest);
}

/**
 * Constant-time compare via SHA-256 digests (fixed 32-byte length) so
 * length differences in the raw secrets do not short-circuit the compare.
 */
export async function secretsEqual(a: string, b: string): Promise<boolean> {
  const [left, right] = await Promise.all([sha256Bytes(a), sha256Bytes(b)]);
  return timingSafeEqualBytes(left, right);
}

export async function requireWorkerSecret(req: Request): Promise<void> {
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

  if (!provided || !(await secretsEqual(provided, expected))) {
    throw new HttpError(401, 'Invalid worker secret', 'UNAUTHORIZED');
  }
}
