/// Exchange rates, as recorded by the person who was paid.
///
/// Two rules shape this file.
///
/// **A rate is never fetched.** This app makes no network calls. Every rate
/// here was typed in or imported from a statement the agency already has - the
/// Wise transfer receipt, the Payoneer payment detail, the GCash cash-in SMS,
/// or the BSP reference rate the owner looked up. A rate that an app invented
/// in the background cannot be defended to a client or to the BIR; a rate
/// copied off the receipt that paid the invoice can.
///
/// **A rate is stored on the thing it converted.** Each invoice line and each
/// payout keeps the exact rate used, so re-opening a document two years later
/// reproduces the same pesos to the centavo. Rates are never looked up again
/// at display time.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'money.dart';

/// One exchange rate, stored exactly.
///
/// The rate is held as an integer [scaled] with an explicit number of decimal
/// [scale] digits, not as a `double`: `56.2345` is `scaled: 562345,
/// scale: 4`, which is the same number on every machine forever. The rate
/// reads "one major unit of [base] buys `scaled / 10^scale` major units of
/// [quote]" - the way every remittance receipt states it.
class FxRate {
  const FxRate({
    required this.base,
    required this.quote,
    required this.scaled,
    required this.scale,
    required this.asOf,
    this.source = '',
  }) : assert(scaled > 0, 'a rate must be positive'),
       assert(scale >= 0 && scale <= 10, 'rate scale out of range');

  /// The currency being sold - the currency the client paid in.
  final Currency base;

  /// The currency being bought - pesos, on nearly every line in this app.
  final Currency quote;

  /// The rate's digits with the decimal point removed.
  final int scaled;

  /// How many of [scaled]'s digits are after the decimal point.
  final int scale;

  /// The date the rate applied. Kept because a rate without a date cannot be
  /// checked against anything.
  final DateTime asOf;

  /// Where the number came from, in the user's words: "Wise receipt #123",
  /// "Payoneer statement", "BSP reference rate". Free text on purpose; the app
  /// cannot verify it and does not pretend to.
  final String source;

  /// An identity rate, for a line already in the home currency.
  factory FxRate.identity(Currency currency, DateTime asOf) => FxRate(
    base: currency,
    quote: currency,
    scaled: 1,
    scale: 0,
    asOf: asOf,
    source: 'same currency',
  );

  bool get isIdentity => base == quote;

  /// Reads a rate typed as text, e.g. `56.2345`. Returns `null` for anything
  /// that is not a positive decimal with at most ten decimal places.
  ///
  /// The scale comes from what the user typed: `56.25` is stored as scale 2,
  /// `56.2500` as scale 4. They are the same number, and both reproduce
  /// exactly; keeping the typed form means the invoice shows the rate as it
  /// appears on the receipt.
  static FxRate? parse(
    String raw, {
    required Currency base,
    required Currency quote,
    required DateTime asOf,
    String source = '',
  }) {
    final s = raw.trim().replaceAll(',', '');
    final match = RegExp(r'^(\d+)(?:\.(\d{1,10}))?$').firstMatch(s);
    if (match == null) return null;
    final whole = match.group(1)!;
    final frac = match.group(2) ?? '';
    final digits = int.tryParse('$whole$frac');
    if (digits == null || digits <= 0) return null;
    return FxRate(
      base: base,
      quote: quote,
      scaled: digits,
      scale: frac.length,
      asOf: asOf,
      source: source,
    );
  }

  /// `56.2345` - the rate as it was typed, never re-rounded.
  String get text {
    if (scale == 0) return '$scaled';
    final s = scaled.toString().padLeft(scale + 1, '0');
    final cut = s.length - scale;
    return '${s.substring(0, cut)}.${s.substring(cut)}';
  }

  /// `1 USD = 56.2345 PHP`.
  String get sentence => '1 ${base.code} = $text ${quote.code}';

  /// Converts [amount] into [quote], rounding half away from zero at the
  /// target currency's own exponent.
  ///
  /// The whole computation is one exact rational:
  ///
  /// ```text
  ///                 amount.minor x scaled x 10^quote.exponent
  /// quote.minor  =  -----------------------------------------
  ///                       10^(base.exponent + scale)
  /// ```
  ///
  /// Both exponents appear because the minor units at the two ends of the
  /// conversion are different sizes. JPY 50,000 (exponent 0, so 50000 minor
  /// units) at 0.38 PHP to the yen is PHP 19,000.00 - 1,900,000 centavos, not
  /// 19,000 - and only the `10^quote.exponent` factor gets that right.
  /// Rounding happens exactly once, at the end.
  Money convert(Money amount) {
    if (amount.currency != base) {
      throw ArgumentError(
        'rate converts ${base.code}, not ${amount.currency.code}',
      );
    }
    if (isIdentity) return amount;
    final numerator =
        BigInt.from(amount.minor) *
        BigInt.from(scaled) *
        bigPow10(quote.exponent);
    final denominator = bigPow10(base.exponent + scale);
    return Money(divRoundHalfUp(numerator, denominator), quote);
  }

  /// The same rate written the other way round - what one [quote] unit buys in
  /// [base]. Used only for display; a conversion always uses the stored
  /// direction, so inverting never enters the arithmetic.
  String get inverseText {
    final numerator = bigPow10(scale + 6);
    final value = divRoundHalfUp(numerator, BigInt.from(scaled));
    final s = value.toString().padLeft(7, '0');
    final cut = s.length - 6;
    return '${s.substring(0, cut)}.${s.substring(cut)}'.replaceFirst(
      RegExp(r'0+$'),
      '',
    );
  }

  FxRate copyWith({int? scaled, int? scale, DateTime? asOf, String? source}) =>
      FxRate(
        base: base,
        quote: quote,
        scaled: scaled ?? this.scaled,
        scale: scale ?? this.scale,
        asOf: asOf ?? this.asOf,
        source: source ?? this.source,
      );

  @override
  bool operator ==(Object other) =>
      other is FxRate &&
      other.base == base &&
      other.quote == quote &&
      other.scaled == scaled &&
      other.scale == scale &&
      other.asOf == asOf &&
      other.source == source;

  @override
  int get hashCode => Object.hash(base, quote, scaled, scale, asOf, source);

  @override
  String toString() => sentence;

  Map<String, Object?> toJson() => {
    'base': base.code,
    'quote': quote.code,
    'scaled': scaled,
    'scale': scale,
    'asOf': asOf.toIso8601String(),
    'source': source,
  };

  /// Reads a stored rate. Returns `null` when the document is damaged, so the
  /// caller can show "rate missing" instead of converting at a made-up rate.
  static FxRate? fromJson(Object? json) {
    if (json is! Map) return null;
    final scaled = json['scaled'];
    final scale = json['scale'];
    final asOf = DateTime.tryParse(json['asOf'] as String? ?? '');
    if (scaled is! int || scale is! int || asOf == null) return null;
    if (scaled <= 0 || scale < 0 || scale > 10) return null;
    final base = json['base'];
    final quote = json['quote'];
    if (base is! String || quote is! String) return null;
    try {
      return FxRate(
        base: Currency.fromCode(base),
        quote: Currency.fromCode(quote),
        scaled: scaled,
        scale: scale,
        asOf: asOf,
        source: json['source'] as String? ?? '',
      );
    } on ArgumentError {
      return null;
    }
  }
}

/// The agency's book of rates: the latest rate typed in for each currency
/// pair, offered as the default when a new invoice or payout is raised.
///
/// This is a convenience for data entry only. Once a line is saved it carries
/// its own copy of the rate, and changing the book never changes a line that
/// was already written - the test suite pins that down.
class FxBook {
  const FxBook(this.rates);

  const FxBook.empty() : rates = const <FxRate>[];

  /// Newest first within a pair; order across pairs does not matter.
  final List<FxRate> rates;

  /// The most recent rate recorded for `base -> quote`, or `null`.
  FxRate? latestFor(Currency base, {Currency quote = Currency.home}) {
    if (base == quote) return null;
    FxRate? best;
    for (final r in rates) {
      if (r.base != base || r.quote != quote) continue;
      if (best == null || r.asOf.isAfter(best.asOf)) best = r;
    }
    return best;
  }

  /// The rate that was current on [on], i.e. the newest rate dated on or
  /// before that day. Falls back to [latestFor] when every stored rate is
  /// later than [on], because a rate from next week is better than none and
  /// the line records which rate it used either way.
  FxRate? asOfFor(
    Currency base,
    DateTime on, {
    Currency quote = Currency.home,
  }) {
    if (base == quote) return null;
    FxRate? best;
    for (final r in rates) {
      if (r.base != base || r.quote != quote) continue;
      if (r.asOf.isAfter(on)) continue;
      if (best == null || r.asOf.isAfter(best.asOf)) best = r;
    }
    return best ?? latestFor(base, quote: quote);
  }

  /// Adds or replaces a rate. One rate per pair per day: typing a correction
  /// for today overwrites today rather than stacking a second row.
  FxBook with_(FxRate rate) {
    final kept = rates
        .where(
          (r) =>
              r.base != rate.base ||
              r.quote != rate.quote ||
              !_sameDay(r.asOf, rate.asOf),
        )
        .toList();
    return FxBook([rate, ...kept]);
  }

  FxBook without(FxRate rate) =>
      FxBook(rates.where((r) => r != rate).toList(growable: false));

  /// Adds a mixed-currency list by converting each amount with the rate that
  /// was stored against it, then summing in [quote].
  ///
  /// Each amount brings its own rate; the book is not consulted. A `null` rate
  /// for a foreign amount throws rather than being skipped, because a total
  /// that quietly drops a line is worse than no total at all.
  static Money totalIn(
    Currency quote,
    Iterable<(Money, FxRate?)> amountsWithRates,
  ) {
    var total = Money.zero(quote);
    for (final (amount, rate) in amountsWithRates) {
      if (amount.currency == quote) {
        total += amount;
        continue;
      }
      if (rate == null) {
        throw ArgumentError(
          'no FX rate stored for ${amount.currency.code} ${amount.plain}: '
          'enter the rate from the payment receipt before totalling',
        );
      }
      total += rate.convert(amount);
    }
    return total;
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  List<Object?> toJson() => rates.map((r) => r.toJson()).toList();

  static FxBook fromJson(Object? json) {
    if (json is! List) return const FxBook.empty();
    return FxBook(
      json.map(FxRate.fromJson).whereType<FxRate>().toList(growable: false),
    );
  }
}
