/// The peso income log a Philippine VA agency has to be able to produce.
///
/// Two decisions shape this file, and both are deliberate.
///
/// **Percentage tax and VAT are counted on the rule of the date.** From
/// [grossSalesRuleFrom] (27 April 2024) the Ease of Paying Taxes Act states
/// both on *gross sales*: a service counts in the quarter it is billed, paid or
/// not. Before that day they were stated on *gross receipts*, so money counted
/// when it landed. The tax figures are built from [TaxableSale]s that follow
/// whichever rule the date falls under; the payout rows stay as the cash view,
/// and an invoice sent but not paid is "billed, not yet collected".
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

/// The first day percentage tax (Tax Code s. 116) and VAT (ss. 105-109) are
/// stated on gross sales rather than gross receipts, for services: Ease of
/// Paying Taxes Act, RA 11976, ss. 17, 18 and 24, applied from 27 April 2024 by
/// RR 3-2024. Source URLs: the rules table in README.md.
///
/// Invoices issued from this day count when billed. Money received before it
/// counts when it landed. Money received from it for an invoice issued before
/// it counts when collected: the VAT changeover in RR 3-2024; no source read
/// says the same for percentage tax, and the screen says so.
final DateTime grossSalesRuleFrom = DateTime(2024, 4, 27);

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

  /// Gross annual sales (gross receipts before [grossSalesRuleFrom]) above
  /// which VAT registration becomes compulsory, in centavos. Default
  /// ₱3,000,000 - the figure introduced by RA 10963 (the TRAIN law), Tax Code
  /// s. 109(CC). Editable: check the current rules.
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

/// How a [TaxableSale] came to count, which is the rule its date falls under.
enum SaleBasis {
  /// An invoice issued from [grossSalesRuleFrom]: counted when billed.
  billed('billed'),

  /// Money received before [grossSalesRuleFrom]: counted when it landed.
  collected('received'),

  /// Money received from [grossSalesRuleFrom] for an invoice issued before
  /// it: counted when collected, the VAT changeover.
  changeover('collected, old invoice'),

  /// Money received from [grossSalesRuleFrom] that no sent invoice accounts
  /// for: an advance, or work not billed yet. Not counted; the owner decides.
  unbilled('received, no invoice');

  const SaleBasis(this.label);

  final String label;

  bool get counts => this != SaleBasis.unbilled;
}

/// One amount in the base for percentage tax and VAT, dated by the rule that
/// applies to it.
class TaxableSale {
  const TaxableSale({
    required this.date,
    required this.clientName,
    required this.home,
    required this.basis,
    required this.document,
    required this.zeroRatedVat,
    required this.confirmed,
  });

  final DateTime date;
  final String clientName;

  /// Pesos: the invoice's own peso total when billed, the landed pesos when
  /// received.
  final Money home;
  final SaleBasis basis;

  /// The invoice number, or the invoices and reference of the payout.
  final String document;
  final bool zeroRatedVat;

  /// False when the pesos are the app's arithmetic on a payout rather than a
  /// figure off a statement. An invoice's peso total is its own record.
  final bool confirmed;

  TaxQuarter get quarter => TaxQuarter.of(date);
}

/// One quarter's gross sales, the money received in it, and the tax figures
/// that follow from the agency's own parameters.
class QuarterSummary {
  const QuarterSummary({
    required this.quarter,
    required this.receipts,
    required this.grossReceipts,
    required this.grossSales,
    required this.zeroRated,
    required this.unconfirmed,
    required this.changeover,
    required this.unbilled,
    required this.settings,
  });

  final TaxQuarter quarter;

  /// How many receipts fell in the quarter.
  final int receipts;

  /// Pesos received in the quarter: the cash view.
  final Money grossReceipts;

  /// The base for percentage tax and VAT: invoices billed in the quarter from
  /// [grossSalesRuleFrom], money received before it, and money collected on
  /// older invoices after it.
  final Money grossSales;

  /// The part of [grossSales] the owner marked zero-rated.
  final Money zeroRated;

  /// The part of [grossSales] that is the app's arithmetic rather than a
  /// figure off a statement. Shown because a return should not be filed off
  /// estimates.
  final Money unconfirmed;

  /// The part of [grossSales] collected on invoices issued before
  /// [grossSalesRuleFrom].
  final Money changeover;

  /// Money received in the quarter, from [grossSalesRuleFrom], that no sent
  /// invoice accounts for. Not in [grossSales].
  final Money unbilled;

  final TaxSettings settings;

  /// Percentage tax at the rate the owner entered, on [grossSales].
  /// Arithmetic on the owner's own figures, not advice.
  Money get percentageTaxIfApplicable =>
      TaxSettings.applyRate(grossSales, settings.percentageTaxBasisPoints);

  bool get hasUnconfirmed => unconfirmed.isPositive;

  /// True for a quarter inside the CREATE Act's 1% period when the owner's
  /// one rate is not 1%: the rate in Settings is applied to every quarter.
  bool get rateWasReduced =>
      quarter.start.isBefore(reducedRateUntil) &&
      quarter.end.isAfter(reducedRateFrom) &&
      settings.percentageTaxBasisPoints != reducedRateBasisPoints;
}

/// Tax Code s. 116 as amended by the CREATE Act (RA 11534): "effective July
/// 1, 2020 until June 30, 2023, the rates shall be one percent (1%)". Source:
/// lawphil.net, read 29 Dec 2026; see the rules table in README.md.
final DateTime reducedRateFrom = DateTime(2020, 7, 1);

/// The first day after the 1% period.
final DateTime reducedRateUntil = DateTime(2023, 7, 1);
const int reducedRateBasisPoints = 100;

/// The whole income log, built from payouts.
class IncomeLog {
  const IncomeLog({
    required this.rows,
    required this.settings,
    required this.invoicedNotYetReceived,
    required this.missingRateCount,
    this.sales = const <TaxableSale>[],
    this.missingInvoiceRateCount = 0,
  });

  /// Newest receipt first.
  final List<IncomeRow> rows;

  /// The base for percentage tax and VAT, newest first, including the
  /// [SaleBasis.unbilled] amounts that do not count.
  final List<TaxableSale> sales;

  /// Sent invoices from [grossSalesRuleFrom] that have a foreign line with no
  /// rate: absent from gross sales, and the UI says so.
  final int missingInvoiceRateCount;

  final TaxSettings settings;

  /// Invoices sent but not settled, converted to pesos at the rate on the
  /// invoice: billed, not yet collected. Those issued from
  /// [grossSalesRuleFrom] are already in gross sales.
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

  /// Gross sales and receipts inside [quarter].
  QuarterSummary summaryFor(TaxQuarter quarter) {
    final zero = Money.zero(Currency.home);
    var received = zero;
    var count = 0;
    for (final r in rows) {
      if (!quarter.contains(r.receivedAt)) continue;
      count++;
      received += r.home;
    }
    var gross = zero, zeroRated = zero, unconfirmed = zero;
    var changeover = zero, unbilled = zero;
    for (final s in sales) {
      if (!quarter.contains(s.date)) continue;
      if (!s.basis.counts) {
        unbilled += s.home;
        continue;
      }
      gross += s.home;
      if (s.zeroRatedVat) zeroRated += s.home;
      if (!s.confirmed) unconfirmed += s.home;
      if (s.basis == SaleBasis.changeover) changeover += s.home;
    }
    return QuarterSummary(
      quarter: quarter,
      receipts: count,
      grossReceipts: received,
      grossSales: gross,
      zeroRated: zeroRated,
      unconfirmed: unconfirmed,
      changeover: changeover,
      unbilled: unbilled,
      settings: settings,
    );
  }

  /// Every quarter with a receipt or a sale in it, newest first.
  List<TaxQuarter> get quarters {
    final seen = <TaxQuarter>{
      for (final r in rows) r.quarter,
      for (final s in sales) s.quarter,
    };
    final list = seen.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  /// Gross sales in the twelve months ending at [end] - the window the VAT
  /// registration threshold is tested against (Tax Code s. 109(CC)).
  Money rolling12Months(DateTime end) => _window(end, counted: true);

  /// Money received in the same twelve months that no sent invoice accounts
  /// for: not in [rolling12Months], and shown beside it so a book of payouts
  /// with no invoices cannot read as far below the threshold.
  Money unbilled12Months(DateTime end) => _window(end, counted: false);

  Money _window(DateTime end, {required bool counted}) {
    final from = DateTime(end.year - 1, end.month, end.day);
    var sum = Money.zero(Currency.home);
    for (final s in sales) {
      if (s.basis.counts != counted) continue;
      if (s.date.isBefore(from) || s.date.isAfter(end)) continue;
      sum += s.home;
    }
    return sum;
  }

  /// How close the rolling twelve months is to the owner's VAT threshold, in
  /// whole percent, rounded half up: 100 can still be under it, so use
  /// [thresholdPassed] to say whether it was passed.
  int thresholdPercent(DateTime end) =>
      percentOfThreshold(rolling12Months(end));

  /// [amount] as a whole percent of the owner's VAT threshold.
  int percentOfThreshold(Money amount) {
    if (settings.vatThresholdMinor <= 0) return 0;
    return divRoundHalfUp(
      BigInt.from(amount.minor) * BigInt.from(100),
      BigInt.from(settings.vatThresholdMinor),
    );
  }

  /// True only when [amount] is above the threshold: s. 109(CC) exempts sales
  /// that "do not exceed" it, so reaching it exactly is not passing it.
  bool passesThreshold(Money amount) =>
      settings.vatThresholdMinor > 0 &&
      amount.minor > settings.vatThresholdMinor;

  bool thresholdPassed(DateTime end) => passesThreshold(rolling12Months(end));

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

  final sales = <TaxableSale>[];
  var missingInvoiceRate = 0;
  bool sent(Invoice? i) => i != null && i.status == InvoiceStatus.sent;
  bool billedUnderNewRule(Invoice? i) =>
      sent(i) && !i!.issuedAt.isBefore(grossSalesRuleFrom);
  // What money received before the change paid towards each invoice, in the
  // invoice's currency. It counted when it landed, the rule then, so the
  // invoice counts only for the rest.
  final paidBeforeRule = <String, int>{};
  for (final p in payouts) {
    if (!p.receivedAt.isBefore(grossSalesRuleFrom)) continue;
    if (p.incomeHome == null) continue; // not counted anywhere yet
    for (final a in p.allocations) {
      if (a.amount.currency != p.currency) continue;
      paidBeforeRule[a.invoiceId] =
          (paidBeforeRule[a.invoiceId] ?? 0) + a.amount.minor;
    }
  }
  for (final inv in invoices) {
    if (!billedUnderNewRule(inv)) continue;
    final home = inv.homeTotal;
    if (home == null) {
      missingInvoiceRate++;
      continue;
    }
    final paid = paidBeforeRule[inv.id] ?? 0;
    final total = inv.total.minor;
    final left = paid >= total ? 0 : total - paid;
    final billed = paid <= 0 || total <= 0
        ? home.minor
        : divRoundHalfUp(
            BigInt.from(home.minor) * BigInt.from(left),
            BigInt.from(total),
          );
    if (paid > 0 && billed == 0) continue; // all of it counted when received
    final client = clientById[inv.clientId];
    sales.add(
      TaxableSale(
        date: inv.issuedAt,
        clientName: client?.name ?? 'Unknown client',
        home: Money(billed, Currency.home),
        basis: SaleBasis.billed,
        document: paid > 0
            ? '${inv.number} (less the part received before the change)'
            : inv.number,
        zeroRatedVat: inv.zeroRatedVat,
        confirmed: true,
      ),
    );
  }
  for (final payout in payouts) {
    final income = payout.incomeHome;
    if (income == null) continue; // counted in missingRateCount
    // Split the landed pesos in proportion to what each part of the payout
    // settles. The part paying an invoice billed under the new rule is
    // already in gross sales through that invoice.
    var viaInvoice = 0, oldInvoice = 0;
    for (final a in payout.allocations) {
      if (a.amount.currency != payout.currency) continue;
      final inv = invoiceById[a.invoiceId];
      if (billedUnderNewRule(inv)) {
        viaInvoice += a.amount.minor;
      } else if (sent(inv)) {
        oldInvoice += a.amount.minor;
      }
    }
    final whole = payout.gross.minor;
    var rest = whole - viaInvoice - oldInvoice;
    if (rest < 0) rest = 0;
    int share(int part) => whole <= 0
        ? 0
        : divRoundHalfUp(
            BigInt.from(income.minor) * BigInt.from(part),
            BigInt.from(whole),
          );
    // Cumulative shares, so the three parts always add up to the payout.
    final restHome = whole <= 0 ? income.minor : share(rest);
    final upToVia = whole <= 0 ? income.minor : share(rest + viaInvoice);
    final oldHome = income.minor - upToVia;

    final client = clientById[payout.clientId];
    final numbers = [
      for (final a in payout.allocations)
        invoiceById[a.invoiceId]?.number ?? a.invoiceId,
    ];
    final document = [
      ...numbers,
      if (payout.reference.isNotEmpty) payout.reference,
    ].join(' ');
    void add(int minor, SaleBasis basis) {
      if (minor == 0) return;
      sales.add(
        TaxableSale(
          date: payout.receivedAt,
          clientName: client?.name ?? 'Unknown client',
          home: Money(minor, Currency.home),
          basis: basis,
          document: document,
          zeroRatedVat: client?.zeroRatedVat ?? false,
          confirmed: !payout.incomeIsEstimated,
        ),
      );
    }

    if (payout.receivedAt.isBefore(grossSalesRuleFrom)) {
      // The receipts rule: all of it, whichever invoice it pays.
      add(income.minor, SaleBasis.collected);
    } else {
      add(oldHome, SaleBasis.changeover);
      add(restHome, SaleBasis.unbilled);
    }
  }
  sales.sort((a, b) => b.date.compareTo(a.date));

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
    sales: sales,
    missingInvoiceRateCount: missingInvoiceRate,
  );
}
