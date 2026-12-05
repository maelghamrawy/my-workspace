/**
 * Optional HTTP entrypoint for the weekly engagement summary.
 * Preferred production path: pg_cron → public.run_weekly_summary_job()
 * (enqueues per-user outbox rows, then dispatches process-notification-outbox).
 *
 * Deploy with verify_jwt=false (config.toml / --no-verify-jwt). Auth is
 * NOTIFICATION_WORKER_SECRET only — no browser CORS.
 */
import {
  createAdminClient,
  HttpError,
} from '../_shared/supabaseClient.ts';
import { requireWorkerSecret } from '../_shared/workerAuth.ts';
import { workerError, workerJson } from '../_shared/workerHttp.ts';

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method !== 'POST') {
    return workerError('Method not allowed', 405, 'METHOD_NOT_ALLOWED');
  }

  try {
    await requireWorkerSecret(req);
    const admin = createAdminClient();

    const { data, error } = await admin.rpc('run_weekly_summary_job');
    if (error) {
      throw new HttpError(500, `run_weekly_summary_job failed: ${error.message}`);
    }

    return workerJson({ ok: true, result: data }, 200);
  } catch (err) {
    if (err instanceof HttpError) {
      return workerError(err.message, err.status, err.code);
    }
    const message = err instanceof Error ? err.message : 'Internal server error';
    return workerError(message, 500, 'INTERNAL_ERROR');
  }
});
