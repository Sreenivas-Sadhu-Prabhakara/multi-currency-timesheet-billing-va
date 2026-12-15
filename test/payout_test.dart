import 'package:flutter_test/flutter_test.dart';
import 'package:vatimesheet/domain/client.dart';
import 'package:vatimesheet/domain/fx.dart';
import 'package:vatimesheet/domain/invoice.dart';
import 'package:vatimesheet/domain/money.dart';
import 'package:vatimesheet/domain/payout.dart';

final DateTime march = DateTime(2026, 3, 14);

FxRate usdRate(String text, {DateTime? asOf}) => FxRate.parse(
  text,
  base: Currency.usd,
  quote: Currency.php,
  asOf: asOf ?? march,
  source: 'Wise receipt',
)!;

Invoice invoice(
  String id,
  String number,
  int cents, {
  DateTime? issuedAt,
  InvoiceStatus status = InvoiceStatus.sent,
  Currency currency = Currency.usd,
  String? rateText = '56.25',
}) => Invoice(
  id: id,
  number: number,
  clientId: 'c1',
  currency: currency,
  issuedAt: issuedAt ?? march,
  status: status,
  lines: [
    InvoiceLine(
      description: 'Hours worked',
      billableSeconds: 3600,
      ratePerHour: Money(cents, currency),
      fxRate: currency == Currency.php || rateText == null
          ? null
          : FxRate.parse(
              rateText,
              base: currency,
              quote: Currency.php,
              asOf: issuedAt ?? march,
            ),
    ),
  ],
);

Payout payout({
  int gross = 120000,
  int fee = 0,
  String? rateText = '56.25',
  int? credited,
  List<Allocation> allocations = const [],
  DateTime? receivedAt,
  PayoutChannel channel = PayoutChannel.wise,
  Currency currency = Currency.usd,
}) => Payout(
  id: 'p1',
  clientId: 'c1',
  receivedAt: receivedAt ?? march,
  channel: channel,
  gross: Money(gross, currency),
  fee: Money(fee, currency),
  rate: currency == Currency.php || rateText == null
      ? null
      : FxRate.parse(
          rateText,
          base: currency,
          quote: Currency.php,
          asOf: receivedAt ?? march,
        ),
  creditedHome: credited == null ? null : Money(credited, Currency.php),
  allocations: allocations,
);

void main() {
  group('what a payout is worth in pesos', () {
    test('gross less fee, converted at the stated rate', () {
      final p = payout(gross: 120000, fee: 640, rateText: '56.25');
      expect(p.net, const Money(119360, Currency.usd));
      // 119360 cents at 56.25 = 67,140.00 pesos
      expect(p.expectedHome!.minor, 6714000);
      expect(p.incomeHome, p.expectedHome);
      expect(p.incomeIsEstimated, isTrue);
      expect(p.variance, isNull);
    });

    test(
      'prefers the figure off the statement, and reports the difference',
      () {
        final p = payout(
          gross: 120000,
          fee: 640,
          rateText: '56.25',
          credited: 6700000,
        );
        expect(p.incomeHome!.minor, 6700000);
        expect(p.incomeIsEstimated, isFalse);
        expect(
          p.variance!.minor,
          -14000,
          reason: '140 pesos fewer arrived than the stated fee and rate imply',
        );
      },
    );

    test('a peso payout needs no rate', () {
      final p = payout(gross: 5000000, currency: Currency.php);
      expect(p.rate, isNull);
      expect(p.expectedHome!.minor, 5000000);
    });

    test('refuses to value a foreign payout with no rate', () {
      final p = payout(rateText: null);
      expect(p.expectedHome, isNull);
      expect(p.incomeHome, isNull);
      expect(p.variance, isNull);
    });

    test('survives a round trip with the rate that valued it', () {
      final p = payout(
        gross: 120000,
        fee: 640,
        rateText: '56.2345',
        credited: 6700000,
        allocations: const [
          Allocation(invoiceId: 'i1', amount: Money(120000, Currency.usd)),
        ],
      );
      final back = Payout.fromJson(p.toJson())!;
      expect(back.gross, p.gross);
      expect(back.fee, p.fee);
      expect(back.rate, p.rate);
      expect(back.creditedHome, p.creditedHome);
      expect(back.expectedHome, p.expectedHome);
      expect(back.allocations.single.invoiceId, 'i1');
    });

    test('a damaged payout reads as null', () {
      expect(Payout.fromJson(null), isNull);
      expect(Payout.fromJson({'id': 'p1'}), isNull);
    });

    test('drops an allocation in the wrong currency when read back', () {
      final json = payout().toJson();
      (json['allocations']! as List).add(
        const Allocation(
          invoiceId: 'i9',
          amount: Money(100, Currency.php),
        ).toJson(),
      );
      expect(Payout.fromJson(json)!.allocations, isEmpty);
    });
  });

  group('spreading a payout over invoices', () {
    final older = invoice(
      'i1',
      '2026-001',
      50000,
      issuedAt: DateTime(2026, 1, 5),
    );
    final newer = invoice(
      'i2',
      '2026-002',
      70000,
      issuedAt: DateTime(2026, 2, 5),
    );

    List<Settlement> state(List<Payout> payouts) =>
        settlementsFor(invoices: [older, newer], payouts: payouts);

    test('fills the oldest open invoice first', () {
      final p = payout(gross: 50000);
      final out = allocate(payout: p, settlements: state(const []));
      expect(out.single.invoiceId, 'i1');
      expect(out.single.amount, const Money(50000, Currency.usd));
    });

    test('spills over into the next one', () {
      final p = payout(gross: 90000);
      final out = allocate(payout: p, settlements: state(const []));
      expect(out.length, 2);
      expect(out[0].amount.minor, 50000);
      expect(out[1].amount.minor, 40000);
    });

    test('leaves a surplus unallocated rather than pushing it somewhere', () {
      final p = payout(gross: 200000);
      final allocated = p.copyWith(
        allocations: allocate(payout: p, settlements: state(const [])),
      );
      expect(allocated.allocated.minor, 120000);
      expect(allocated.unallocated.minor, 80000);
      expect(allocated.isFullyAllocated, isFalse);
    });

    test('only touches invoices in its own currency', () {
      final euro = invoice(
        'i3',
        '2026-003',
        40000,
        currency: Currency.eur,
        rateText: null,
      );
      final out = allocate(
        payout: payout(gross: 1000000),
        settlements: settlementsFor(invoices: [euro], payouts: const []),
      );
      expect(out, isEmpty, reason: 'dollars do not settle a euro invoice');
    });

    test('skips a cancelled invoice', () {
      final cancelled = invoice(
        'i4',
        '2026-004',
        50000,
        status: InvoiceStatus.cancelled,
      );
      final out = allocate(
        payout: payout(gross: 50000),
        settlements: settlementsFor(invoices: [cancelled], payouts: const []),
      );
      expect(out, isEmpty);
    });

    test('a second payout picks up where the first left off', () {
      final first = payout(gross: 50000).copyWith(
        allocations: allocate(
          payout: payout(gross: 50000),
          settlements: state(const []),
        ),
      );
      final second = Payout(
        id: 'p2',
        clientId: 'c1',
        receivedAt: march,
        channel: PayoutChannel.wise,
        gross: const Money(70000, Currency.usd),
        fee: const Money(0, Currency.usd),
        rate: usdRate('56.25'),
      );
      final out = allocate(payout: second, settlements: state([first]));
      expect(out.single.invoiceId, 'i2');
      expect(out.single.amount.minor, 70000);
    });
  });

  group('where an invoice stands', () {
    final inv = invoice('i1', '2026-001', 120000, rateText: '57.00');

    Settlement settle(List<Payout> payouts) =>
        settlementsFor(invoices: [inv], payouts: payouts).single;

    test('unpaid when nothing has arrived', () {
      final s = settle(const []);
      expect(s.isUnpaid, isTrue);
      expect(s.outstanding, const Money(120000, Currency.usd));
      expect(s.label, 'Open');
      expect(s.fxDifference, isNull, reason: 'not settled yet');
    });

    test('part-paid, then paid', () {
      final part = settle([
        payout(
          gross: 50000,
          allocations: const [
            Allocation(invoiceId: 'i1', amount: Money(50000, Currency.usd)),
          ],
        ),
      ]);
      expect(part.isPartlyPaid, isTrue);
      expect(part.outstanding.minor, 70000);
      expect(part.label, 'Part-paid');

      final full = settle([
        payout(
          gross: 120000,
          allocations: const [
            Allocation(invoiceId: 'i1', amount: Money(120000, Currency.usd)),
          ],
        ),
      ]);
      expect(full.isSettled, isTrue);
      expect(full.label, 'Paid');
    });

    test('overpaid is reported, not hidden', () {
      final s = settle([
        payout(
          gross: 130000,
          allocations: const [
            Allocation(invoiceId: 'i1', amount: Money(130000, Currency.usd)),
          ],
        ),
      ]);
      expect(s.isOverpaid, isTrue);
      expect(s.outstanding.minor, -10000);
      expect(s.label, 'Overpaid');
    });

    test('the exchange difference is the real cost of being paid late', () {
      // Invoiced at 57.00, paid at 56.25: 1,200 dollars loses 900 pesos.
      final s = settle([
        payout(
          gross: 120000,
          rateText: '56.25',
          allocations: const [
            Allocation(invoiceId: 'i1', amount: Money(120000, Currency.usd)),
          ],
        ),
      ]);
      expect(s.homeInvoiced!.minor, 6840000);
      expect(s.homeReceived!.minor, 6750000);
      expect(s.fxDifference!.minor, -90000, reason: '900 pesos short');
    });

    test('has no exchange difference when a payout carried no rate', () {
      final s = settle([
        payout(
          gross: 120000,
          rateText: null,
          allocations: const [
            Allocation(invoiceId: 'i1', amount: Money(120000, Currency.usd)),
          ],
        ),
      ]);
      expect(s.received.minor, 120000);
      expect(s.homeReceived, isNull);
      expect(s.fxDifference, isNull);
    });

    test('a cancelled invoice keeps the money that arrived against it', () {
      final cancelled = invoice(
        'i1',
        '2026-001',
        120000,
        status: InvoiceStatus.cancelled,
      );
      final s = settlementsFor(
        invoices: [cancelled],
        payouts: [
          payout(
            gross: 120000,
            allocations: const [
              Allocation(invoiceId: 'i1', amount: Money(120000, Currency.usd)),
            ],
          ),
        ],
      ).single;
      expect(s.received.minor, 120000);
      expect(s.label, 'Cancelled');
    });
  });

  group('what a channel costs', () {
    test('fees and the unstated spread together', () {
      final costs = channelCosts([
        // Wise: $6.40 fee on $1,200, and 140 pesos less arrived than stated.
        payout(gross: 120000, fee: 640, rateText: '56.25', credited: 6700000),
        // GCash: no fee stated, 500 pesos less arrived.
        Payout(
          id: 'p2',
          clientId: 'c1',
          receivedAt: march,
          channel: PayoutChannel.gcash,
          gross: const Money(50000, Currency.usd),
          fee: const Money(0, Currency.usd),
          rate: usdRate('56.25'),
          creditedHome: const Money(2762500, Currency.php),
        ),
      ]);
      expect(costs.length, 2);

      final wise = costs.firstWhere((c) => c.channel == PayoutChannel.wise);
      expect(wise.payouts, 1);
      expect(wise.feesHome.minor, 36000, reason: r'$6.40 at 56.25 = 360 pesos');
      expect(wise.varianceHome.minor, -14000);
      expect(wise.costText, isNot('-'));

      final gcash = costs.firstWhere((c) => c.channel == PayoutChannel.gcash);
      expect(gcash.feesHome.isZero, isTrue);
      expect(gcash.varianceHome.minor, -50000);
    });

    test('says nothing rather than guessing when no money has landed', () {
      final costs = channelCosts([payout(rateText: null)]);
      expect(costs.single.payouts, 1);
      expect(costs.single.receivedHome.isZero, isTrue);
      expect(costs.single.costBasisPoints, isNull);
      expect(costs.single.costText, '-');
    });

    test('reads as a percentage a person can compare', () {
      final costs = channelCosts([
        // 1,000 pesos of fee on 100,000 pesos net = 1.00%
        Payout(
          id: 'p1',
          clientId: 'c1',
          receivedAt: march,
          channel: PayoutChannel.wise,
          gross: const Money(10100000, Currency.php),
          fee: const Money(100000, Currency.php),
          rate: null,
          creditedHome: const Money(10000000, Currency.php),
        ),
      ]);
      expect(costs.single.costText, '1.01%');
    });
  });
}
