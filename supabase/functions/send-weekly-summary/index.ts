/**
 * Optional HTTP entrypoint for the weekly engagement summary.
 * Preferred production path: pg_cron → public.run_weekly_summary_job()
 * (enqueues per-user outbox rows, then dispatches process-notification-outbox).
 *
 * This function is useful for manual smoke tests with NOTIFICATION_WORKER_SECRET.
 */
import {
  errorResponse,
  handleCorsPreflight,
  jsonResponse,
} from '../_shared/cors.ts';
import {
  createAdminClient,
  HttpError,
} from '../_shared/supabaseClient.ts';
import { requireWorkerSecret } from '../_shared/workerAuth.ts';

Deno.serve(async (req: Request): Promise<Response> => {
  const preflight = handleCorsPreflight(req);
  if (preflight) return preflight;

  if (req.method !== 'POST') {
    return errorResponse('Method not allowed', 405, 'METHOD_NOT_ALLOWED');
  }

  try {
    requireWorkerSecret(req);
    const admin = createAdminClient();

    const { data, error } = await admin.rpc('run_weekly_summary_job');
    if (error) {
      throw new HttpError(500, `run_weekly_summary_job failed: ${error.message}`);
    }

    return jsonResponse({ ok: true, result: data }, 200);
  } catch (err) {
    if (err instanceof HttpError) {
      return errorResponse(err.message, err.status, err.code);
    }
    const message = err instanceof Error ? err.message : 'Internal server error';
    return errorResponse(message, 500, 'INTERNAL_ERROR');
  }
});
