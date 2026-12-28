import 'package:flutter_test/flutter_test.dart';
import 'package:vatimesheet/domain/bir_log.dart';
import 'package:vatimesheet/domain/client.dart';
import 'package:vatimesheet/domain/fx.dart';
import 'package:vatimesheet/domain/invoice.dart';
import 'package:vatimesheet/domain/money.dart';
import 'package:vatimesheet/domain/payout.dart';

final Client northwind = const Client(
  id: 'c1',
  name: 'Northwind Ltd',
  hourlyRate: Money(2500, Currency.usd),
);

final Client local = const Client(
  id: 'c2',
  name: 'Manila Co',
  hourlyRate: Money(100000, Currency.php),
  zeroRatedVat: false,
);

FxRate usdRate(String text, DateTime asOf) =>
    FxRate.parse(text, base: Currency.usd, quote: Currency.php, asOf: asOf)!;

Payout payout({
  required String id,
  required DateTime at,
  int gross = 120000,
  int fee = 0,
  String? rateText = '56.25',
  int? credited,
  String clientId = 'c1',
  Currency currency = Currency.usd,
  PayoutChannel channel = PayoutChannel.wise,
  List<Allocation> allocations = const [],
}) => Payout(
  id: id,
  clientId: clientId,
  receivedAt: at,
  channel: channel,
  gross: Money(gross, currency),
  fee: Money(fee, currency),
  rate: currency == Currency.php || rateText == null
      ? null
      : FxRate.parse(rateText, base: currency, quote: Currency.php, asOf: at),
  creditedHome: credited == null ? null : Money(credited, Currency.php),
  allocations: allocations,
);

Invoice invoice(
  String id,
  String number,
  int cents,
  DateTime at, {
  InvoiceStatus status = InvoiceStatus.sent,
}) => Invoice(
  id: id,
  number: number,
  clientId: 'c1',
  currency: Currency.usd,
  issuedAt: at,
  status: status,
  lines: [
    InvoiceLine(
      description: 'Hours worked',
      billableSeconds: 3600,
      ratePerHour: Money(cents, Currency.usd),
      fxRate: usdRate('56.25', at),
    ),
  ],
);

IncomeLog log(
  List<Payout> payouts, {
  List<Invoice> invoices = const [],
  TaxSettings settings = const TaxSettings(),
}) => buildIncomeLog(
  payouts: payouts,
  invoices: invoices,
  clients: [northwind, local],
  settings: settings,
);

void main() {
  group('quarters', () {
    test('are the calendar quarters', () {
      expect(TaxQuarter.of(DateTime(2026, 1, 1)), const TaxQuarter(2026, 1));
      expect(TaxQuarter.of(DateTime(2026, 3, 31)), const TaxQuarter(2026, 1));
      expect(TaxQuarter.of(DateTime(2026, 4, 1)), const TaxQuarter(2026, 2));
      expect(TaxQuarter.of(DateTime(2026, 12, 31)), const TaxQuarter(2026, 4));
      expect(const TaxQuarter(2026, 2).label, 'Q2 2026');
    });

    test('know their own boundaries, including the end of the year', () {
      const q4 = TaxQuarter(2026, 4);
      expect(q4.start, DateTime(2026, 10, 1));
      expect(q4.end, DateTime(2027, 1, 1));
      expect(q4.contains(DateTime(2026, 12, 31, 23, 59)), isTrue);
      expect(q4.contains(DateTime(2027, 1, 1)), isFalse);
      expect(q4.contains(DateTime(2026, 9, 30)), isFalse);
    });

    test('sort oldest to newest', () {
      final list = [
        const TaxQuarter(2026, 1),
        const TaxQuarter(2025, 4),
        const TaxQuarter(2026, 3),
      ]..sort();
      expect(list.map((q) => q.label), ['Q4 2025', 'Q1 2026', 'Q3 2026']);
    });
  });

  group('the cash view: money received', () {
    test('a sent, unpaid invoice is not money received', () {
      final out = log(
        const [],
        invoices: [invoice('i1', '2026-001', 120000, DateTime(2026, 3, 14))],
      );
      expect(out.rows, isEmpty);
      expect(out.grossReceipts.isZero, isTrue);
      // 1,200 dollars at 56.25.
      expect(out.invoicedNotYetReceived.minor, 6750000);
    });

    test('a draft invoice is not even counted as outstanding', () {
      final out = log(
        const [],
        invoices: [
          invoice(
            'i1',
            '2026-001',
            120000,
            DateTime(2026, 3, 14),
            status: InvoiceStatus.draft,
          ),
        ],
      );
      expect(out.invoicedNotYetReceived.isZero, isTrue);
    });

    test('a payout becomes a row in the quarter it landed in', () {
      final out = log([
        payout(id: 'p1', at: DateTime(2026, 2, 10)),
        payout(id: 'p2', at: DateTime(2026, 5, 10)),
      ]);
      expect(out.rows.length, 2);
      expect(
        out.rows.first.receivedAt,
        DateTime(2026, 5, 10),
        reason: 'newest first',
      );
      expect(out.quarters, [
        const TaxQuarter(2026, 2),
        const TaxQuarter(2026, 1),
      ]);
      expect(out.summaryFor(const TaxQuarter(2026, 1)).receipts, 1);
      expect(out.summaryFor(const TaxQuarter(2026, 2)).receipts, 1);
      expect(out.summaryFor(const TaxQuarter(2026, 3)).receipts, 0);
    });

    test('a row carries the rate that produced its pesos', () {
      final out = log([
        payout(id: 'p1', at: DateTime(2026, 3, 14), rateText: '56.2345'),
      ]);
      final row = out.rows.single;
      expect(row.rateText, '56.2345');
      expect(row.foreign, const Money(120000, Currency.usd));
      expect(row.home.minor, 6748140, reason: '1200 at 56.2345');
      expect(row.clientName, 'Northwind Ltd');
      expect(row.confirmed, isFalse, reason: 'no landed figure was entered');
      expect(row.zeroRatedVat, isTrue);
    });

    test('a payout with no rate is left out and counted as missing', () {
      final out = log([
        payout(id: 'p1', at: DateTime(2026, 3, 14), rateText: null),
        payout(id: 'p2', at: DateTime(2026, 3, 15)),
      ]);
      expect(out.rows.length, 1);
      expect(out.missingRateCount, 1);
      expect(
        out.grossReceipts.minor,
        6750000,
        reason: 'only the payout that could be valued',
      );
    });

    test('names the invoices a receipt settled', () {
      final at = DateTime(2026, 3, 14);
      final out = log(
        [
          payout(
            id: 'p1',
            at: at,
            allocations: const [
              Allocation(invoiceId: 'i1', amount: Money(120000, Currency.usd)),
            ],
          ),
        ],
        invoices: [invoice('i1', '2026-001', 120000, at)],
      );
      expect(out.rows.single.invoiceNumbers, ['2026-001']);
    });

    test('marks which peso figures were confirmed against a statement', () {
      // Before 27 April 2024, so the money counts when it landed.
      final out = log([
        payout(id: 'p1', at: DateTime(2024, 3, 1), credited: 6700000),
        payout(id: 'p2', at: DateTime(2024, 3, 2)),
      ]);
      final q1 = out.summaryFor(const TaxQuarter(2024, 1));
      expect(q1.grossReceipts.minor, 6700000 + 6750000);
      expect(q1.grossSales.minor, 6700000 + 6750000);
      expect(q1.unconfirmed.minor, 6750000);
      expect(q1.hasUnconfirmed, isTrue);
    });

    test('separates the part the owner marked zero-rated', () {
      final out = log([
        payout(id: 'p1', at: DateTime(2024, 3, 1)),
        payout(
          id: 'p2',
          at: DateTime(2024, 3, 2),
          clientId: 'c2',
          currency: Currency.php,
          gross: 2000000,
        ),
      ]);
      final q1 = out.summaryFor(const TaxQuarter(2024, 1));
      expect(q1.grossReceipts.minor, 6750000 + 2000000);
      expect(q1.zeroRated.minor, 6750000, reason: 'the foreign client only');
    });
  });

  group('gross sales from 27 April 2024 (RA 11976), receipts before', () {
    test('the rule takes effect on 27 April 2024', () {
      expect(grossSalesRuleFrom, DateTime(2024, 4, 27));
    });

    test('a sent, unpaid invoice counts in the quarter it is billed', () {
      final out = log(
        const [],
        invoices: [
          invoice('i1', '2026-001', 120000, DateTime(2026, 3, 14)),
          invoice(
            'i2',
            '2026-002',
            120000,
            DateTime(2026, 3, 15),
            status: InvoiceStatus.draft,
          ),
          invoice(
            'i3',
            '2026-003',
            120000,
            DateTime(2026, 3, 16),
            status: InvoiceStatus.cancelled,
          ),
        ],
      );
      final q1 = out.summaryFor(const TaxQuarter(2026, 1));
      expect(q1.grossSales.minor, 6750000, reason: 'the sent invoice only');
      expect(q1.grossReceipts.isZero, isTrue);
      expect(q1.zeroRated.minor, 6750000, reason: 'frozen on the invoice');
      expect(out.quarters, [const TaxQuarter(2026, 1)]);
    });

    test('last day of the old rule and first day of the new', () {
      final out = log(
        [
          // No invoice behind either payout.
          payout(id: 'p1', at: DateTime(2024, 4, 26)),
          payout(id: 'p2', at: DateTime(2024, 4, 27)),
        ],
        invoices: [
          invoice('i1', '2024-001', 120000, DateTime(2024, 4, 26)),
          invoice('i2', '2024-002', 120000, DateTime(2024, 4, 27)),
        ],
      );
      final q2 = out.summaryFor(const TaxQuarter(2024, 2));
      // Counted: the payout of the 26th (received, old rule) and the invoice
      // of the 27th (billed). Not counted: the unpaid invoice of the 26th
      // (it counts when collected) and the payout of the 27th, which no
      // invoice explains.
      expect(q2.grossSales.minor, 6750000 + 6750000);
      expect(q2.unbilled.minor, 6750000);
      expect(q2.grossReceipts.minor, 6750000 + 6750000);
      final bases = {for (final s in out.sales) s.basis};
      expect(bases, {
        SaleBasis.collected,
        SaleBasis.billed,
        SaleBasis.unbilled,
      });
    });

    test('paying a new-rule invoice does not count it twice', () {
      final out = log(
        [
          payout(
            id: 'p1',
            at: DateTime(2026, 5, 10),
            credited: 6600000,
            allocations: const [
              Allocation(invoiceId: 'i1', amount: Money(120000, Currency.usd)),
            ],
          ),
        ],
        invoices: [invoice('i1', '2026-001', 120000, DateTime(2026, 3, 14))],
      );
      expect(
        out.summaryFor(const TaxQuarter(2026, 1)).grossSales.minor,
        6750000,
      );
      final q2 = out.summaryFor(const TaxQuarter(2026, 2));
      expect(q2.grossSales.isZero, isTrue);
      expect(q2.unbilled.isZero, isTrue);
      expect(q2.grossReceipts.minor, 6600000, reason: 'the cash view');
    });

    test('an old invoice collected after the change counts when collected', () {
      final out = log(
        [
          payout(
            id: 'p1',
            at: DateTime(2024, 6, 10),
            credited: 13300000,
            allocations: const [
              Allocation(invoiceId: 'old', amount: Money(120000, Currency.usd)),
              Allocation(invoiceId: 'new', amount: Money(120000, Currency.usd)),
            ],
            gross: 240000,
          ),
        ],
        invoices: [
          invoice('old', '2024-001', 120000, DateTime(2024, 3, 10)),
          invoice('new', '2024-002', 120000, DateTime(2024, 5, 1)),
        ],
      );
      expect(
        out.summaryFor(const TaxQuarter(2024, 1)).grossSales.isZero,
        isTrue,
        reason: 'billed under the old rule and unpaid in Q1',
      );
      final q2 = out.summaryFor(const TaxQuarter(2024, 2));
      // Half the landed pesos pay the old invoice: 66,500.00 collected; the
      // new invoice counts at its own 67,500.00.
      expect(q2.changeover.minor, 6650000);
      expect(q2.grossSales.minor, 6650000 + 6750000);
      expect(q2.unbilled.isZero, isTrue);
    });

    test('an advance paid under the old rule for a later invoice', () {
      final out = log(
        [
          payout(
            id: 'p1',
            at: DateTime(2024, 4, 20),
            allocations: const [
              Allocation(invoiceId: 'i1', amount: Money(120000, Currency.usd)),
            ],
          ),
        ],
        invoices: [invoice('i1', '2024-003', 120000, DateTime(2024, 5, 2))],
      );
      // Counted once, through the invoice.
      expect(
        out.summaryFor(const TaxQuarter(2024, 2)).grossSales.minor,
        6750000,
      );
    });

    test('an advance received in an earlier, old-rule quarter stays there', () {
      // Review fix: the March money counted when it landed (the receipts rule
      // in force then), so Q1 keeps it and the May invoice counts only for
      // the part not paid before the change.
      final out = log(
        [
          payout(
            id: 'p1',
            at: DateTime(2024, 3, 20),
            gross: 40000,
            rateText: '56.00',
            credited: 2240000,
            allocations: const [
              Allocation(invoiceId: 'i1', amount: Money(40000, Currency.usd)),
            ],
          ),
          payout(
            id: 'p2',
            at: DateTime(2024, 3, 21),
            gross: 30000,
            rateText: '56.00',
            credited: 1680000,
            allocations: const [
              Allocation(invoiceId: 'i2', amount: Money(30000, Currency.usd)),
            ],
          ),
        ],
        invoices: [
          invoice('i1', '2024-004', 40000, DateTime(2024, 5, 2)),
          // USD 1,200 at 56.25 = 67,500.00; a quarter of it was paid ahead.
          invoice('i2', '2024-005', 120000, DateTime(2024, 5, 3)),
        ],
      );
      final q1 = out.summaryFor(const TaxQuarter(2024, 1));
      expect(q1.grossSales.minor, 2240000 + 1680000);
      expect(q1.grossSales, q1.grossReceipts);
      final q2 = out.summaryFor(const TaxQuarter(2024, 2));
      // i1 was paid in full ahead: nothing more. i2: 900/1,200 of 67,500.00.
      expect(q2.grossSales.minor, 5062500);
      expect(
        out.sales.where((s) => s.basis == SaleBasis.billed).single.document,
        contains('2024-005'),
      );
    });

    test('a quarter wholly before the change is unchanged: receipts', () {
      final out = log(
        [payout(id: 'p1', at: DateTime(2023, 8, 1), credited: 6612345)],
        invoices: [invoice('i1', '2023-009', 999900, DateTime(2023, 7, 1))],
      );
      final q3 = out.summaryFor(const TaxQuarter(2023, 3));
      expect(q3.grossSales, q3.grossReceipts);
      expect(q3.grossSales.minor, 6612345);
    });

    test('the peso split of a payout always adds up', () {
      final out = log(
        [
          payout(
            id: 'p1',
            at: DateTime(2026, 2, 1),
            gross: 3,
            rateText: '1.00',
            allocations: const [
              Allocation(invoiceId: 'i1', amount: Money(1, Currency.usd)),
            ],
          ),
        ],
        invoices: [invoice('i1', '2026-001', 1, DateTime(2026, 1, 5))],
      );
      final payoutParts = out.sales
          .where((s) => s.basis != SaleBasis.billed)
          .fold(0, (sum, s) => sum + s.home.minor);
      // 3 centavos landed; 1 pays the invoice (counted through it), 2 are
      // not explained by any invoice. Nothing goes missing or negative.
      expect(payoutParts, 2);
      expect(out.sales.every((s) => !s.home.isNegative), isTrue);
    });
  });

  group('the thresholds and rates the owner set', () {
    test('rolling twelve months of gross sales, against the threshold', () {
      final now = DateTime(2026, 12, 31);
      final out = log(
        [
          // Money with no invoice behind it is not a sale on this rule.
          payout(id: 'p1', at: DateTime(2026, 6, 1), gross: 10000000),
        ],
        invoices: [
          // Inside the window, billed and unpaid.
          invoice('i1', '2026-001', 10000000, DateTime(2026, 6, 1)),
          // Outside it.
          invoice('i2', '2025-001', 10000000, DateTime(2025, 6, 1)),
        ],
      );
      // 100,000 dollars at 56.25 = 5,625,000 pesos
      expect(out.rolling12Months(now).minor, 562500000);
      expect(out.grossReceipts.minor, 562500000);
      // Threshold 3,000,000 pesos (300,000,000 centavos): 5.625m is 188%.
      expect(out.thresholdPercent(now), 188);
    });

    test('reaching the threshold exactly is not passing it', () {
      final now = DateTime(2026, 12, 31);
      IncomeLog billed(int pesos) => buildIncomeLog(
        payouts: const [],
        invoices: [
          Invoice(
            id: 'i1',
            number: '2026-001',
            clientId: 'c2',
            currency: Currency.php,
            issuedAt: DateTime(2026, 6, 1),
            status: InvoiceStatus.sent,
            lines: [
              InvoiceLine(
                description: 'Retainer',
                billableSeconds: 3600,
                ratePerHour: Money(pesos, Currency.php),
              ),
            ],
          ),
        ],
        clients: [northwind, local],
        settings: const TaxSettings(),
      );
      // 2,999,999.52 rounds to 100% but is under; 3,000,000.00 is the limit
      // itself (s. 109(CC): "do not exceed"); one centavo more passes it.
      expect(billed(299999952).thresholdPercent(now), 100);
      expect(billed(299999952).thresholdPassed(now), isFalse);
      expect(billed(300000000).thresholdPassed(now), isFalse);
      expect(billed(300000001).thresholdPassed(now), isTrue);
    });

    test('money with no invoice behind it is shown beside the 12 months', () {
      final now = DateTime(2026, 12, 31);
      final out = log([
        payout(id: 'p1', at: DateTime(2026, 6, 1), credited: 6600000),
        payout(id: 'p2', at: DateTime(2025, 6, 1), credited: 6600000),
      ]);
      expect(out.rolling12Months(now).isZero, isTrue);
      expect(out.unbilled12Months(now).minor, 6600000, reason: 'p1 only');
    });

    test(
      'quarters in the CREATE Act 1% period are flagged at another rate',
      () {
        final out = log([
          payout(id: 'p1', at: DateTime(2023, 6, 30)),
          payout(id: 'p2', at: DateTime(2023, 7, 1)),
        ]);
        expect(
          out.summaryFor(const TaxQuarter(2023, 2)).rateWasReduced,
          isTrue,
        );
        expect(
          out.summaryFor(const TaxQuarter(2023, 3)).rateWasReduced,
          isFalse,
        );
        final atOne = log([
          payout(id: 'p1', at: DateTime(2023, 6, 30)),
        ], settings: const TaxSettings(percentageTaxBasisPoints: 100));
        expect(
          atOne.summaryFor(const TaxQuarter(2023, 2)).rateWasReduced,
          isFalse,
        );
      },
    );

    test('a zero threshold reports zero rather than dividing by it', () {
      final out = log([
        payout(id: 'p1', at: DateTime(2026, 3, 1)),
      ], settings: const TaxSettings(vatThresholdMinor: 0));
      expect(out.thresholdPercent(DateTime(2026, 12, 31)), 0);
    });

    test('percentage tax is the owner’s rate on gross sales', () {
      final out = log(
        const [],
        invoices: [invoice('i1', '2026-001', 120000, DateTime(2026, 3, 1))],
      );
      final q1 = out.summaryFor(const TaxQuarter(2026, 1));
      // 3.00% of 67,500.00 billed = 2,025.00, though nothing was paid.
      expect(q1.percentageTaxIfApplicable.minor, 202500);

      // Before 27 April 2024, on the money received.
      final lower = log([
        payout(id: 'p1', at: DateTime(2023, 3, 1)),
      ], settings: const TaxSettings(percentageTaxBasisPoints: 100));
      expect(
        lower
            .summaryFor(const TaxQuarter(2023, 1))
            .percentageTaxIfApplicable
            .minor,
        67500,
        reason: '1.00%, the rate that applied for a while under CREATE',
      );
    });

    test('the flat rate applies above the allowance, never below it', () {
      final out = log([payout(id: 'p1', at: DateTime(2026, 3, 1))]);
      // 67,500 received, allowance 250,000: nothing is taxable.
      expect(out.flatRateOn(out.receiptsInYear(2026)).isZero, isTrue);

      final bigger = log([
        payout(id: 'p1', at: DateTime(2026, 3, 1), gross: 10000000),
      ]);
      // 5,625,000 received less 250,000 = 5,375,000; 8% = 430,000.
      expect(bigger.receiptsInYear(2026).minor, 562500000);
      expect(bigger.flatRateOn(bigger.receiptsInYear(2026)).minor, 43000000);
      expect(bigger.receiptsInYear(2025).isZero, isTrue);
    });

    test('a rate is applied with integer arithmetic, rounded half up', () {
      // 3.00% of 1 centavo is 0.03 centavos, which rounds to nothing.
      expect(TaxSettings.applyRate(const Money(1, Currency.php), 300).minor, 0);
      // 3.00% of 17 centavos is 0.51 -> 1 centavo.
      expect(
        TaxSettings.applyRate(const Money(17, Currency.php), 300).minor,
        1,
      );
      expect(TaxSettings.rateText(300), '3.00%');
      expect(TaxSettings.rateText(125), '1.25%');
      expect(TaxSettings.rateText(800), '8.00%');
    });

    test('settings survive a round trip and reject nonsense', () {
      const settings = TaxSettings(
        registeredName: 'Juan Dela Cruz',
        tin: '123-456-789-000',
        vatRegistered: true,
        vatThresholdMinor: 400000000,
        percentageTaxBasisPoints: 100,
      );
      final back = TaxSettings.fromJson(settings.toJson());
      expect(back.registeredName, 'Juan Dela Cruz');
      expect(back.tin, '123-456-789-000');
      expect(back.vatRegistered, isTrue);
      expect(back.vatThresholdMinor, 400000000);
      expect(back.percentageTaxBasisPoints, 100);

      final defaults = TaxSettings.fromJson({'vatThresholdMinor': 'oops'});
      expect(defaults.vatThresholdMinor, 300000000);
      expect(defaults.flatRateAllowanceMinor, 25000000);
      expect(defaults.registeredName, isEmpty, reason: 'never invented');
    });
  });
}
