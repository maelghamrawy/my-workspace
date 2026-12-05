import {
  assertEquals,
  assertStringIncludes,
} from 'https://deno.land/std@0.224.0/assert/mod.ts';
import {
  arabicPendingOrdersPhrase,
  budgetAlertCopy,
  englishPendingOrdersPhrase,
  formatAmount,
  newOrderCopy,
  normalizeLocale,
  weeklySummaryCopy,
} from './messages.ts';

Deno.test('normalizeLocale maps ar* to ar and everything else to en', () => {
  assertEquals(normalizeLocale('ar-EG'), 'ar');
  assertEquals(normalizeLocale('AR'), 'ar');
  assertEquals(normalizeLocale('en-US'), 'en');
  assertEquals(normalizeLocale(null), 'en');
  assertEquals(normalizeLocale(''), 'en');
});

Deno.test('budgetAlertCopy localizes 80% and exceeded thresholds', () => {
  const en80 = budgetAlertCopy({
    locale: 'en-US',
    workspaceName: 'Home',
    threshold: '80',
    spentAmount: 80,
    budgetAmount: 100,
  });
  assertEquals(en80.title, 'Home');
  assertStringIncludes(en80.body, '80%');

  const arExceeded = budgetAlertCopy({
    locale: 'ar-EG',
    workspaceName: 'البيت',
    threshold: 'exceeded',
    spentAmount: 120,
    budgetAmount: 100,
  });
  assertEquals(arExceeded.title, 'البيت');
  assertStringIncludes(arExceeded.body, 'تعدّى');
});

Deno.test('newOrderCopy excludes empty author gracefully', () => {
  const en = newOrderCopy({
    locale: 'en-US',
    workspaceName: 'Trip',
    orderName: 'Milk',
    authorName: 'Sam',
  });
  assertStringIncludes(en.body, 'Sam');
  assertStringIncludes(en.body, 'Milk');

  const ar = newOrderCopy({
    locale: 'ar-EG',
    workspaceName: 'رحلة',
    orderName: 'لبن',
  });
  assertStringIncludes(ar.body, 'لبن');
});

Deno.test('arabicPendingOrdersPhrase covers 0/1/2/3-10/11+', () => {
  assertEquals(arabicPendingOrdersPhrase(0), 'لا طلبات معلّقة');
  assertEquals(arabicPendingOrdersPhrase(1), 'طلب معلّق واحد');
  assertEquals(arabicPendingOrdersPhrase(2), 'طلبان معلّقان');
  assertEquals(arabicPendingOrdersPhrase(3), '3 طلبات معلّقة');
  assertEquals(arabicPendingOrdersPhrase(10), '10 طلبات معلّقة');
  assertEquals(arabicPendingOrdersPhrase(11), '11 طلبًا معلّقًا');
  assertEquals(arabicPendingOrdersPhrase(25), '25 طلبًا معلّقًا');
});

Deno.test('weeklySummaryCopy uses plural rules in en and ar', () => {
  assertEquals(englishPendingOrdersPhrase(1), '1 pending order');
  assertEquals(englishPendingOrdersPhrase(0), '0 pending orders');

  const en = weeklySummaryCopy({
    locale: 'en-US',
    totalSpent: 12.5,
    pendingOrders: 1,
  });
  assertStringIncludes(en.body, '1 pending order');
  assertEquals(en.body.includes('orders'), false);

  const arDual = weeklySummaryCopy({
    locale: 'ar-EG',
    totalSpent: 10,
    pendingOrders: 2,
  });
  assertEquals(arDual.title, 'ملخص أسبوعي');
  assertStringIncludes(arDual.body, 'طلبان معلّقان');

  const arMany = weeklySummaryCopy({
    locale: 'ar-EG',
    totalSpent: 10,
    pendingOrders: 11,
  });
  assertStringIncludes(arMany.body, '11 طلبًا معلّقًا');
});

Deno.test('formatAmount is finite-safe', () => {
  assertEquals(formatAmount(Number.NaN, 'en'), '0');
  assertEquals(formatAmount('12.50', 'en'), '12.5');
});
