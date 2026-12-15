import 'package:flutter_test/flutter_test.dart';
import 'package:vatimesheet/domain/client.dart';
import 'package:vatimesheet/domain/fx.dart';
import 'package:vatimesheet/domain/invoice.dart';
import 'package:vatimesheet/domain/money.dart';
import 'package:vatimesheet/domain/timesheet.dart';

final DateTime march = DateTime(2026, 3, 14);

FxRate usdRate(String text) => FxRate.parse(
  text,
  base: Currency.usd,
  quote: Currency.php,
  asOf: march,
  source: 'Wise receipt',
)!;

Client client({
  Money rate = const Money(2500, Currency.usd),
  BillingIncrement increment = BillingIncrement.perQuarterHour,
  IncrementRounding rounding = IncrementRounding.nearest,
}) => Client(
  id: 'c1',
  name: 'Northwind Ltd',
  hourlyRate: rate,
  increment: increment,
  rounding: rounding,
);

TimeEntry entry(String id, int seconds, {String task = '', int day = 1}) =>
    TimeEntry(
      id: id,
      clientId: 'c1',
      startedAt: DateTime(2026, 3, day, 9),
      workedSeconds: seconds,
      task: task,
    );

void main() {
  group('what a client owes for a stretch of work', () {
    test('rate times hours, rounded once, at the end', () {
      // $25.00/h for exactly one hour.
      expect(client().chargeFor(3600), const Money(2500, Currency.usd));
      // 68 minutes at quarter-hour nearest = 1.25 h = $31.25.
      expect(client().chargeFor(68 * 60), const Money(3125, Currency.usd));
      // 6-minute blocks: 68 min -> 66 min = 1.1 h = $27.50.
      expect(
        client(increment: BillingIncrement.perSixMinutes).chargeFor(68 * 60),
        const Money(2750, Currency.usd),
      );
    });

    test(
      'a rate that does not divide cleanly is rounded half up, not floored',
      () {
        // $33.33/h for 10 minutes = $5.555 -> $5.56
        final c = client(
          rate: const Money(3333, Currency.usd),
          increment: BillingIncrement.perMinute,
        );
        expect(
          c.chargeFor(600).minor,
          556,
          reason: '3333 * 600 / 3600 = 555.5, rounds to 556',
        );
      },
    );

    test('works for a currency with no minor unit', () {
      // JPY 5,000/h, 90 minutes, nearest quarter hour = 1.5 h = JPY 7,500.
      final c = Client(
        id: 'c2',
        name: 'Tokyo client',
        hourlyRate: const Money(5000, Currency.jpy),
      );
      expect(c.chargeFor(90 * 60), const Money(7500, Currency.jpy));
    });

    test('works for a currency with three minor digits', () {
      // KWD 20.000/h for half an hour = KWD 10.000
      final c = Client(
        id: 'c3',
        name: 'Kuwait client',
        hourlyRate: const Money(20000, Currency.kwd),
      );
      expect(c.chargeFor(1800), const Money(10000, Currency.kwd));
      expect(c.chargeFor(1800).format(), 'KWD 10.000');
    });

    test('nothing worked costs nothing', () {
      expect(client().chargeFor(0).isZero, isTrue);
    });
  });

  group('an invoice line', () {
    test('derives its amount from what is stored, so it reproduces', () {
      final line = InvoiceLine(
        description: 'Inbox triage',
        billableSeconds: 75 * 60,
        ratePerHour: const Money(2500, Currency.usd),
        fxRate: usdRate('56.2345'),
      );
      expect(line.amount, const Money(3125, Currency.usd));
      expect(line.hoursText, '1.25 h');
      // 3125 cents at 56.2345 = 1,757.328125 pesos -> 175,733 centavos
      expect(line.homeAmount!.minor, 175733);
    });

    test('has no peso amount when a foreign line has no rate', () {
      const line = InvoiceLine(
        description: 'x',
        billableSeconds: 3600,
        ratePerHour: Money(2500, Currency.usd),
        fxRate: null,
      );
      expect(line.homeAmount, isNull, reason: 'the app will not guess a rate');
    });

    test('a peso line needs no rate at all', () {
      const line = InvoiceLine(
        description: 'x',
        billableSeconds: 3600,
        ratePerHour: Money(100000, Currency.php),
      );
      expect(line.homeAmount, const Money(100000, Currency.php));
    });

    test('survives a round trip with its rate intact', () {
      final line = InvoiceLine(
        description: 'Research',
        billableSeconds: 5400,
        ratePerHour: const Money(2500, Currency.usd),
        fxRate: usdRate('56.2345'),
        timeEntryIds: const ['t1', 't2'],
      );
      final back = InvoiceLine.fromJson(line.toJson())!;
      expect(back.amount, line.amount);
      expect(back.homeAmount, line.homeAmount);
      expect(back.fxRate, line.fxRate);
      expect(back.timeEntryIds, ['t1', 't2']);
    });
  });

  group('an invoice', () {
    Invoice build(List<InvoiceLine> lines) => Invoice(
      id: 'i1',
      number: '2026-001',
      clientId: 'c1',
      currency: Currency.usd,
      issuedAt: march,
      lines: lines,
      status: InvoiceStatus.sent,
    );

    test('totals to the sum of its printed lines, to the cent', () {
      final invoice = build([
        InvoiceLine(
          description: 'a',
          billableSeconds: 900,
          ratePerHour: const Money(3333, Currency.usd),
          fxRate: usdRate('56.25'),
        ),
        InvoiceLine(
          description: 'b',
          billableSeconds: 900,
          ratePerHour: const Money(3333, Currency.usd),
          fxRate: usdRate('56.25'),
        ),
        InvoiceLine(
          description: 'c',
          billableSeconds: 900,
          ratePerHour: const Money(3333, Currency.usd),
          fxRate: usdRate('56.25'),
        ),
      ]);
      // Each line: 3333 * 900 / 3600 = 833.25 -> 833 cents.
      expect(invoice.lines.first.amount.minor, 833);
      expect(
        invoice.total.minor,
        2499,
        reason: 'the sum of the lines as printed, not a re-derived total',
      );
      expect(invoice.billableSeconds, 2700);
    });

    test('states pesos as the sum of the per-line conversions', () {
      final rate = usdRate('56.2345');
      final invoice = build([
        for (var i = 0; i < 3; i++)
          InvoiceLine(
            description: 'line $i',
            billableSeconds: 900,
            ratePerHour: const Money(3333, Currency.usd),
            fxRate: rate,
          ),
      ]);
      final perLine = invoice.lines
          .map((l) => l.homeAmount!.minor)
          .reduce((a, b) => a + b);
      expect(invoice.homeTotal!.minor, perLine);
      // Converting the total instead would be off by a centavo or two; the
      // column a client reads has to add up.
      expect(rate.convert(invoice.total).minor, isNot(perLine));
    });

    test('refuses to state pesos when a line is missing its rate', () {
      final invoice = build([
        InvoiceLine(
          description: 'a',
          billableSeconds: 3600,
          ratePerHour: const Money(2500, Currency.usd),
          fxRate: usdRate('56.25'),
        ),
        const InvoiceLine(
          description: 'b',
          billableSeconds: 3600,
          ratePerHour: Money(2500, Currency.usd),
        ),
      ]);
      expect(invoice.hasAllRates, isFalse);
      expect(invoice.homeTotal, isNull);
    });

    test('handles lines agreed at different rates', () {
      final invoice = build([
        InvoiceLine(
          description: 'retainer, rate fixed in January',
          billableSeconds: 3600,
          ratePerHour: const Money(2500, Currency.usd),
          fxRate: usdRate('55.00'),
        ),
        InvoiceLine(
          description: 'overtime, this month’s rate',
          billableSeconds: 3600,
          ratePerHour: const Money(2500, Currency.usd),
          fxRate: usdRate('57.50'),
        ),
      ]);
      expect(invoice.total, const Money(5000, Currency.usd));
      expect(invoice.homeTotal!.minor, 137500 + 143750);
      expect(invoice.ratesUsed.length, 2);
    });

    test('knows when a line has drifted into another currency', () {
      final bad = build([
        const InvoiceLine(
          description: 'a',
          billableSeconds: 3600,
          ratePerHour: Money(100000, Currency.php),
        ),
      ]);
      expect(bad.currencyIsConsistent, isFalse);
      // The total would throw rather than add pesos to dollars.
      expect(() => bad.total, throwsArgumentError);
    });

    test(
      'drops a foreign line when read back, rather than mixing currencies',
      () {
        final json = build([
          InvoiceLine(
            description: 'good',
            billableSeconds: 3600,
            ratePerHour: const Money(2500, Currency.usd),
            fxRate: usdRate('56.25'),
          ),
        ]).toJson();
        (json['lines']! as List).add(
          const InvoiceLine(
            description: 'wrong currency',
            billableSeconds: 3600,
            ratePerHour: Money(100, Currency.php),
          ).toJson(),
        );
        final back = Invoice.fromJson(json)!;
        expect(back.lines.length, 1);
        expect(back.currencyIsConsistent, isTrue);
      },
    );

    test('survives a round trip and reproduces the same pesos', () {
      final invoice = build([
        InvoiceLine(
          description: 'Inbox, with a comma',
          billableSeconds: 4500,
          ratePerHour: const Money(2500, Currency.usd),
          fxRate: usdRate('56.234567'),
        ),
      ]);
      final back = Invoice.fromJson(invoice.toJson())!;
      expect(back.total, invoice.total);
      expect(back.homeTotal, invoice.homeTotal);
      expect(back.number, '2026-001');
      expect(back.status, InvoiceStatus.sent);
      expect(back.zeroRatedVat, isTrue);
    });
  });

  group('numbering', () {
    test('continues the year’s own series', () {
      expect(nextInvoiceNumber(const [], march), '2026-001');
      final existing = [
        Invoice(
          id: 'i1',
          number: '2026-007',
          clientId: 'c1',
          currency: Currency.usd,
          issuedAt: march,
          lines: const [],
        ),
        Invoice(
          id: 'i2',
          number: '2025-099',
          clientId: 'c1',
          currency: Currency.usd,
          issuedAt: DateTime(2025, 1, 1),
          lines: const [],
        ),
      ];
      expect(nextInvoiceNumber(existing, march), '2026-008');
    });

    test('ignores a number the agency typed in its own format', () {
      final existing = [
        Invoice(
          id: 'i1',
          number: 'OR-2026-14',
          clientId: 'c1',
          currency: Currency.usd,
          issuedAt: march,
          lines: const [],
        ),
      ];
      expect(nextInvoiceNumber(existing, march), '2026-001');
    });
  });

  group('turning hours into lines', () {
    List<InvoiceLine> lines(
      List<TimeEntry> entries, {
      BillingIncrement increment = BillingIncrement.perQuarterHour,
    }) => linesFromEntries(
      entries: entries,
      ratePerHour: const Money(2500, Currency.usd),
      increment: increment,
      rounding: IncrementRounding.nearest,
      fxRate: usdRate('56.25'),
    );

    test('groups entries by task and rounds the group, not each entry', () {
      // Eight nine-minute entries = 72 minutes. Rounding each one to the
      // nearest quarter hour would bill two hours; rounding the group bills
      // 1.25 h, which is what the contract means.
      final out = lines([
        for (var i = 0; i < 8; i++)
          entry('t$i', 9 * 60, task: 'Inbox triage', day: i + 1),
      ]);
      expect(out.length, 1);
      expect(out.single.billableSeconds, 75 * 60);
      expect(out.single.amount, const Money(3125, Currency.usd));
      expect(out.single.timeEntryIds.length, 8);
    });

    test('keeps one line per task, in the order the tasks first appear', () {
      final out = lines([
        entry('t1', 1800, task: 'Inbox'),
        entry('t2', 1800, task: 'Research', day: 2),
        entry('t3', 1800, task: 'Inbox', day: 3),
      ]);
      expect(out.map((l) => l.description), ['Inbox', 'Research']);
      expect(out.first.billableSeconds, 3600);
    });

    test('names an untitled block so the client sees something', () {
      final out = lines([entry('t1', 3600)]);
      expect(out.single.description, 'Hours worked');
    });

    test('drops a group that rounds away to nothing', () {
      final out = lines([entry('t1', 60, task: 'Quick look')]);
      expect(out, isEmpty, reason: 'one minute rounds to zero quarter hours');
    });

    test('puts the rate on each line, and none on a peso line', () {
      final out = lines([entry('t1', 3600, task: 'Inbox')]);
      expect(out.single.fxRate, isNotNull);

      final pesoLines = linesFromEntries(
        entries: [entry('t1', 3600, task: 'Inbox')],
        ratePerHour: const Money(100000, Currency.php),
        increment: BillingIncrement.perQuarterHour,
        rounding: IncrementRounding.nearest,
        fxRate: usdRate('56.25'),
      );
      expect(pesoLines.single.fxRate, isNull);
      expect(pesoLines.single.homeAmount, const Money(100000, Currency.php));
    });
  });

  group('a client', () {
    test('survives a round trip', () {
      final c = client().copyWith(country: 'Auckland', zeroRatedVat: false);
      final back = Client.fromJson(c.toJson())!;
      expect(back.hourlyRate, c.hourlyRate);
      expect(back.increment, c.increment);
      expect(back.rounding, c.rounding);
      expect(back.country, 'Auckland');
      expect(back.zeroRatedVat, isFalse);
    });

    test('a damaged client reads as null', () {
      expect(Client.fromJson(null), isNull);
      expect(Client.fromJson({'id': 'c1'}), isNull);
    });

    test('knows which channels are Philippine e-wallets', () {
      expect(PayoutChannel.gcash.isEWallet, isTrue);
      expect(PayoutChannel.wise.isEWallet, isFalse);
      expect(PayoutChannel.bankTransfer.isEWallet, isFalse);
    });
  });
}
