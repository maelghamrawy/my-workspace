/**
 * Localized push copy for engagement notifications (en / ar).
 * Locale tags follow profiles.locale (`en-US`, `ar-EG`).
 */

export type AppLocale = 'en' | 'ar';

export function normalizeLocale(locale: string | null | undefined): AppLocale {
  const value = (locale ?? '').trim().toLowerCase();
  if (value.startsWith('ar')) return 'ar';
  return 'en';
}

export function formatAmount(amount: number | string, locale: AppLocale): string {
  const n = typeof amount === 'string' ? Number(amount) : amount;
  const safe = Number.isFinite(n) ? n : 0;
  try {
    return new Intl.NumberFormat(locale === 'ar' ? 'ar-EG' : 'en-US', {
      minimumFractionDigits: 0,
      maximumFractionDigits: 2,
    }).format(safe);
  } catch {
    return String(safe);
  }
}

export function budgetAlertCopy(input: {
  locale: string | null | undefined;
  workspaceName: string;
  threshold: '80' | 'exceeded' | string;
  spentAmount: number | string;
  budgetAmount: number | string;
}): { title: string; body: string } {
  const lang = normalizeLocale(input.locale);
  const name = input.workspaceName.trim() || (lang === 'ar' ? 'مساحة العمل' : 'Workspace');
  const spent = formatAmount(input.spentAmount, lang);
  const budget = formatAmount(input.budgetAmount, lang);

  if (input.threshold === 'exceeded') {
    if (lang === 'ar') {
      return {
        title: name,
        body: `تعدّى الصرف الميزانية (${spent} من ${budget}).`,
      };
    }
    return {
      title: name,
      body: `Spending exceeded the budget (${spent} of ${budget}).`,
    };
  }

  if (lang === 'ar') {
    return {
      title: name,
      body: `وصل الصرف إلى 80٪ من الميزانية (${spent} من ${budget}).`,
    };
  }
  return {
    title: name,
    body: `Spending reached 80% of the budget (${spent} of ${budget}).`,
  };
}

export function newOrderCopy(input: {
  locale: string | null | undefined;
  workspaceName: string;
  orderName: string;
  authorName?: string | null;
}): { title: string; body: string } {
  const lang = normalizeLocale(input.locale);
  const workspace =
    input.workspaceName.trim() || (lang === 'ar' ? 'مساحة العمل' : 'Workspace');
  const item = input.orderName.trim() || (lang === 'ar' ? 'طلب جديد' : 'New order');
  const author = (input.authorName ?? '').trim();

  if (lang === 'ar') {
    return {
      title: workspace,
      body: author
        ? `${author} أضاف طلبًا: ${item}`
        : `طلب جديد: ${item}`,
    };
  }
  return {
    title: workspace,
    body: author ? `${author} added an order: ${item}` : `New order: ${item}`,
  };
}

/**
 * Arabic plural categories for pending-order counts:
 * 0, 1, 2 (dual), 3–10 (paucal), 11+ (plural/other).
 */
export function arabicPendingOrdersPhrase(count: number): string {
  const n = Math.max(0, Math.floor(count));
  if (n === 0) return 'لا طلبات معلّقة';
  if (n === 1) return 'طلب معلّق واحد';
  if (n === 2) return 'طلبان معلّقان';
  if (n >= 3 && n <= 10) return `${n} طلبات معلّقة`;
  return `${n} طلبًا معلّقًا`;
}

export function englishPendingOrdersPhrase(count: number): string {
  const n = Math.max(0, Math.floor(count));
  if (n === 1) return '1 pending order';
  return `${n} pending orders`;
}

export function weeklySummaryCopy(input: {
  locale: string | null | undefined;
  totalSpent: number | string;
  pendingOrders: number;
}): { title: string; body: string } {
  const lang = normalizeLocale(input.locale);
  const spent = formatAmount(input.totalSpent, lang);
  const pending = Math.max(0, Math.floor(Number(input.pendingOrders) || 0));

  if (lang === 'ar') {
    return {
      title: 'ملخص أسبوعي',
      body:
        `صرف الفترة الحالية ${spent}، وفيه ${arabicPendingOrdersPhrase(pending)} عبر مساحاتك.`,
    };
  }
  return {
    title: 'Weekly summary',
    body:
      `Current-period spend is ${spent}, with ${englishPendingOrdersPhrase(pending)} across your workspaces.`,
  };
}
