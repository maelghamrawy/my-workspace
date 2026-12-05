import { HttpError } from './supabaseClient.ts';

/**
 * Authenticates server-to-server calls from pg_cron / pg_net.
 * Owner sets NOTIFICATION_WORKER_SECRET as an Edge Function secret and the
 * matching DB GUC `app.settings.notification_worker_secret`.
 */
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

  if (!provided || provided !== expected) {
    throw new HttpError(401, 'Invalid worker secret', 'UNAUTHORIZED');
  }
}
