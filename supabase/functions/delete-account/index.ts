import {
  errorResponse,
  handleCorsPreflight,
  jsonResponse,
} from '../_shared/cors.ts';
import {
  createAdminClient,
  HttpError,
  requireUser,
} from '../_shared/supabaseClient.ts';

Deno.serve(async (req: Request): Promise<Response> => {
  const preflight = handleCorsPreflight(req);
  if (preflight) return preflight;

  if (req.method !== 'POST') {
    return errorResponse('Method not allowed', 405, 'METHOD_NOT_ALLOWED');
  }

  try {
    const { user } = await requireUser(req);
    const adminClient = createAdminClient();

    const { error } = await adminClient.auth.admin.deleteUser(user.id);
    if (error) {
      throw new HttpError(500, `Failed to delete user: ${error.message}`);
    }

    return jsonResponse({ deleted: true }, 200);
  } catch (err) {
    if (err instanceof HttpError) {
      return errorResponse(err.message, err.status, err.code);
    }
    const message =
      err instanceof Error ? err.message : 'Internal server error';
    return errorResponse(message, 500, 'INTERNAL_ERROR');
  }
});
