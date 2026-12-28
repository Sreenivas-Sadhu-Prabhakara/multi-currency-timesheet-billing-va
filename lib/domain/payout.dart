/// Payouts: the money that actually arrived, and how it is matched back to
/// the invoices it was meant to settle.
///
/// This is where the hand reconciliation goes. A client sends $1,200 for a
/// $1,200 invoice; Wise takes a fee, converts at its own rate, and ₱66,142.37
/// lands in the bank. Three numbers differ from the invoice and each
/// difference has a different cause - a fee, an exchange rate, a rounding -
/// and the agency has to be able to say which is which, because only one of
/// them is a deductible expense and only the landed pesos are income.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'client.dart';
import 'fx.dart';
import 'invoice.dart';
import 'money.dart';

/// How much of a payout settles which invoice.
///
/// The amount is in the **invoice's** currency, which is also the payout's
/// currency - see [Payout.allocations].
class Allocation {
  const Allocation({required this.invoiceId, required this.amount});

  final String invoiceId;
  final Money amount;

  Map<String, Object?> toJson() => {
    'invoiceId': invoiceId,
    'amount': amount.toJson(),
  };

  static Allocation? fromJson(Object? json, Currency fallback) {
    if (json is! Map) return null;
    final invoiceId = json['invoiceId'];
    if (invoiceId is! String) return null;
    return Allocation(
      invoiceId: invoiceId,
      amount: Money.fromJson(json['amount'], fallback: fallback),
    );
  }
}

/// One receipt of money.
class Payout {
  const Payout({
    required this.id,
    required this.clientId,
    required this.receivedAt,
    required this.channel,
    required this.gross,
    required this.fee,
    required this.rate,
    this.creditedHome,
    this.allocations = const <Allocation>[],
    this.reference = '',
  });

  final String id;
  final String clientId;

  /// The date the money was credited: the cash view, and the date it counts
  /// for percentage tax and VAT only before `grossSalesRuleFrom` in bir_log.dart.
  final DateTime receivedAt;

  final PayoutChannel channel;

  /// What the client sent, in the currency they sent it in.
  final Money gross;

  /// What the provider took, in the same currency as [gross]. Zero when the
  /// client covered the fee.
  final Money fee;

  /// The rate the provider applied, copied off the receipt. `null` only for a
  /// payout that arrived in pesos already.
  final FxRate? rate;

  /// The pesos that actually landed, typed off the statement.
  ///
  /// Optional: enter it and the app reports the variance against what the
  /// stated fee and rate imply, which is how an unstated spread becomes
  /// visible. Leave it out and the app says the peso figure is computed, not
  /// confirmed.
  final Money? creditedHome;

  /// Which invoices this payout settles. Every amount is in [gross]'s
  /// currency, and the app only allows an allocation to an invoice raised in
  /// that same currency: a dollar invoice settled out of a peso transfer is
  /// two transactions, not one, and recording it as one hides the conversion.
  final List<Allocation> allocations;

  /// The transfer reference from the statement.
  final String reference;

  Currency get currency => gross.currency;

  /// What is left after the provider's fee, in the sending currency.
  Money get net => gross - fee;

  /// The pesos the stated fee and rate imply.
  ///
  /// `null` when a foreign payout has no rate on it - the app will not invent
  /// one.
  Money? get expectedHome {
    if (currency == Currency.home) return net;
    final r = rate;
    if (r == null) return null;
    return r.convert(net);
  }

  /// The pesos this payout counts as income: the figure off the statement when
  /// there is one, otherwise the computed one.
  Money? get incomeHome => creditedHome ?? expectedHome;

  /// True when [incomeHome] is the app's arithmetic rather than a number the
  /// user copied off a statement. Shown on screen and in the export, because
  /// a BIR log should say which figures were confirmed.
  bool get incomeIsEstimated => creditedHome == null;

  /// What the bank credited minus what the stated fee and rate imply.
  ///
  /// Positive means more pesos arrived than expected, negative means fewer -
  /// usually a spread the provider did not state separately, or a second fee
  /// taken on the peso side. `null` when either figure is missing.
  Money? get variance {
    final credited = creditedHome;
    final expected = expectedHome;
    if (credited == null || expected == null) return null;
    return credited - expected;
  }

  /// Total allocated to invoices, in the payout's currency.
  Money get allocated {
    var sum = Money.zero(currency);
    for (final a in allocations) {
      if (a.amount.currency != currency) continue;
      sum += a.amount;
    }
    return sum;
  }

  /// Gross not yet matched to an invoice. Negative is impossible by
  /// construction - [allocate] never over-allocates - but is reported rather
  /// than clamped, so a damaged document shows up instead of looking tidy.
  Money get unallocated => gross - allocated;

  bool get isFullyAllocated => unallocated.isZero;

  Payout copyWith({
    DateTime? receivedAt,
    PayoutChannel? channel,
    Money? gross,
    Money? fee,
    Object? rate = _unset,
    Object? creditedHome = _unset,
    List<Allocation>? allocations,
    String? reference,
  }) => Payout(
    id: id,
    clientId: clientId,
    receivedAt: receivedAt ?? this.receivedAt,
    channel: channel ?? this.channel,
    gross: gross ?? this.gross,
    fee: fee ?? this.fee,
    rate: rate == _unset ? this.rate : rate as FxRate?,
    creditedHome: creditedHome == _unset
        ? this.creditedHome
        : creditedHome as Money?,
    allocations: allocations ?? this.allocations,
    reference: reference ?? this.reference,
  );

  static const Object _unset = Object();

  Map<String, Object?> toJson() => {
    'id': id,
    'clientId': clientId,
    'receivedAt': receivedAt.toIso8601String(),
    'channel': channel.name,
    'gross': gross.toJson(),
    'fee': fee.toJson(),
    if (rate != null) 'rate': rate!.toJson(),
    if (creditedHome != null) 'creditedHome': creditedHome!.toJson(),
    'reference': reference,
    'allocations': allocations.map((a) => a.toJson()).toList(),
  };

  static Payout? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final clientId = json['clientId'];
    final receivedAt = DateTime.tryParse(json['receivedAt'] as String? ?? '');
    final grossJson = json['gross'];
    if (id is! String || clientId is! String || receivedAt == null) return null;
    if (grossJson is! Map) return null;
    final gross = Money.fromJson(grossJson, fallback: Currency.usd);
    return Payout(
      id: id,
      clientId: clientId,
      receivedAt: receivedAt,
      channel: PayoutChannel.fromName(json['channel']),
      gross: gross,
      fee: json['fee'] == null
          ? Money.zero(gross.currency)
          : Money.fromJson(json['fee'], fallback: gross.currency),
      rate: FxRate.fromJson(json['rate']),
      creditedHome: json['creditedHome'] == null
          ? null
          : Money.fromJson(json['creditedHome'], fallback: Currency.home),
      reference: json['reference'] as String? ?? '',
      allocations:
          storedList(json['allocations'])
              ?.map((a) => Allocation.fromJson(a, gross.currency))
              .whereType<Allocation>()
              .where((a) => a.amount.currency == gross.currency)
              .toList(growable: false) ??
          const <Allocation>[],
    );
  }
}

/// Where one invoice stands once the money is counted.
class Settlement {
  const Settlement({
    required this.invoice,
    required this.received,
    required this.homeReceived,
  });

  final Invoice invoice;

  /// Allocated to this invoice, in the invoice's currency.
  final Money received;

  /// The pesos recognised against this invoice: each allocation converted at
  /// *its own payout's* rate, which is the rate the bank actually used.
  /// `null` when a payout is missing its rate.
  final Money? homeReceived;

  Money get outstanding => invoice.total - received;

  bool get isSettled => !outstanding.isPositive;
  bool get isOverpaid => outstanding.isNegative;
  bool get isPartlyPaid => received.isPositive && outstanding.isPositive;
  bool get isUnpaid => received.isZero;

  /// What the invoice said it was worth in pesos, at the rate on the invoice.
  Money? get homeInvoiced => invoice.homeTotal;

  /// Pesos received minus pesos invoiced, once the invoice is fully settled.
  ///
  /// This is the real exchange difference the agency wears between raising the
  /// invoice and being paid - the number that has to be explained when the
  /// books show ₱66,142 against a ₱67,000 invoice. `null` while the invoice is
  /// still open, or when a rate is missing on either side.
  Money? get fxDifference {
    if (!isSettled) return null;
    final invoiced = homeInvoiced;
    final got = homeReceived;
    if (invoiced == null || got == null) return null;
    return got - invoiced;
  }

  /// `Paid`, `Part-paid`, `Open`, `Overpaid`, `Cancelled`.
  String get label {
    if (invoice.isCancelled) return 'Cancelled';
    if (isOverpaid) return 'Overpaid';
    if (isSettled) return 'Paid';
    if (isPartlyPaid) return 'Part-paid';
    return 'Open';
  }
}

/// Works out where each invoice stands, given every payout recorded.
///
/// Cancelled invoices keep their allocations - money that arrived against a
/// cancelled invoice is still money that arrived, and hiding it would leave
/// the peso income log short.
List<Settlement> settlementsFor({
  required Iterable<Invoice> invoices,
  required Iterable<Payout> payouts,
}) {
  final receivedBy = <String, List<(Money, FxRate?)>>{};
  for (final payout in payouts) {
    for (final a in payout.allocations) {
      (receivedBy[a.invoiceId] ??= <(Money, FxRate?)>[]).add((
        a.amount,
        payout.rate,
      ));
    }
  }

  return [
    for (final invoice in invoices)
      Settlement(
        invoice: invoice,
        received: _sumOrZero(
          receivedBy[invoice.id]?.map((p) => p.$1),
          invoice.currency,
        ),
        homeReceived: _homeOrNull(receivedBy[invoice.id], invoice.currency),
      ),
  ];
}

Money _sumOrZero(Iterable<Money>? amounts, Currency currency) {
  var sum = Money.zero(currency);
  for (final a in amounts ?? const <Money>[]) {
    if (a.currency != currency) continue;
    sum += a;
  }
  return sum;
}

Money? _homeOrNull(List<(Money, FxRate?)>? parts, Currency currency) {
  if (parts == null) return Money.zero(Currency.home);
  if (currency == Currency.home) {
    return _sumOrZero(parts.map((p) => p.$1), Currency.home);
  }
  try {
    return FxBook.totalIn(Currency.home, parts);
  } on ArgumentError {
    return null; // a payout with no rate on it: say so instead of guessing
  }
}

/// Spreads a payout over the open invoices it should settle, oldest first,
/// filling each one up to what it still owes and stopping when the payout runs
/// out.
///
/// Oldest first is how a client who pays "the outstanding balance" means it to
/// be applied, and it is the only ordering that does not need a judgement
/// call. Anything left over stays unallocated and visible rather than being
/// pushed onto the newest invoice - an unexplained surplus is usually a second
/// invoice the agency has not raised yet.
///
/// Only invoices in the payout's own currency are considered, and cancelled
/// invoices are skipped.
List<Allocation> allocate({
  required Payout payout,
  required Iterable<Settlement> settlements,
}) {
  final open =
      settlements
          .where((s) => s.invoice.clientId == payout.clientId)
          .where((s) => s.invoice.currency == payout.currency)
          .where((s) => !s.invoice.isCancelled)
          .where((s) => s.outstanding.isPositive)
          .toList()
        ..sort((a, b) => a.invoice.issuedAt.compareTo(b.invoice.issuedAt));

  var left = payout.gross;
  final out = <Allocation>[];
  for (final s in open) {
    if (!left.isPositive) break;
    final take = left < s.outstanding ? left : s.outstanding;
    out.add(Allocation(invoiceId: s.invoice.id, amount: take));
    left -= take;
  }
  return out;
}

/// What a channel cost over a period, so the agency can see whether Wise or
/// Payoneer is actually cheaper for them - fees and the unstated spread
/// together, which is the only comparison that means anything.
class ChannelCost {
  const ChannelCost({
    required this.channel,
    required this.payouts,
    required this.feesHome,
    required this.varianceHome,
    required this.receivedHome,
  });

  final PayoutChannel channel;
  final int payouts;

  /// Stated fees, converted to pesos at each payout's own rate.
  final Money feesHome;

  /// The sum of the variances: what landed minus what the stated fee and rate
  /// implied. Negative is money quietly lost to a spread.
  final Money varianceHome;

  /// Pesos recognised through this channel.
  final Money receivedHome;

  /// Fees plus adverse variance, as a share of gross, in hundredths of a
  /// percent. `null` when nothing came through the channel.
  int? get costBasisPoints {
    final denominator = receivedHome.minor - feesHome.minor;
    if (denominator <= 0) return null;
    final cost = feesHome.minor - varianceHome.minor;
    return divRoundHalfUp(
      BigInt.from(cost) * BigInt.from(10000),
      BigInt.from(denominator),
    );
  }

  /// `1.42%`, or `-`.
  String get costText {
    final bp = costBasisPoints;
    if (bp == null) return '-';
    final sign = bp < 0 ? '-' : '';
    final abs = bp.abs();
    return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}%';
  }
}

/// Totals each channel's real cost over [payouts].
///
/// Payouts with no rate on them are counted in [ChannelCost.payouts] but
/// contribute nothing to the money columns, because converting them would mean
/// inventing a rate.
List<ChannelCost> channelCosts(Iterable<Payout> payouts) {
  final byChannel = <PayoutChannel, List<Payout>>{};
  for (final p in payouts) {
    (byChannel[p.channel] ??= <Payout>[]).add(p);
  }
  final out = <ChannelCost>[];
  byChannel.forEach((channel, list) {
    var fees = Money.zero(Currency.home);
    var variance = Money.zero(Currency.home);
    var received = Money.zero(Currency.home);
    for (final p in list) {
      final income = p.incomeHome;
      if (income != null) received += income;
      final r = p.rate;
      if (p.fee.isPositive) {
        // A foreign fee with no rate on its payout is left out rather than
        // added at a rate the app would have to invent.
        if (p.fee.currency == Currency.home) {
          fees += p.fee;
        } else if (r != null) {
          fees += r.convert(p.fee);
        }
      }
      final v = p.variance;
      if (v != null) variance += v;
    }
    out.add(
      ChannelCost(
        channel: channel,
        payouts: list.length,
        feesHome: fees,
        varianceHome: variance,
        receivedHome: received,
      ),
    );
  });
  out.sort((a, b) => b.receivedHome.minor.compareTo(a.receivedHome.minor));
  return out;
}
