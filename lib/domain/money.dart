/// Money for a business that is paid in several currencies at once.
///
/// Every amount in this app is a whole number of **minor units** held in an
/// `int`, together with the currency those minor units belong to. There is no
/// `double` anywhere near a currency amount: a VA agency adds up hundreds of
/// time lines and several payouts a month, and binary floating point cannot
/// represent `0.01` at all, so a long column of it drifts.
///
/// The second rule, and the one that multi-currency work gets wrong most
/// often: **the number of minor units in a major unit is a property of the
/// currency, not a constant 100.** Japanese yen has no minor unit at all
/// (exponent 0), Kuwaiti dinar has a thousand fils to the dinar (exponent 3).
/// A tool that hard-codes `* 100` reports a ¥50,000 invoice as ¥500 and a
/// KWD 1.250 invoice as KWD 12.50. Every conversion here goes through
/// [Currency.exponent].
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// How a currency groups the digits to the left of the decimal point.
enum DigitGrouping {
  /// Groups of three: `1,234,567`.
  western,

  /// Last three digits, then groups of two: `12,34,567`.
  indian,
}

/// The currencies a Philippine VA agency actually gets paid in, plus the
/// awkward exponents that prove the arithmetic is not assuming two decimals.
///
/// [exponent] is the ISO 4217 minor unit exponent. Adding a currency is one
/// line; nothing else in the app has a currency list.
enum Currency {
  php('PHP', '₱', 2, 'Philippine peso'),
  usd('USD', '\$', 2, 'US dollar'),
  eur('EUR', '€', 2, 'Euro'),
  gbp('GBP', '£', 2, 'Pound sterling'),
  aud('AUD', 'A\$', 2, 'Australian dollar'),
  cad('CAD', 'C\$', 2, 'Canadian dollar'),
  nzd('NZD', 'NZ\$', 2, 'New Zealand dollar'),
  sgd('SGD', 'S\$', 2, 'Singapore dollar'),
  hkd('HKD', 'HK\$', 2, 'Hong Kong dollar'),
  aed('AED', 'AED ', 2, 'UAE dirham'),
  chf('CHF', 'CHF ', 2, 'Swiss franc'),
  inr('INR', '₹', 2, 'Indian rupee', DigitGrouping.indian),

  /// Zero-decimal currencies. `JPY 1` is one minor unit, not one hundred.
  jpy('JPY', '¥', 0, 'Japanese yen'),
  krw('KRW', '₩', 0, 'South Korean won'),
  vnd('VND', '₫', 0, 'Vietnamese dong'),

  /// Three-decimal currencies. `KWD 1.250` is 1250 minor units.
  kwd('KWD', 'KWD ', 3, 'Kuwaiti dinar'),
  bhd('BHD', 'BHD ', 3, 'Bahraini dinar'),
  omr('OMR', 'OMR ', 3, 'Omani rial');

  const Currency(
    this.code,
    this.symbol,
    this.exponent,
    this.label, [
    this.grouping = DigitGrouping.western,
  ]);

  /// ISO 4217 alphabetic code, e.g. `USD`.
  final String code;

  /// Display symbol or prefix, e.g. `$`.
  final String symbol;

  /// ISO 4217 minor unit exponent: 0 for JPY, 2 for USD, 3 for KWD.
  final int exponent;

  /// The currency's name, for pickers.
  final String label;

  /// Digit grouping convention used when formatting.
  final DigitGrouping grouping;

  /// Minor units in one major unit of *this* currency: 1, 100 or 1000.
  int get minorPerMajor => _pow10(exponent);

  /// The currency the Philippine books are kept in. BIR filings are in pesos,
  /// so this is the currency every foreign amount is eventually converted to.
  static const Currency home = Currency.php;

  /// Parses a stored currency code. Throws on an unknown code rather than
  /// guessing, because guessing a currency silently mis-states money.
  static Currency fromCode(String code) {
    for (final c in Currency.values) {
      if (c.code == code) return c;
    }
    throw ArgumentError.value(code, 'code', 'not a currency this app knows');
  }

  /// Parses a stored code, falling back to [fallback] for a document written
  /// by a newer version of the app.
  static Currency fromCodeOr(Object? code, Currency fallback) {
    if (code is! String) return fallback;
    for (final c in Currency.values) {
      if (c.code == code) return c;
    }
    return fallback;
  }
}

/// `10^n` for the small, non-negative `n` that currency exponents and FX rate
/// scales use. Written as a loop over `int` so the result is exact; `pow()`
/// returns a `num` that is a `double` on some platforms.
int _pow10(int n) {
  assert(n >= 0 && n <= 18, 'exponent out of range: $n');
  var out = 1;
  for (var i = 0; i < n; i++) {
    out *= 10;
  }
  return out;
}

/// `10^n` as a [BigInt], for the intermediate products in FX conversion.
BigInt bigPow10(int n) {
  assert(n >= 0 && n <= 40, 'exponent out of range: $n');
  var out = BigInt.one;
  for (var i = 0; i < n; i++) {
    out *= BigInt.from(10);
  }
  return out;
}

/// An amount of one currency, as a whole number of that currency's minor
/// units.
///
/// Two amounts in different currencies cannot be added: [operator +] throws.
/// That is the whole point of carrying the currency in the value - a
/// multi-currency tool that lets `USD 100 + PHP 100` compile will eventually
/// print the answer on an invoice.
class Money implements Comparable<Money> {
  const Money(this.minor, this.currency);

  /// Zero in [currency].
  const Money.zero(this.currency) : minor = 0;

  /// The amount in minor units: centavos, cents, yen, fils.
  final int minor;

  final Currency currency;

  bool get isZero => minor == 0;
  bool get isNegative => minor < 0;
  bool get isPositive => minor > 0;

  Money operator -() => Money(-minor, currency);

  Money operator +(Money other) {
    _requireSame(other, '+');
    return Money(minor + other.minor, currency);
  }

  Money operator -(Money other) {
    _requireSame(other, '-');
    return Money(minor - other.minor, currency);
  }

  bool operator <(Money other) {
    _requireSame(other, '<');
    return minor < other.minor;
  }

  bool operator >(Money other) {
    _requireSame(other, '>');
    return minor > other.minor;
  }

  bool operator <=(Money other) => !(this > other);
  bool operator >=(Money other) => !(this < other);

  /// Same sign, smaller size: `abs` of the amount.
  Money get abs => minor < 0 ? Money(-minor, currency) : this;

  void _requireSame(Money other, String op) {
    if (other.currency != currency) {
      throw ArgumentError(
        'cannot $op ${currency.code} and ${other.currency.code}: '
        'convert one of them with a stated FX rate first',
      );
    }
  }

  @override
  int compareTo(Money other) {
    _requireSame(other, 'compare');
    return minor.compareTo(other.minor);
  }

  @override
  bool operator ==(Object other) =>
      other is Money && other.minor == minor && other.currency == currency;

  @override
  int get hashCode => Object.hash(minor, currency);

  /// `₱1,234.50`, `¥50,000`, `KWD 1.250` - the fraction is shown with exactly
  /// as many digits as the currency has, or not at all when it has none.
  String format({bool withSymbol = true}) {
    final sign = minor < 0 ? '-' : '';
    final body = _digits(minor < 0 ? -minor : minor);
    return withSymbol ? '$sign${currency.symbol}$body' : '$sign$body';
  }

  /// `1234.50` - no symbol, no grouping, for a CSV cell or a text field.
  String get plain {
    final sign = minor < 0 ? '-' : '';
    final abs = minor < 0 ? -minor : minor;
    final per = currency.minorPerMajor;
    if (currency.exponent == 0) return '$sign$abs';
    final frac = (abs % per).toString().padLeft(currency.exponent, '0');
    return '$sign${abs ~/ per}.$frac';
  }

  /// `USD 1,234.50`, for a line that mixes currencies.
  String get withCode => '${currency.code} ${format(withSymbol: false)}';

  String _digits(int abs) {
    final per = currency.minorPerMajor;
    final major = groupDigits((abs ~/ per).toString(), currency.grouping);
    if (currency.exponent == 0) return major;
    final frac = (abs % per).toString().padLeft(currency.exponent, '0');
    return '$major.$frac';
  }

  @override
  String toString() => withCode;

  Map<String, Object?> toJson() => {'minor': minor, 'ccy': currency.code};

  static Money fromJson(Object? json, {Currency fallback = Currency.php}) {
    if (json is! Map) return Money.zero(fallback);
    final minor = json['minor'];
    return Money(
      minor is int ? minor : 0,
      Currency.fromCodeOr(json['ccy'], fallback),
    );
  }
}

/// Reads a value out of a stored document that should be a list.
///
/// Returns `null` for anything else, so a damaged document loses the one
/// section that is wrong instead of throwing and taking the whole book with
/// it. A cast would be shorter and would crash the app at startup on a
/// truncated file, with nothing the user could do about it.
List<Object?>? storedList(Object? value) => value is List ? value : null;

/// Groups [digits] (characters `0`-`9` only) according to [grouping].
String groupDigits(String digits, DigitGrouping grouping) {
  if (digits.length <= 3) return digits;
  switch (grouping) {
    case DigitGrouping.western:
      return _groupFromRight(digits, 3);
    case DigitGrouping.indian:
      final last3 = digits.substring(digits.length - 3);
      final rest = digits.substring(0, digits.length - 3);
      return '${_groupFromRight(rest, 2)},$last3';
  }
}

String _groupFromRight(String digits, int size) {
  final out = <String>[];
  var end = digits.length;
  while (end > size) {
    out.insert(0, digits.substring(end - size, end));
    end -= size;
  }
  out.insert(0, digits.substring(0, end));
  return out.join(',');
}

/// The largest amount a single line may hold, in major units. An agency
/// invoice is thousands, not trillions; the cap stops a slipped finger and
/// keeps intermediate products inside an `int` on every platform.
const int maxAmountMajor = 1000000000;

/// Reads a typed amount in [currency] and returns it in that currency's minor
/// units, or `null` when the text is not a number this app will accept.
///
/// Accepts `1234`, `1,234.50`, `$1,234.50`, `₱1234`, ` 1 234.5 `. Rejects a
/// fraction longer than the currency allows rather than rounding it quietly:
/// typing `1.555` for USD is a typo, and silently making it `1.56` hides the
/// typo inside an invoice total. For a zero-decimal currency such as JPY any
/// fraction at all is rejected.
int? parseMinor(String raw, Currency currency) {
  var s = raw.trim();
  if (s.isEmpty) return null;
  var negative = false;
  if (s.startsWith('-')) {
    negative = true;
    s = s.substring(1).trim();
  }
  // Strip a leading symbol or code, however the user typed it.
  for (final marker in <String>[currency.symbol.trim(), currency.code]) {
    if (marker.isNotEmpty && s.toUpperCase().startsWith(marker.toUpperCase())) {
      s = s.substring(marker.length).trim();
      break;
    }
  }
  s = s.replaceAll(',', '').replaceAll(' ', '').replaceAll(' ', '');
  if (s.isEmpty) return null;

  final match = RegExp(r'^(\d+)(?:\.(\d+))?$').firstMatch(s);
  if (match == null) return null;
  final fracText = match.group(2);
  if (fracText != null && fracText.length > currency.exponent) return null;

  final major = int.tryParse(match.group(1)!);
  if (major == null || major > maxAmountMajor) return null;
  final frac = fracText == null
      ? 0
      : int.parse(fracText.padRight(currency.exponent, '0'));
  final minor = major * currency.minorPerMajor + frac;
  return negative ? -minor : minor;
}

/// Convenience: parse straight into a [Money].
Money? parseMoney(String raw, Currency currency) {
  final minor = parseMinor(raw, currency);
  return minor == null ? null : Money(minor, currency);
}

/// Integer division of [numerator] by [denominator], rounded half away from
/// zero - the "round half up" every invoice and every bank statement uses.
///
/// [BigInt] because the intermediate product of an amount, an FX rate and two
/// powers of ten overflows the 53-bit integers Dart has when compiled to
/// JavaScript. Conversions happen per line, not per frame, so the cost of
/// exact arithmetic is not worth trading away.
int divRoundHalfUp(BigInt numerator, BigInt denominator) {
  if (denominator == BigInt.zero) {
    throw ArgumentError('division by zero');
  }
  final negative = (numerator.isNegative) != (denominator.isNegative);
  final n = numerator.abs();
  final d = denominator.abs();
  final q = n ~/ d;
  final doubled = (n % d) * BigInt.two;
  final rounded = doubled >= d ? q + BigInt.one : q;
  return (negative ? -rounded : rounded).toInt();
}

/// Adds amounts that are all in the same currency.
///
/// Throws on an empty list rather than inventing a currency for the zero, and
/// throws on a mixed list - use `FxBook.totalIn` to add across currencies,
/// which forces the caller to supply the rate each conversion used.
Money sumMoney(Iterable<Money> amounts) {
  final it = amounts.iterator;
  if (!it.moveNext()) {
    throw ArgumentError('cannot sum an empty list: no currency to return');
  }
  var total = it.current;
  while (it.moveNext()) {
    total += it.current;
  }
  return total;
}
