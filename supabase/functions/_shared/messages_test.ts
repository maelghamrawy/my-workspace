import {
  assertEquals,
  assertStringIncludes,
} from 'https://deno.land/std@0.224.0/assert/mod.ts';
import {
  budgetAlertCopy,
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

Deno.test('weeklySummaryCopy pluralizes pending orders in English', () => {
  const one = weeklySummaryCopy({
    locale: 'en-US',
    totalSpent: 12.5,
    pendingOrders: 1,
  });
  assertStringIncludes(one.body, '1 pending order');
  assertEquals(one.body.includes('orders'), false);

  const many = weeklySummaryCopy({
    locale: 'en-US',
    totalSpent: '99.00',
    pendingOrders: 3,
  });
  assertStringIncludes(many.body, '3 pending orders');

  const arMany = weeklySummaryCopy({
    locale: 'ar-EG',
    totalSpent: 10,
    pendingOrders: 2,
  });
  assertEquals(arMany.title, 'ملخص أسبوعي');
  assertStringIncludes(arMany.body, 'طلبات معلّقة');

  const arOne = weeklySummaryCopy({
    locale: 'ar-EG',
    totalSpent: 10,
    pendingOrders: 1,
  });
  assertStringIncludes(arOne.body, 'طلب معلّق');
});

Deno.test('formatAmount is finite-safe', () => {
  assertEquals(formatAmount(Number.NaN, 'en'), '0');
  assertEquals(formatAmount('12.50', 'en'), '12.5');
});
