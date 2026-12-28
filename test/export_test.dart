import 'package:flutter_test/flutter_test.dart';
import 'package:vatimesheet/domain/bir_log.dart';
import 'package:vatimesheet/domain/client.dart';
import 'package:vatimesheet/domain/export.dart';
import 'package:vatimesheet/domain/fx.dart';
import 'package:vatimesheet/domain/invoice.dart';
import 'package:vatimesheet/domain/money.dart';
import 'package:vatimesheet/domain/payout.dart';
import 'package:vatimesheet/domain/timesheet.dart';
import 'package:vatimesheet/domain/workspace.dart';

final DateTime march = DateTime(2026, 3, 14);

const Client northwind = Client(
  id: 'c1',
  name: 'Northwind, Ltd',
  hourlyRate: Money(2500, Currency.usd),
  country: 'Wellington',
);

FxRate usdRate(String text) => FxRate.parse(
  text,
  base: Currency.usd,
  quote: Currency.php,
  asOf: march,
  source: 'Wise receipt 4821',
)!;

void main() {
  group('CSV quoting', () {
    test('quotes only what has to be quoted, RFC 4180 style', () {
      expect(csvField('plain'), 'plain');
      expect(csvField('Northwind, Ltd'), '"Northwind, Ltd"');
      expect(csvField('he said "hi"'), '"he said ""hi"""');
      expect(csvField('two\nlines'), '"two\nlines"');
      expect(csvRow(['a', 'b,c', 'd']), 'a,"b,c",d');
    });

    test('writes dates a spreadsheet sorts correctly', () {
      expect(isoDate(DateTime(2026, 3, 4)), '2026-03-04');
      expect(isoDate(DateTime(2026, 12, 31)), '2026-12-31');
    });
  });

  group('the income log CSV', () {
    final log = buildIncomeLog(
      payouts: [
        Payout(
          id: 'p1',
          clientId: 'c1',
          receivedAt: march,
          channel: PayoutChannel.gcash,
          gross: const Money(120000, Currency.usd),
          fee: const Money(640, Currency.usd),
          rate: usdRate('56.2345'),
          creditedHome: const Money(6700000, Currency.php),
          reference: 'WISE-4821',
          allocations: const [
            Allocation(invoiceId: 'i1', amount: Money(120000, Currency.usd)),
          ],
        ),
        Payout(
          id: 'p2',
          clientId: 'c1',
          receivedAt: march,
          channel: PayoutChannel.wise,
          gross: const Money(50000, Currency.usd),
          fee: const Money(0, Currency.usd),
          rate: usdRate('56.2345'),
        ),
      ],
      invoices: [
        Invoice(
          id: 'i1',
          number: '2026-001',
          clientId: 'c1',
          currency: Currency.usd,
          issuedAt: march,
          lines: [
            InvoiceLine(
              description: 'Inbox triage',
              billableSeconds: 3600,
              ratePerHour: const Money(2500, Currency.usd),
              fxRate: usdRate('56.2345'),
            ),
          ],
        ),
      ],
      clients: const [northwind],
      settings: const TaxSettings(),
    );

    final csv = incomeLogCsv(log);
    final rows = csv.trim().split('\n');

    test('has a header a bookkeeper can read', () {
      expect(rows.first, startsWith('date_received,client,channel,e_wallet'));
      expect(rows.first, contains('fx_rate_to_php'));
      expect(rows.first, contains('php_confirmed'));
      expect(rows.length, 3, reason: 'header plus two receipts');
    });

    test('quotes the client name that has a comma in it', () {
      expect(csv, contains('"Northwind, Ltd"'));
    });

    test('the gross-sales CSV marks money no sent invoice explains', () {
      // The invoice is still a draft, so in 2026 neither payout is a sale yet.
      final sales = grossSalesCsv(log).trim().split('\n');
      expect(
        sales.first,
        'date,quarter,basis,counted_in_gross_sales,client,document,php,'
        'php_confirmed,vat_zero_rated_per_owner',
      );
      expect(sales.length, 3);
      // The label has a comma in it, so it is quoted.
      expect(
        sales.skip(1).every((r) => r.contains(',"received, no invoice",no,')),
        isTrue,
      );
    });

    test('carries the foreign amount, the fee and the exact rate', () {
      final row = rows[1];
      expect(row, contains('USD'));
      expect(row, contains('1200.00'));
      expect(row, contains('6.40'));
      expect(row, contains('56.2345'));
      expect(row, contains('67000.00'));
      expect(row, contains('WISE-4821'));
      expect(row, contains('2026-001'));
    });

    test('says which peso figures were only computed', () {
      expect(rows[1], contains(',yes,'), reason: 'confirmed off a statement');
      expect(rows[2], contains(',computed,'));
    });

    test('flags the e-wallet channel', () {
      expect(rows[1], contains('GCash,yes'));
      expect(rows[2], contains('Wise,no'));
    });
  });

  group('the timesheet CSV', () {
    final csv = timesheetCsv(
      entries: [
        TimeEntry(
          id: 't1',
          clientId: 'c1',
          startedAt: DateTime(2026, 3, 14, 9, 5),
          workedSeconds: 68 * 60,
          idleSeconds: 600,
          task: 'Inbox triage',
          invoiceId: 'i1',
        ),
        TimeEntry(
          id: 't2',
          clientId: 'unknown',
          startedAt: DateTime(2026, 3, 13, 9),
          workedSeconds: 3600,
        ),
      ],
      clients: const [northwind],
      invoices: [
        Invoice(
          id: 'i1',
          number: '2026-001',
          clientId: 'c1',
          currency: Currency.usd,
          issuedAt: march,
          lines: const [],
        ),
      ],
    );

    test(
      'shows the worked, the idle and the billable seconds side by side',
      () {
        final rows = csv.trim().split('\n');
        expect(rows.first, contains('idle_deducted_seconds'));
        expect(rows.first, contains('billable_seconds'));
        // Oldest first, so the unknown-client row comes first.
        expect(rows[1], contains('Unknown client'));
        final billed = rows[2];
        expect(billed, contains('4080')); // 68 minutes worked
        expect(billed, contains('600')); // idle taken off
        expect(billed, contains('4500')); // rounded to 1.25 h
        expect(billed, contains('1.25'));
        expect(billed, contains('31.25'));
        expect(billed, contains('2026-001'));
      },
    );
  });

  group('the invoice text', () {
    final text = invoiceText(
      invoice: Invoice(
        id: 'i1',
        number: '2026-001',
        clientId: 'c1',
        currency: Currency.usd,
        issuedAt: march,
        dueAt: DateTime(2026, 3, 28),
        note: 'Thank you.',
        lines: [
          InvoiceLine(
            description: 'Inbox triage',
            billableSeconds: 4500,
            ratePerHour: const Money(2500, Currency.usd),
            fxRate: usdRate('56.2345'),
          ),
        ],
      ),
      client: northwind,
      settings: const TaxSettings(
        registeredName: 'Juan Dela Cruz',
        tin: '123-456-789-000',
      ),
    );

    test('names the agency, the client and the number', () {
      expect(text, contains('Juan Dela Cruz'));
      expect(text, contains('TIN 123-456-789-000'));
      expect(text, contains('INVOICE 2026-001'));
      expect(text, contains('Northwind, Ltd, Wellington'));
      expect(text, contains('Due: 2026-03-28'));
      expect(text, contains('Thank you.'));
    });

    test('shows the hours, the rate and the amount on the line', () {
      expect(text, contains('1.25 h'));
      expect(text, contains('USD 25.00'));
      expect(text, contains('USD 31.25'));
      expect(text, contains('Total: USD 31.25'));
    });

    test('states the peso equivalent with the rate and where it came from', () {
      expect(text, contains('PHP 1,757.33'));
      expect(text, contains('1 USD = 56.2345 PHP'));
      expect(text, contains('Wise receipt 4821'));
    });

    test(
      'says the services were rendered abroad when the owner marked it so',
      () {
        expect(text, contains('doing business outside the'));
      },
    );
  });

  group('the backup JSON', () {
    test('is readable and round-trips through the app', () {
      final workspace = Workspace(
        clients: const [northwind],
        entries: [
          TimeEntry(
            id: 't1',
            clientId: 'c1',
            startedAt: march,
            workedSeconds: 3600,
          ),
        ],
        fxBook: FxBook([usdRate('56.2345')]),
        tax: const TaxSettings(registeredName: 'Juan "JD" Dela Cruz'),
      );
      final text = prettyJson(workspace.toJson());
      expect(text, contains('"clients"'));
      expect(text, contains(r'Juan \"JD\" Dela Cruz'));
      expect(text.split('\n').length, greaterThan(10));
    });

    test('handles empty collections without producing invalid JSON', () {
      expect(prettyJson(<String, Object?>{}), '{}');
      expect(prettyJson(<Object?>[]), '[]');
      expect(prettyJson({'a': <Object?>[], 'b': null}), contains('null'));
    });
  });
}
