/** Minimal JSON helpers for server-to-server workers (no browser CORS). */

export function workerJson(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8' },
  });
}

export function workerError(
  message: string,
  status: number,
  code?: string,
): Response {
  const payload: Record<string, string> = { error: message };
  if (code) payload.code = code;
  return workerJson(payload, status);
}
