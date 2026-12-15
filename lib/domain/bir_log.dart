/// The peso income log a Philippine VA agency has to be able to produce.
///
/// Two decisions shape this file, and both are deliberate.
///
/// **Income is recognised when the money lands, not when the invoice is
/// raised.** Percentage tax and VAT in the Philippines are stated on *gross
/// receipts*, so the log is built from [Payout]s, and an invoice that has been
/// sent but not paid is shown separately as "not income yet". An accrual view
/// is a different report and this app does not pretend to produce one.
///
/// **Every rate and threshold is a parameter the user sets.** Rates, the VAT
/// registration threshold and the allowance under the optional flat rate all
/// change by statute, and an app that hard-codes them is wrong the day they
/// move. [TaxSettings] carries the agency's current figures, the UI labels
/// them "check current rules", and the log shows which figures were used.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'client.dart';
import 'invoice.dart';
import 'money.dart';
import 'payout.dart';

/// A calendar quarter, which is what the BIR's quarterly returns are keyed to
/// for a taxpayer on a calendar year.
class TaxQuarter implements Comparable<TaxQuarter> {
  const TaxQuarter(this.year, this.quarter)
    : assert(quarter >= 1 && quarter <= 4);

  factory TaxQuarter.of(DateTime date) =>
      TaxQuarter(date.year, ((date.month - 1) ~/ 3) + 1);

  final int year;

  /// 1 to 4.
  final int quarter;

  DateTime get start => DateTime(year, (quarter - 1) * 3 + 1, 1);

  /// The first instant of the following quarter.
  DateTime get end => quarter == 4
      ? DateTime(year + 1, 1, 1)
      : DateTime(year, quarter * 3 + 1, 1);

  bool contains(DateTime date) => !date.isBefore(start) && date.isBefore(end);

  String get label => 'Q$quarter $year';

  @override
  int compareTo(TaxQuarter other) => year == other.year
      ? quarter.compareTo(other.quarter)
      : year.compareTo(other.year);

  @override
  bool operator ==(Object other) =>
      other is TaxQuarter && other.year == year && other.quarter == quarter;

  @override
  int get hashCode => Object.hash(year, quarter);

  @override
  String toString() => label;
}

/// The agency's own tax parameters.
///
/// Nothing here is a fact the app asserts. Each field is the figure the owner
/// or their accountant entered, and the log prints them so a reader can see
/// what was applied.
class TaxSettings {
  const TaxSettings({
    this.registeredName = '',
    this.tin = '',
    this.rdo = '',
    this.vatRegistered = false,
    this.vatThresholdMinor = 300000000,
    this.percentageTaxBasisPoints = 300,
    this.flatRateBasisPoints = 800,
    this.flatRateAllowanceMinor = 25000000,
  });

  /// Name and TIN as registered with the BIR, for the log header. Blank until
  /// the owner fills them in; the app never invents them.
  final String registeredName;
  final String tin;

  /// Revenue District Office, free text.
  final String rdo;

  /// Whether the agency is VAT-registered. Changes which totals are
  /// highlighted, nothing else.
  final bool vatRegistered;

  /// Gross receipts above which VAT registration becomes compulsory, in
  /// centavos. Default ₱3,000,000 - the figure introduced by RA 10963
  /// (the TRAIN law). Editable: check the current rules.
  final int vatThresholdMinor;

  /// Percentage tax rate in basis points (hundredths of a percent). Default
  /// 300 = 3.00%, the rate under Section 116 of the NIRC; it was temporarily
  /// lowered and then restored, so this is editable on purpose.
  final int percentageTaxBasisPoints;

  /// The optional flat rate on gross receipts, in basis points. Default
  /// 800 = 8.00%, the option TRAIN gave self-employed individuals and
  /// professionals in place of the graduated rates and percentage tax.
  final int flatRateBasisPoints;

  /// The allowance deducted before the flat rate, in centavos. Default
  /// ₱250,000. Editable: check the current rules.
  final int flatRateAllowanceMinor;

  Money get vatThreshold => Money(vatThresholdMinor, Currency.home);
  Money get flatRateAllowance => Money(flatRateAllowanceMinor, Currency.home);

  /// `3.00%`
  static String rateText(int basisPoints) =>
      '${basisPoints ~/ 100}.${(basisPoints % 100).toString().padLeft(2, '0')}%';

  /// Applies a basis-point rate to an amount, rounded half up, in centavos.
  static Money applyRate(Money base, int basisPoints) => Money(
    divRoundHalfUp(
      BigInt.from(base.minor) * BigInt.from(basisPoints),
      BigInt.from(10000),
    ),
    base.currency,
  );

  TaxSettings copyWith({
    String? registeredName,
    String? tin,
    String? rdo,
    bool? vatRegistered,
    int? vatThresholdMinor,
    int? percentageTaxBasisPoints,
    int? flatRateBasisPoints,
    int? flatRateAllowanceMinor,
  }) => TaxSettings(
    registeredName: registeredName ?? this.registeredName,
    tin: tin ?? this.tin,
    rdo: rdo ?? this.rdo,
    vatRegistered: vatRegistered ?? this.vatRegistered,
    vatThresholdMinor: vatThresholdMinor ?? this.vatThresholdMinor,
    percentageTaxBasisPoints:
        percentageTaxBasisPoints ?? this.percentageTaxBasisPoints,
    flatRateBasisPoints: flatRateBasisPoints ?? this.flatRateBasisPoints,
    flatRateAllowanceMinor:
        flatRateAllowanceMinor ?? this.flatRateAllowanceMinor,
  );

  Map<String, Object?> toJson() => {
    'registeredName': registeredName,
    'tin': tin,
    'rdo': rdo,
    'vatRegistered': vatRegistered,
    'vatThresholdMinor': vatThresholdMinor,
    'percentageTaxBasisPoints': percentageTaxBasisPoints,
    'flatRateBasisPoints': flatRateBasisPoints,
    'flatRateAllowanceMinor': flatRateAllowanceMinor,
  };

  static TaxSettings fromJson(Object? json) {
    if (json is! Map) return const TaxSettings();
    int intOr(String key, int fallback) {
      final v = json[key];
      return v is int && v >= 0 ? v : fallback;
    }

    return TaxSettings(
      registeredName: json['registeredName'] as String? ?? '',
      tin: json['tin'] as String? ?? '',
      rdo: json['rdo'] as String? ?? '',
      vatRegistered: json['vatRegistered'] as bool? ?? false,
      vatThresholdMinor: intOr('vatThresholdMinor', 300000000),
      percentageTaxBasisPoints: intOr('percentageTaxBasisPoints', 300),
      flatRateBasisPoints: intOr('flatRateBasisPoints', 800),
      flatRateAllowanceMinor: intOr('flatRateAllowanceMinor', 25000000),
    );
  }
}

/// One line of the income log: one receipt of money, in pesos, with the
/// foreign amount and the rate that produced it still attached.
class IncomeRow {
  const IncomeRow({
    required this.receivedAt,
    required this.clientName,
    required this.channel,
    required this.foreign,
    required this.fee,
    required this.rateText,
    required this.home,
    required this.confirmed,
    required this.invoiceNumbers,
    required this.zeroRatedVat,
    required this.reference,
  });

  final DateTime receivedAt;
  final String clientName;
  final PayoutChannel channel;

  /// What the client sent, in their currency. Equal to [home] when the payment
  /// arrived in pesos.
  final Money foreign;

  /// The provider's fee, in the sending currency.
  final Money fee;

  /// The rate applied, as it was typed, or `-` for a peso receipt.
  final String rateText;

  /// Pesos recognised.
  final Money home;

  /// True when [home] was copied off a statement rather than computed from the
  /// stated fee and rate.
  final bool confirmed;

  /// The invoices this receipt settles.
  final List<String> invoiceNumbers;

  /// Whether the owner marked this client's services VAT zero-rated.
  final bool zeroRatedVat;

  final String reference;

  TaxQuarter get quarter => TaxQuarter.of(receivedAt);
}

/// One quarter's gross receipts, and the tax figures that follow from the
/// agency's own parameters.
class QuarterSummary {
  const QuarterSummary({
    required this.quarter,
    required this.receipts,
    required this.grossReceipts,
    required this.zeroRated,
    required this.unconfirmed,
    required this.settings,
  });

  final TaxQuarter quarter;

  /// How many receipts fell in the quarter.
  final int receipts;

  /// Gross receipts in pesos.
  final Money grossReceipts;

  /// The part of [grossReceipts] from clients the owner marked zero-rated.
  final Money zeroRated;

  /// The part of [grossReceipts] that is the app's arithmetic rather than a
  /// figure off a statement. Shown because a return should not be filed off
  /// estimates.
  final Money unconfirmed;

  final TaxSettings settings;

  /// Percentage tax at the rate the owner entered. Arithmetic on the owner's
  /// own figures, not advice.
  Money get percentageTaxIfApplicable =>
      TaxSettings.applyRate(grossReceipts, settings.percentageTaxBasisPoints);

  bool get hasUnconfirmed => unconfirmed.isPositive;
}

/// The whole income log, built from payouts.
class IncomeLog {
  const IncomeLog({
    required this.rows,
    required this.settings,
    required this.invoicedNotYetReceived,
    required this.missingRateCount,
  });

  /// Newest receipt first.
  final List<IncomeRow> rows;

  final TaxSettings settings;

  /// Invoices sent but not settled, converted to pesos at the rate on the
  /// invoice. **Not income** on a receipts basis; shown so the owner can see
  /// what is still out there without it landing in a return.
  final Money invoicedNotYetReceived;

  /// How many payouts could not be converted because no rate was recorded.
  /// Those payouts are absent from every peso total, and the UI says so.
  final int missingRateCount;

  Money get grossReceipts {
    var sum = Money.zero(Currency.home);
    for (final r in rows) {
      sum += r.home;
    }
    return sum;
  }

  /// Gross receipts inside [quarter].
  QuarterSummary summaryFor(TaxQuarter quarter) {
    var gross = Money.zero(Currency.home);
    var zeroRated = Money.zero(Currency.home);
    var unconfirmed = Money.zero(Currency.home);
    var count = 0;
    for (final r in rows) {
      if (!quarter.contains(r.receivedAt)) continue;
      count++;
      gross += r.home;
      if (r.zeroRatedVat) zeroRated += r.home;
      if (!r.confirmed) unconfirmed += r.home;
    }
    return QuarterSummary(
      quarter: quarter,
      receipts: count,
      grossReceipts: gross,
      zeroRated: zeroRated,
      unconfirmed: unconfirmed,
      settings: settings,
    );
  }

  /// Every quarter that has a receipt in it, newest first.
  List<TaxQuarter> get quarters {
    final seen = <TaxQuarter>{for (final r in rows) r.quarter};
    final list = seen.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  /// Gross receipts in the twelve months ending at [end] - the window the VAT
  /// registration threshold is tested against.
  Money rolling12Months(DateTime end) {
    final from = DateTime(end.year - 1, end.month, end.day);
    var sum = Money.zero(Currency.home);
    for (final r in rows) {
      if (r.receivedAt.isBefore(from) || r.receivedAt.isAfter(end)) continue;
      sum += r.home;
    }
    return sum;
  }

  /// How close the rolling twelve months is to the owner's VAT threshold, in
  /// whole percent. Over 100 means the threshold has been passed.
  int thresholdPercent(DateTime end) {
    if (settings.vatThresholdMinor <= 0) return 0;
    return divRoundHalfUp(
      BigInt.from(rolling12Months(end).minor) * BigInt.from(100),
      BigInt.from(settings.vatThresholdMinor),
    );
  }

  /// The flat-rate figure on [grossReceipts] for a year: the rate the owner
  /// entered, applied to receipts above the allowance they entered.
  ///
  /// Arithmetic, not advice, and only meaningful for a taxpayer who has
  /// actually elected that option.
  Money flatRateOn(Money yearReceipts) {
    final taxable = yearReceipts - settings.flatRateAllowance;
    if (!taxable.isPositive) return Money.zero(Currency.home);
    return TaxSettings.applyRate(taxable, settings.flatRateBasisPoints);
  }

  /// Receipts in one calendar year.
  Money receiptsInYear(int year) {
    var sum = Money.zero(Currency.home);
    for (final r in rows) {
      if (r.receivedAt.year == year) sum += r.home;
    }
    return sum;
  }
}

/// Builds the income log from the agency's payouts and invoices.
IncomeLog buildIncomeLog({
  required Iterable<Payout> payouts,
  required Iterable<Invoice> invoices,
  required Iterable<Client> clients,
  required TaxSettings settings,
}) {
  final clientById = {for (final c in clients) c.id: c};
  final invoiceById = {for (final i in invoices) i.id: i};

  final rows = <IncomeRow>[];
  var missing = 0;
  for (final payout in payouts) {
    final income = payout.incomeHome;
    if (income == null) {
      missing++;
      continue;
    }
    final client = clientById[payout.clientId];
    rows.add(
      IncomeRow(
        receivedAt: payout.receivedAt,
        clientName: client?.name ?? 'Unknown client',
        channel: payout.channel,
        foreign: payout.gross,
        fee: payout.fee,
        rateText: payout.rate?.text ?? '-',
        home: income,
        confirmed: !payout.incomeIsEstimated,
        invoiceNumbers: [
          for (final a in payout.allocations)
            invoiceById[a.invoiceId]?.number ?? a.invoiceId,
        ],
        zeroRatedVat: client?.zeroRatedVat ?? false,
        reference: payout.reference,
      ),
    );
  }
  rows.sort((a, b) => b.receivedAt.compareTo(a.receivedAt));

  // What is invoiced and still open, at the rate on each invoice.
  final settlements = settlementsFor(invoices: invoices, payouts: payouts);
  var open = Money.zero(Currency.home);
  for (final s in settlements) {
    if (s.invoice.isCancelled || s.invoice.status == InvoiceStatus.draft) {
      continue;
    }
    if (!s.outstanding.isPositive) continue;
    if (s.outstanding.currency == Currency.home) {
      open += s.outstanding;
      continue;
    }
    for (final line in s.invoice.lines) {
      final rate = line.fxRate;
      if (rate == null) continue;
      open += rate.convert(s.outstanding);
      break;
    }
  }

  return IncomeLog(
    rows: rows,
    settings: settings,
    invoicedNotYetReceived: open,
    missingRateCount: missing,
  );
}
