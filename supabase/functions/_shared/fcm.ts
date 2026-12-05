/**
 * Shared Firebase Cloud Messaging HTTP v1 helpers for Edge Functions.
 * Credentials come only from FIREBASE_SERVICE_ACCOUNT_JSON (server-side secret).
 */

export const GOOGLE_OAUTH_TOKEN_URL = 'https://oauth2.googleapis.com/token';
export const FCM_SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';

export interface FirebaseServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

export interface FcmSendOptions {
  token: string;
  title: string;
  body: string;
  data?: Record<string, string>;
}

export class FcmConfigError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'FcmConfigError';
  }
}

export function base64UrlEncode(input: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < input.length; i++) {
    binary += String.fromCharCode(input[i]);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

export function base64UrlEncodeJson(obj: Record<string, unknown>): string {
  const bytes = new TextEncoder().encode(JSON.stringify(obj));
  return base64UrlEncode(bytes);
}

export function pemToArrayBuffer(pem: string): ArrayBuffer {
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

export function parseFirebaseServiceAccount(
  raw: string | undefined | null,
): FirebaseServiceAccount | null {
  if (!raw || !raw.trim()) return null;
  let parsed: FirebaseServiceAccount;
  try {
    parsed = JSON.parse(raw) as FirebaseServiceAccount;
  } catch {
    throw new FcmConfigError('Invalid FIREBASE_SERVICE_ACCOUNT_JSON secret');
  }
  if (!parsed.project_id || !parsed.client_email || !parsed.private_key) {
    throw new FcmConfigError(
      'FIREBASE_SERVICE_ACCOUNT_JSON missing required fields',
    );
  }
  return parsed;
}

export function loadFirebaseServiceAccountFromEnv(): FirebaseServiceAccount | null {
  return parseFirebaseServiceAccount(
    Deno.env.get('FIREBASE_SERVICE_ACCOUNT_JSON'),
  );
}

export async function getFirebaseAccessToken(
  serviceAccount: FirebaseServiceAccount,
  fetchImpl: typeof fetch = fetch,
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
  const assertion =
    `${unsignedJwt}.${base64UrlEncode(new Uint8Array(signatureBuffer))}`;

  const tokenRes = await fetchImpl(GOOGLE_OAUTH_TOKEN_URL, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });

  if (!tokenRes.ok) {
    const errText = await tokenRes.text();
    throw new Error(
      `Failed to obtain Google OAuth2 token: ${tokenRes.status} ${errText}`,
    );
  }

  const tokenJson = (await tokenRes.json()) as { access_token?: string };
  if (!tokenJson.access_token) {
    throw new Error('Google OAuth2 response missing access_token');
  }
  return tokenJson.access_token;
}

export async function sendFcmNotification(
  projectId: string,
  accessToken: string,
  options: FcmSendOptions,
  fetchImpl: typeof fetch = fetch,
): Promise<boolean> {
  const url =
    `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(projectId)}/messages:send`;
  const res = await fetchImpl(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${accessToken}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      message: {
        token: options.token,
        notification: { title: options.title, body: options.body },
        data: options.data ?? {},
        android: {
          priority: 'HIGH',
          notification: { sound: 'default' },
        },
        apns: {
          headers: { 'apns-priority': '10' },
          payload: { aps: { sound: 'default' } },
        },
      },
    }),
  });

  return res.ok;
}

export async function sendFcmToTokens(
  serviceAccount: FirebaseServiceAccount,
  tokens: string[],
  title: string,
  body: string,
  data: Record<string, string>,
  fetchImpl: typeof fetch = fetch,
): Promise<{ sent: number; failed: number }> {
  if (tokens.length === 0) {
    return { sent: 0, failed: 0 };
  }
  const accessToken = await getFirebaseAccessToken(serviceAccount, fetchImpl);
  const results = await Promise.all(
    tokens.map((token) =>
      sendFcmNotification(
        serviceAccount.project_id,
        accessToken,
        { token, title, body, data },
        fetchImpl,
      ).catch(() => false)
    ),
  );
  const sent = results.filter(Boolean).length;
  return { sent, failed: results.length - sent };
}
