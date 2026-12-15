/// A client and the terms the agency agreed with them.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'money.dart';
import 'timesheet.dart';

/// How the money comes in. The channel matters because each one takes its own
/// cut and gives its own rate, and the reconciliation reports the difference
/// per channel.
enum PayoutChannel {
  wise('Wise'),
  payoneer('Payoneer'),
  gcash('GCash'),
  paypal('PayPal'),
  bankTransfer('Bank transfer'),
  other('Other');

  const PayoutChannel(this.label);

  final String label;

  /// True for the channels that are Philippine e-money rather than a bank
  /// account. Section 108(B)(2) of the NIRC asks for foreign-currency
  /// receipts to be accounted for under BSP rules, so the app keeps the
  /// channel on the record and says which ones are e-wallets.
  bool get isEWallet => this == PayoutChannel.gcash;

  static PayoutChannel fromName(Object? name) {
    for (final v in PayoutChannel.values) {
      if (v.name == name) return v;
    }
    return PayoutChannel.other;
  }
}

/// One client of the agency.
class Client {
  const Client({
    required this.id,
    required this.name,
    required this.hourlyRate,
    this.increment = BillingIncrement.perQuarterHour,
    this.rounding = IncrementRounding.nearest,
    this.channel = PayoutChannel.wise,
    this.country = '',
    this.zeroRatedVat = true,
    this.archived = false,
  });

  final String id;
  final String name;

  /// The agreed rate per hour, in the currency the client is billed in. The
  /// currency of this [Money] *is* the client's billing currency - there is no
  /// second field that could disagree with it.
  final Money hourlyRate;

  final BillingIncrement increment;
  final IncrementRounding rounding;

  /// Where this client's money usually arrives. A payout can override it.
  final PayoutChannel channel;

  /// Free text, for the invoice header.
  final String country;

  /// Whether the owner has decided this client's work is VAT zero-rated
  /// (services to a client doing business abroad, paid in foreign currency).
  /// The app records the decision and totals it; it does not make it.
  final bool zeroRatedVat;

  final bool archived;

  Currency get currency => hourlyRate.currency;

  /// The amount this client owes for [workedSeconds] of work, after their
  /// rounding rule.
  ///
  /// Exact integer arithmetic throughout:
  /// `rate.minor x billable seconds / 3600`, rounded half up once, at the end.
  /// Multiplying a decimal hours figure by a rate would round twice and the
  /// invoice would not add up to the sum of its lines.
  Money chargeFor(int workedSeconds) {
    final billable = roundToIncrement(workedSeconds, increment, rounding);
    final minor = divRoundHalfUp(
      BigInt.from(hourlyRate.minor) * BigInt.from(billable),
      BigInt.from(3600),
    );
    return Money(minor, currency);
  }

  /// The seconds this client is billed for, after their rounding rule.
  int billableSeconds(int workedSeconds) =>
      roundToIncrement(workedSeconds, increment, rounding);

  Client copyWith({
    String? name,
    Money? hourlyRate,
    BillingIncrement? increment,
    IncrementRounding? rounding,
    PayoutChannel? channel,
    String? country,
    bool? zeroRatedVat,
    bool? archived,
  }) => Client(
    id: id,
    name: name ?? this.name,
    hourlyRate: hourlyRate ?? this.hourlyRate,
    increment: increment ?? this.increment,
    rounding: rounding ?? this.rounding,
    channel: channel ?? this.channel,
    country: country ?? this.country,
    zeroRatedVat: zeroRatedVat ?? this.zeroRatedVat,
    archived: archived ?? this.archived,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'rate': hourlyRate.toJson(),
    'increment': increment.name,
    'rounding': rounding.name,
    'channel': channel.name,
    'country': country,
    'zeroRatedVat': zeroRatedVat,
    'archived': archived,
  };

  static Client? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    if (id is! String || name is! String) return null;
    return Client(
      id: id,
      name: name,
      hourlyRate: Money.fromJson(json['rate'], fallback: Currency.usd),
      increment: BillingIncrement.fromName(
        json['increment'],
        fallback: BillingIncrement.perQuarterHour,
      ),
      rounding: IncrementRounding.fromName(json['rounding']),
      channel: PayoutChannel.fromName(json['channel']),
      country: json['country'] as String? ?? '',
      zeroRatedVat: json['zeroRatedVat'] as bool? ?? true,
      archived: json['archived'] as bool? ?? false,
    );
  }
}
