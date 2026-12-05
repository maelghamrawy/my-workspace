import {
  loadFirebaseServiceAccountFromEnv,
  sendFcmToTokens,
} from '../_shared/fcm.ts';
import {
  budgetAlertCopy,
  newOrderCopy,
  weeklySummaryCopy,
} from '../_shared/messages.ts';
import {
  createAdminClient,
  HttpError,
} from '../_shared/supabaseClient.ts';
import { requireWorkerSecret } from '../_shared/workerAuth.ts';
import { workerError, workerJson } from '../_shared/workerHttp.ts';

interface OutboxRow {
  id: string;
  kind: 'budget_threshold' | 'new_order' | 'weekly_summary' | string;
  dedupe_key: string;
  payload: Record<string, unknown>;
  status: string;
  attempts: number;
}

interface MemberTarget {
  user_id: string;
  locale: string | null;
  fcm_token: string | null;
  display_name: string | null;
  budget_alert: boolean;
  weekly_summary: boolean;
  new_order: boolean;
}

function asString(value: unknown): string {
  return typeof value === 'string' ? value : String(value ?? '');
}

function asNumber(value: unknown): number {
  if (typeof value === 'number') return value;
  const n = Number(value);
  return Number.isFinite(n) ? n : 0;
}

async function loadPrefsByUserIds(
  admin: ReturnType<typeof createAdminClient>,
  userIds: string[],
): Promise<
  Map<
    string,
    { budget_alert: boolean; weekly_summary: boolean; new_order: boolean }
  >
> {
  const map = new Map<
    string,
    { budget_alert: boolean; weekly_summary: boolean; new_order: boolean }
  >();
  if (userIds.length === 0) return map;

  const { data, error } = await admin
    .from('notification_preferences')
    .select('user_id, budget_alert, weekly_summary, new_order')
    .in('user_id', userIds);

  if (error) {
    throw new HttpError(500, `Failed to load preferences: ${error.message}`);
  }

  for (const row of data ?? []) {
    map.set(asString((row as { user_id: string }).user_id), {
      budget_alert: Boolean((row as { budget_alert: boolean }).budget_alert),
      weekly_summary: Boolean(
        (row as { weekly_summary: boolean }).weekly_summary,
      ),
      new_order: Boolean((row as { new_order: boolean }).new_order),
    });
  }
  return map;
}

async function loadWorkspaceMembers(
  admin: ReturnType<typeof createAdminClient>,
  workspaceId: string,
): Promise<MemberTarget[]> {
  const { data, error } = await admin
    .from('workspace_members')
    .select('user_id, profiles!inner(locale, fcm_token, display_name)')
    .eq('workspace_id', workspaceId);

  if (error) {
    throw new HttpError(500, `Failed to load members: ${error.message}`);
  }

  type Profile = {
    locale: string | null;
    fcm_token: string | null;
    display_name: string | null;
  };

  const rows = (data ?? []) as unknown as Array<{
    user_id: string;
    profiles: Profile | Profile[] | null;
  }>;

  const userIds = rows.map((r) => r.user_id);
  const prefsMap = await loadPrefsByUserIds(admin, userIds);

  return rows.map((row) => {
    const profile = Array.isArray(row.profiles) ? row.profiles[0] : row.profiles;
    const prefs = prefsMap.get(row.user_id);
    return {
      user_id: row.user_id,
      locale: profile?.locale ?? null,
      fcm_token: profile?.fcm_token ?? null,
      display_name: profile?.display_name ?? null,
      budget_alert: prefs?.budget_alert ?? true,
      weekly_summary: prefs?.weekly_summary ?? true,
      new_order: prefs?.new_order ?? true,
    };
  });
}

async function loadUserTarget(
  admin: ReturnType<typeof createAdminClient>,
  userId: string,
): Promise<MemberTarget | null> {
  const { data, error } = await admin
    .from('profiles')
    .select('id, locale, fcm_token, display_name')
    .eq('id', userId)
    .maybeSingle();

  if (error) {
    throw new HttpError(500, `Failed to load user: ${error.message}`);
  }
  if (!data) return null;

  const prefsMap = await loadPrefsByUserIds(admin, [userId]);
  const prefs = prefsMap.get(userId);

  return {
    user_id: asString((data as { id: string }).id),
    locale: (data as { locale: string | null }).locale,
    fcm_token: (data as { fcm_token: string | null }).fcm_token,
    display_name: (data as { display_name: string | null }).display_name,
    budget_alert: prefs?.budget_alert ?? true,
    weekly_summary: prefs?.weekly_summary ?? true,
    new_order: prefs?.new_order ?? true,
  };
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method !== 'POST') {
    return workerError('Method not allowed', 405, 'METHOD_NOT_ALLOWED');
  }

  try {
    await requireWorkerSecret(req);
    const admin = createAdminClient();

    const { data: claimed, error: claimError } = await admin.rpc(
      'claim_notification_outbox',
      { p_limit: 50 },
    );
    if (claimError) {
      throw new HttpError(500, `claim_notification_outbox failed: ${claimError.message}`);
    }

    const rows = (claimed ?? []) as OutboxRow[];
    if (rows.length === 0) {
      return workerJson({ processed: 0, sent: 0 }, 200);
    }

    const serviceAccount = loadFirebaseServiceAccountFromEnv();
    if (!serviceAccount) {
      for (const row of rows) {
        await admin.rpc('complete_notification_outbox', {
          p_id: row.id,
          p_status: 'skipped',
          p_error: 'FIREBASE_NOT_CONFIGURED',
        });
      }
      return workerJson(
        { processed: rows.length, sent: 0, skipped: 'FIREBASE_NOT_CONFIGURED' },
        200,
      );
    }

    let totalSent = 0;
    let totalFailed = 0;

    for (const row of rows) {
      try {
        const payload = row.payload ?? {};
        let sent = 0;
        let failed = 0;

        if (row.kind === 'budget_threshold') {
          const workspaceId = asString(payload.workspace_id);
          const members = await loadWorkspaceMembers(admin, workspaceId);
          const byLocale = new Map<string, { tokens: string[]; locale: string }>();

          for (const m of members) {
            if (!m.budget_alert) continue;
            const token = m.fcm_token?.trim();
            if (!token) continue;
            const locale = m.locale ?? 'en-US';
            const bucket = byLocale.get(locale) ?? { tokens: [], locale };
            if (!bucket.tokens.includes(token)) bucket.tokens.push(token);
            byLocale.set(locale, bucket);
          }

          for (const group of byLocale.values()) {
            const copy = budgetAlertCopy({
              locale: group.locale,
              workspaceName: asString(payload.workspace_name),
              threshold: asString(payload.threshold),
              spentAmount: asNumber(payload.spent_amount),
              budgetAmount: asNumber(payload.budget_amount),
            });
            const result = await sendFcmToTokens(
              serviceAccount,
              group.tokens,
              copy.title,
              copy.body,
              {
                type: 'budget_threshold',
                workspace_id: workspaceId,
                threshold: asString(payload.threshold),
                billing_cycle: asString(payload.billing_cycle),
              },
            );
            sent += result.sent;
            failed += result.failed;
          }
        } else if (row.kind === 'new_order') {
          const workspaceId = asString(payload.workspace_id);
          const orderId = asString(payload.order_id);
          const createdBy = asString(payload.created_by);

          const { data: orderRow, error: orderError } = await admin
            .from('orders')
            .select('id, status')
            .eq('id', orderId)
            .maybeSingle();
          if (orderError) {
            throw new HttpError(500, `Failed to load order: ${orderError.message}`);
          }
          if (!orderRow || (orderRow as { status?: string }).status !== 'pending') {
            await admin.rpc('complete_notification_outbox', {
              p_id: row.id,
              p_status: 'skipped',
              p_error: 'ORDER_GONE_OR_NOT_PENDING',
            });
            continue;
          }

          const members = await loadWorkspaceMembers(admin, workspaceId);
          const author = members.find((m) => m.user_id === createdBy);
          const authorName = author?.display_name?.trim() || '';

          for (const m of members) {
            if (m.user_id === createdBy) continue;
            if (!m.new_order) continue;
            const token = m.fcm_token?.trim();
            if (!token) continue;
            const copy = newOrderCopy({
              locale: m.locale,
              workspaceName: asString(payload.workspace_name),
              orderName: asString(payload.order_name),
              authorName,
            });
            const result = await sendFcmToTokens(
              serviceAccount,
              [token],
              copy.title,
              copy.body,
              {
                type: 'new_order',
                workspace_id: workspaceId,
                order_id: orderId,
              },
            );
            sent += result.sent;
            failed += result.failed;
          }
        } else if (row.kind === 'weekly_summary') {
          const userId = asString(payload.user_id);
          const target = await loadUserTarget(admin, userId);
          if (!target || !target.weekly_summary) {
            await admin.rpc('complete_notification_outbox', {
              p_id: row.id,
              p_status: 'skipped',
              p_error: 'PREF_OFF_OR_MISSING',
            });
            continue;
          }
          const token = target.fcm_token?.trim();
          if (!token) {
            await admin.rpc('complete_notification_outbox', {
              p_id: row.id,
              p_status: 'skipped',
              p_error: 'NO_FCM_TOKEN',
            });
            continue;
          }
          const copy = weeklySummaryCopy({
            locale: target.locale,
            totalSpent: asNumber(payload.total_spent),
            pendingOrders: asNumber(payload.pending_orders),
          });
          const result = await sendFcmToTokens(
            serviceAccount,
            [token],
            copy.title,
            copy.body,
            {
              type: 'weekly_summary',
              week_key: asString(payload.week_key),
            },
          );
          sent += result.sent;
          failed += result.failed;
        } else {
          await admin.rpc('complete_notification_outbox', {
            p_id: row.id,
            p_status: 'skipped',
            p_error: `UNKNOWN_KIND:${row.kind}`,
          });
          continue;
        }

        totalSent += sent;
        totalFailed += failed;
        await admin.rpc('complete_notification_outbox', {
          p_id: row.id,
          p_status: failed > 0 && sent === 0 ? 'failed' : 'sent',
          p_error: failed > 0 && sent === 0 ? 'ALL_FCM_FAILED' : null,
        });
      } catch (err) {
        const message = err instanceof Error ? err.message : String(err);
        await admin.rpc('complete_notification_outbox', {
          p_id: row.id,
          p_status: 'failed',
          p_error: message.slice(0, 500),
        });
        totalFailed += 1;
      }
    }

    return workerJson(
      {
        processed: rows.length,
        sent: totalSent,
        failed: totalFailed,
      },
      200,
    );
  } catch (err) {
    if (err instanceof HttpError) {
      return workerError(err.message, err.status, err.code);
    }
    const message = err instanceof Error ? err.message : 'Internal server error';
    return workerError(message, 500, 'INTERNAL_ERROR');
  }
});
