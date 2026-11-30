/// Decimal strings as the API sends them (`"12.50"`, `"1.000"`).
///
/// Arithmetic stays in minor units so a purchase preview does not drift.
abstract final class Decimals {
  /// Matches PostgreSQL `NUMERIC(12, 2)` / Go `maxMoney`.
  static const maxMoneyCents = 999999999999; // 9_999_999_999.99

  /// Matches PostgreSQL `NUMERIC(12, 3)` / Go `maxQuantity`.
  static const maxQuantityMilli = 999999999999; // 999_999_999.999

  static final RegExp moneyPattern = RegExp(r'^\d+(\.\d{1,2})?$');
  static final RegExp quantityPattern = RegExp(r'^\d+(\.\d{1,3})?$');

  static int? moneyToCents(String raw) {
    final text = raw.trim();
    if (!moneyPattern.hasMatch(text)) return null;
    final parts = text.split('.');
    final whole = int.parse(parts[0]);
    final frac = parts.length == 1
        ? 0
        : int.parse(parts[1].padRight(2, '0'));
    final cents = whole * 100 + frac;
    if (cents > maxMoneyCents) return null;
    return cents;
  }

  static int? quantityToMilli(String raw) {
    final text = raw.trim();
    if (!quantityPattern.hasMatch(text)) return null;
    final parts = text.split('.');
    final whole = int.parse(parts[0]);
    final frac = parts.length == 1
        ? 0
        : int.parse(parts[1].padRight(3, '0'));
    final milli = whole * 1000 + frac;
    if (milli > maxQuantityMilli) return null;
    return milli;
  }

  static String centsToMoney(int cents) {
    final negative = cents < 0;
    final abs = cents.abs();
    final whole = abs ~/ 100;
    final frac = (abs % 100).toString().padLeft(2, '0');
    return '${negative ? '-' : ''}$whole.$frac';
  }

  static String milliToQuantity(int milli) {
    final whole = milli ~/ 1000;
    final frac = (milli % 1000).toString().padLeft(3, '0');
    return '$whole.$frac';
  }

  /// `quantity * price` in cents. Returns null when either value is invalid.
  static int? lineTotalCents(String quantity, String price) {
    final milli = quantityToMilli(quantity);
    final cents = moneyToCents(price);
    if (milli == null || cents == null) return null;
    return (cents * milli) ~/ 1000;
  }

  static String formatGrouped(String money) {
    final cents = moneyToCents(money);
    if (cents == null) return money;
    final negative = cents < 0;
    final abs = cents.abs();
    final whole = _group(abs ~/ 100);
    final frac = (abs % 100).toString().padLeft(2, '0');
    return '${negative ? '-' : ''}$whole.$frac';
  }

  static String _group(int whole) {
    final digits = whole.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }
}

/// Client-side purchase checks. The server repeats them.
class PurchaseAmounts {
  const PurchaseAmounts._({required this.quantity, required this.price});

  final String quantity;
  final String price;

  static PurchaseAmounts? tryParse(String quantity, String price) {
    final milli = Decimals.quantityToMilli(quantity.trim());
    final cents = Decimals.moneyToCents(price.trim());
    if (milli == null || milli <= 0) return null;
    if (cents == null || cents <= 0) return null;
    return PurchaseAmounts._(
      quantity: Decimals.milliToQuantity(milli),
      price: Decimals.centsToMoney(cents),
    );
  }
}
