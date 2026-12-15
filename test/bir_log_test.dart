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

  group('income is counted when the money lands', () {
    test('a sent, unpaid invoice is not income', () {
      final out = log(
        const [],
        invoices: [invoice('i1', '2026-001', 120000, DateTime(2026, 3, 14))],
      );
      expect(out.rows, isEmpty);
      expect(out.grossReceipts.isZero, isTrue);
      // 1,200 dollars at 56.25, stated for information only.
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
      final out = log([
        payout(id: 'p1', at: DateTime(2026, 3, 1), credited: 6700000),
        payout(id: 'p2', at: DateTime(2026, 3, 2)),
      ]);
      final q1 = out.summaryFor(const TaxQuarter(2026, 1));
      expect(q1.grossReceipts.minor, 6700000 + 6750000);
      expect(q1.unconfirmed.minor, 6750000);
      expect(q1.hasUnconfirmed, isTrue);
    });

    test('separates the part the owner marked zero-rated', () {
      final out = log([
        payout(id: 'p1', at: DateTime(2026, 3, 1)),
        payout(
          id: 'p2',
          at: DateTime(2026, 3, 2),
          clientId: 'c2',
          currency: Currency.php,
          gross: 2000000,
        ),
      ]);
      final q1 = out.summaryFor(const TaxQuarter(2026, 1));
      expect(q1.grossReceipts.minor, 6750000 + 2000000);
      expect(q1.zeroRated.minor, 6750000, reason: 'the foreign client only');
    });
  });

  group('the thresholds and rates the owner set', () {
    test('rolling twelve months, against the owner’s threshold', () {
      final now = DateTime(2026, 12, 31);
      final out = log([
        // Inside the window.
        payout(id: 'p1', at: DateTime(2026, 6, 1), gross: 10000000),
        // Outside it.
        payout(id: 'p2', at: DateTime(2025, 6, 1), gross: 10000000),
      ]);
      // 100,000 dollars at 56.25 = 5,625,000 pesos
      expect(out.rolling12Months(now).minor, 562500000);
      expect(out.grossReceipts.minor, 1125000000);
      // Threshold 3,000,000 pesos (300,000,000 centavos): 5.625m is 188%.
      expect(out.thresholdPercent(now), 188);
    });

    test('a zero threshold reports zero rather than dividing by it', () {
      final out = log([
        payout(id: 'p1', at: DateTime(2026, 3, 1)),
      ], settings: const TaxSettings(vatThresholdMinor: 0));
      expect(out.thresholdPercent(DateTime(2026, 12, 31)), 0);
    });

    test('percentage tax is the owner’s rate on gross receipts', () {
      final out = log([payout(id: 'p1', at: DateTime(2026, 3, 1))]);
      final q1 = out.summaryFor(const TaxQuarter(2026, 1));
      // 3.00% of 67,500.00 = 2,025.00
      expect(q1.percentageTaxIfApplicable.minor, 202500);

      final lower = log([
        payout(id: 'p1', at: DateTime(2026, 3, 1)),
      ], settings: const TaxSettings(percentageTaxBasisPoints: 100));
      expect(
        lower
            .summaryFor(const TaxQuarter(2026, 1))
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
