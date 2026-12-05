import {
  errorResponse,
  handleCorsPreflight,
  jsonResponse,
} from '../_shared/cors.ts';
import {
  loadFirebaseServiceAccountFromEnv,
  sendFcmToTokens,
} from '../_shared/fcm.ts';
import {
  createAdminClient,
  HttpError,
  requireUser,
} from '../_shared/supabaseClient.ts';

const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

interface NotifyShoppingPayload {
  workspace_id?: unknown;
}

interface MemberProfileRow {
  user_id: string;
  profiles: { fcm_token: string | null } | { fcm_token: string | null }[] | null;
}

Deno.serve(async (req: Request): Promise<Response> => {
  const preflight = handleCorsPreflight(req);
  if (preflight) return preflight;

  if (req.method !== 'POST') {
    return errorResponse('Method not allowed', 405, 'METHOD_NOT_ALLOWED');
  }

  try {
    const { user } = await requireUser(req);

    let payload: NotifyShoppingPayload;
    try {
      payload = (await req.json()) as NotifyShoppingPayload;
    } catch {
      return errorResponse('Invalid JSON body', 400, 'INVALID_JSON');
    }

    const workspaceId =
      typeof payload.workspace_id === 'string'
        ? payload.workspace_id.trim()
        : '';
    if (!workspaceId || !UUID_REGEX.test(workspaceId)) {
      return errorResponse(
        'workspace_id must be a valid UUID',
        400,
        'INVALID_WORKSPACE_ID',
      );
    }

    const adminClient = createAdminClient();

    // Verify caller is a member of the workspace
    const { data: membership, error: membershipError } = await adminClient
      .from('workspace_members')
      .select('user_id')
      .eq('workspace_id', workspaceId)
      .eq('user_id', user.id)
      .maybeSingle();

    if (membershipError) {
      throw new HttpError(500, 'Failed to verify workspace membership');
    }
    if (!membership) {
      return errorResponse(
        'You are not a member of this workspace',
        403,
        'FORBIDDEN',
      );
    }

    // Fetch workspace (name + alert_label) and caller profile in parallel
    const [workspaceRes, profileRes, membersRes] = await Promise.all([
      adminClient
        .from('workspaces')
        .select('name, alert_label')
        .eq('id', workspaceId)
        .maybeSingle(),
      adminClient
        .from('profiles')
        .select('display_name, email')
        .eq('id', user.id)
        .maybeSingle(),
      adminClient
        .from('workspace_members')
        .select('user_id, profiles!inner(fcm_token)')
        .eq('workspace_id', workspaceId)
        .neq('user_id', user.id),
    ]);

    if (workspaceRes.error || !workspaceRes.data) {
      return errorResponse('Workspace not found', 404, 'WORKSPACE_NOT_FOUND');
    }
    if (membersRes.error) {
      throw new HttpError(500, 'Failed to load workspace members');
    }

    const alertLabel =
      typeof workspaceRes.data.alert_label === 'string'
        ? workspaceRes.data.alert_label.trim()
        : '';
    if (!alertLabel) {
      return errorResponse(
        'This workspace has no alert text configured',
        400,
        'ALERT_LABEL_REQUIRED',
      );
    }

    const rawDisplayName = profileRes.data?.display_name?.trim() ?? '';
    const emailPrefix =
      (profileRes.data?.email ?? user.email ?? '').split('@')[0]?.trim() ?? '';
    const displayName = rawDisplayName || emailPrefix || 'Someone';

    // Title = workspace name; body = sender + custom alert text.
    const title = workspaceRes.data.name;
    const body = `${displayName}: ${alertLabel}`;

    const tokenSet = new Set<string>();
    const rows = (membersRes.data ?? []) as unknown as MemberProfileRow[];
    for (const row of rows) {
      const profile = Array.isArray(row.profiles)
        ? row.profiles[0]
        : row.profiles;
      const token = profile?.fcm_token?.trim();
      if (token) {
        tokenSet.add(token);
      }
    }

    const tokens = Array.from(tokenSet);
    if (tokens.length === 0) {
      return jsonResponse({ sent: 0, total_targets: 0 }, 200);
    }

    let serviceAccount;
    try {
      serviceAccount = loadFirebaseServiceAccountFromEnv();
    } catch (err) {
      throw new HttpError(
        500,
        err instanceof Error ? err.message : 'Invalid FCM configuration',
      );
    }

    if (!serviceAccount) {
      return jsonResponse(
        { sent: 0, skipped: 'FIREBASE_NOT_CONFIGURED' },
        200,
      );
    }

    const { sent, failed } = await sendFcmToTokens(
      serviceAccount,
      tokens,
      title,
      body,
      {
        workspace_id: workspaceId,
        type: 'shopping_trip',
      },
    );

    return jsonResponse(
      { sent, failed, total_targets: tokens.length },
      200,
    );
  } catch (err) {
    if (err instanceof HttpError) {
      return errorResponse(err.message, err.status, err.code);
    }
    const message =
      err instanceof Error ? err.message : 'Internal server error';
    return errorResponse(message, 500, 'INTERNAL_ERROR');
  }
});
