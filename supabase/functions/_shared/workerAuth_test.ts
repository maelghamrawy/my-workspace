import {
  assertEquals,
  assertRejects,
} from 'https://deno.land/std@0.224.0/assert/mod.ts';
import { HttpError } from './supabaseClient.ts';
import { requireWorkerSecret, secretsEqual } from './workerAuth.ts';

Deno.test('secretsEqual is true for identical secrets', async () => {
  assertEquals(await secretsEqual('abc', 'abc'), true);
  assertEquals(await secretsEqual('', ''), true);
});

Deno.test('secretsEqual is false for different secrets or lengths', async () => {
  assertEquals(await secretsEqual('abc', 'abd'), false);
  assertEquals(await secretsEqual('abc', 'ab'), false);
  assertEquals(await secretsEqual('ab', 'abc'), false);
  assertEquals(await secretsEqual('short', 'much-longer-secret-value'), false);
});

Deno.test('requireWorkerSecret rejects missing env secret', async () => {
  const prev = Deno.env.get('NOTIFICATION_WORKER_SECRET');
  Deno.env.delete('NOTIFICATION_WORKER_SECRET');
  try {
    await assertRejects(
      () => requireWorkerSecret(new Request('http://localhost', { method: 'POST' })),
      HttpError,
      'NOTIFICATION_WORKER_SECRET is not configured',
    );
  } finally {
    if (prev !== undefined) Deno.env.set('NOTIFICATION_WORKER_SECRET', prev);
  }
});

Deno.test('requireWorkerSecret accepts Bearer and x-notification-secret', async () => {
  const prev = Deno.env.get('NOTIFICATION_WORKER_SECRET');
  Deno.env.set('NOTIFICATION_WORKER_SECRET', 'super-secret-value');
  try {
    await requireWorkerSecret(
      new Request('http://localhost', {
        method: 'POST',
        headers: { Authorization: 'Bearer super-secret-value' },
      }),
    );
    await requireWorkerSecret(
      new Request('http://localhost', {
        method: 'POST',
        headers: { 'x-notification-secret': 'super-secret-value' },
      }),
    );
    await assertRejects(
      () =>
        requireWorkerSecret(
          new Request('http://localhost', {
            method: 'POST',
            headers: { Authorization: 'Bearer wrong' },
          }),
        ),
      HttpError,
      'Invalid worker secret',
    );
  } finally {
    if (prev === undefined) Deno.env.delete('NOTIFICATION_WORKER_SECRET');
    else Deno.env.set('NOTIFICATION_WORKER_SECRET', prev);
  }
});
