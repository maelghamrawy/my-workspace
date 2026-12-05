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

const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const GOOGLE_OAUTH_TOKEN_URL = 'https://oauth2.googleapis.com/token';
const FCM_SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';

interface NotifyShoppingPayload {
  workspace_id?: unknown;
}

interface FirebaseServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

interface MemberProfileRow {
  user_id: string;
  profiles: { fcm_token: string | null } | { fcm_token: string | null }[] | null;
}

function base64UrlEncode(input: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < input.length; i++) {
    binary += String.fromCharCode(input[i]);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

function base64UrlEncodeJson(obj: Record<string, unknown>): string {
  const bytes = new TextEncoder().encode(JSON.stringify(obj));
  return base64UrlEncode(bytes);
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const normalized = pem
    .replace(/\\n/g, '\n')
    .replace(/-----BEGIN PRIVATE KEY-----/g, '')
    .replace(/-----END PRIVATE KEY-----/g, '')
    .replace(/\s+/g, '');

  const binary = atob(normalized);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes.buffer;
}

async function getFirebaseAccessToken(
  serviceAccount: FirebaseServiceAccount,
): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = base64UrlEncodeJson({ alg: 'RS256', typ: 'JWT' });
  const claimSet = base64UrlEncodeJson({
    iss: serviceAccount.client_email,
    scope: FCM_SCOPE,
    aud: GOOGLE_OAUTH_TOKEN_URL,
    iat: now,
    exp: now + 3600,
  });

  const unsignedJwt = `${header}.${claimSet}`;
  const keyData = pemToArrayBuffer(serviceAccount.private_key);
  const cryptoKey = await crypto.subtle.importKey(
    'pkcs8',
    keyData,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );

  const signatureBuffer = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    cryptoKey,
    new TextEncoder().encode(unsignedJwt),
  );
  const assertion = `${unsignedJwt}.${base64UrlEncode(new Uint8Array(signatureBuffer))}`;

  const tokenRes = await fetch(GOOGLE_OAUTH_TOKEN_URL, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });

  if (!tokenRes.ok) {
    const errText = await tokenRes.text();
    throw new HttpError(
      502,
      `Failed to obtain Google OAuth2 token: ${tokenRes.status} ${errText}`,
    );
  }

  const tokenJson = (await tokenRes.json()) as { access_token?: string };
  if (!tokenJson.access_token) {
    throw new HttpError(502, 'Google OAuth2 response missing access_token');
  }
  return tokenJson.access_token;
}

async function sendFcmNotification(
  projectId: string,
  accessToken: string,
  token: string,
  title: string,
  body: string,
  workspaceId: string,
): Promise<boolean> {
  const url = `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(projectId)}/messages:send`;
  const res = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${accessToken}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      message: {
        token,
        notification: { title, body },
        data: {
          workspace_id: workspaceId,
          type: 'shopping_trip',
        },
        android: {
          priority: 'HIGH',
          notification: {
            sound: 'default',
          },
        },
        apns: {
          headers: {
            'apns-priority': '10',
          },
          payload: {
            aps: {
              sound: 'default',
            },
          },
        },
      },
    }),
  });

  return res.ok;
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

    const serviceAccountRaw = Deno.env.get('FIREBASE_SERVICE_ACCOUNT_JSON');
    if (!serviceAccountRaw || !serviceAccountRaw.trim()) {
      return jsonResponse(
        { sent: 0, skipped: 'FIREBASE_NOT_CONFIGURED' },
        200,
      );
    }

    let serviceAccount: FirebaseServiceAccount;
    try {
      serviceAccount = JSON.parse(serviceAccountRaw) as FirebaseServiceAccount;
    } catch {
      throw new HttpError(500, 'Invalid FIREBASE_SERVICE_ACCOUNT_JSON secret');
    }

    if (
      !serviceAccount.project_id ||
      !serviceAccount.client_email ||
      !serviceAccount.private_key
    ) {
      throw new HttpError(
        500,
        'FIREBASE_SERVICE_ACCOUNT_JSON missing required fields',
      );
    }

    const accessToken = await getFirebaseAccessToken(serviceAccount);

    const results = await Promise.all(
      tokens.map((token) =>
        sendFcmNotification(
          serviceAccount.project_id,
          accessToken,
          token,
          title,
          body,
          workspaceId,
        ).catch(() => false),
      ),
    );

    const sent = results.filter(Boolean).length;
    const failed = results.length - sent;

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
