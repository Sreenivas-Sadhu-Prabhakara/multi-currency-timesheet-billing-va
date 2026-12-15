import 'package:flutter_test/flutter_test.dart';
import 'package:vatimesheet/data/workspace_repository.dart';
import 'package:vatimesheet/data/workspace_store.dart';
import 'package:vatimesheet/domain/client.dart';
import 'package:vatimesheet/domain/fx.dart';
import 'package:vatimesheet/domain/invoice.dart';
import 'package:vatimesheet/domain/money.dart';
import 'package:vatimesheet/domain/payout.dart';
import 'package:vatimesheet/domain/timesheet.dart';
import 'package:vatimesheet/domain/workspace.dart';

/// The whole flow - track, bill, get paid, report - driven over a book held in
/// memory with a clock the test moves by hand. `WorkspaceRepository.unavailable`
/// keeps this off the storage plugin; the store and all the arithmetic are the
/// real ones.
void main() {
  late DateTime now;
  late WorkspaceStore store;

  setUp(() {
    now = DateTime(2026, 3, 14, 9);
    store = WorkspaceStore(WorkspaceRepository.unavailable(), clock: () => now);
  });

  tearDown(() => store.dispose());

  Future<Client> addNorthwind({
    Money rate = const Money(2500, Currency.usd),
    BillingIncrement increment = BillingIncrement.perQuarterHour,
  }) => store.addClient(
    name: 'Northwind Ltd',
    hourlyRate: rate,
    increment: increment,
  );

  FxRate usdRate(String text) => FxRate.parse(
    text,
    base: Currency.usd,
    quote: Currency.php,
    asOf: now,
    source: 'Wise receipt',
  )!;

  group('the clock', () {
    test('records a session when it is stopped, and not before', () async {
      final client = await addNorthwind();
      await store.startTimer(client.id, task: 'Inbox triage');
      expect(store.isRunning, isTrue);
      expect(store.workspace.entries, isEmpty, reason: 'nothing saved yet');

      now = now.add(const Duration(minutes: 68));
      expect(store.session!.workedSeconds(now), 68 * 60);

      final entry = await store.stopTimer();
      expect(store.isRunning, isFalse);
      expect(entry!.workedSeconds, 68 * 60);
      expect(entry.task, 'Inbox triage');
      expect(store.workspace.entries, hasLength(1));
      expect(store.workspace.unbilledSecondsFor(client.id), 68 * 60);
      // Billable at quarter-hour nearest: 1.25 h at $25 = $31.25.
      expect(
        store.workspace.unbilledValueFor(client.id),
        const Money(3125, Currency.usd),
      );
    });

    test('drops a mis-tap instead of writing a zero-hour line', () async {
      final client = await addNorthwind();
      await store.startTimer(client.id);
      expect(await store.stopTimer(), isNull);
      expect(store.workspace.entries, isEmpty);
    });

    test('starting a second client stops and saves the first', () async {
      final a = await addNorthwind();
      final b = await store.addClient(
        name: 'Manila Co',
        hourlyRate: const Money(100000, Currency.php),
      );
      await store.startTimer(a.id);
      now = now.add(const Duration(minutes: 30));
      await store.startTimer(b.id);

      expect(store.session!.clientId, b.id);
      expect(store.workspace.entries, hasLength(1));
      expect(store.workspace.entries.single.clientId, a.id);
      expect(store.workspace.entries.single.workedSeconds, 1800);
    });

    test('will not start for a client who is not in the book', () async {
      await store.startTimer('nobody');
      expect(store.isRunning, isFalse);
    });

    test('archiving a client stops their running clock', () async {
      final client = await addNorthwind();
      await store.startTimer(client.id);
      now = now.add(const Duration(minutes: 20));
      await store.archiveClient(client.id);
      expect(store.isRunning, isFalse);
      expect(store.workspace.entries, hasLength(1));
      expect(store.workspace.activeClients, isEmpty);
      expect(
        store.workspace.clients,
        hasLength(1),
        reason: 'archived, not gone',
      );
    });
  });

  group('idle time is asked about, never assumed', () {
    test('asks after the threshold and deducts only when told to', () async {
      final client = await addNorthwind();
      await store.startTimer(client.id);

      now = now.add(const Duration(minutes: 5));
      expect(store.pendingIdleReview, isNull);

      now = now.add(const Duration(minutes: 20));
      final review = store.pendingIdleReview;
      expect(review, isNotNull);
      expect(review!.idleSeconds, 25 * 60);

      store.deductIdle(review);
      expect(store.session!.deductedSeconds, 25 * 60);
      expect(store.pendingIdleReview, isNull, reason: 'already answered');

      now = now.add(const Duration(minutes: 5));
      final entry = await store.stopTimer();
      expect(entry!.idleSeconds, 25 * 60);
      expect(entry.workedSeconds, 5 * 60);
      expect(entry.elapsedSeconds, 30 * 60, reason: 'what was on the clock');
    });

    test('keeping the time leaves the session whole', () async {
      final client = await addNorthwind();
      await store.startTimer(client.id);
      now = now.add(const Duration(minutes: 25));
      store.keepIdle();
      expect(store.session!.deductedSeconds, 0);
      expect(store.pendingIdleReview, isNull);

      final entry = await store.stopTimer();
      expect(entry!.workedSeconds, 25 * 60);
      expect(entry.idleSeconds, 0);
    });

    test('a tap keeps the question away', () async {
      final client = await addNorthwind();
      await store.startTimer(client.id);
      now = now.add(const Duration(minutes: 9));
      store.noteInteraction();
      now = now.add(const Duration(minutes: 9));
      expect(store.pendingIdleReview, isNull);
      now = now.add(const Duration(minutes: 2));
      expect(store.pendingIdleReview, isNotNull);
    });

    test('says so when the system had the app in the background', () async {
      final client = await addNorthwind();
      await store.startTimer(client.id);
      store.noteBackgrounded();
      now = now.add(const Duration(minutes: 20));
      expect(store.pendingIdleReview!.reason, 'This app was in the background');
    });

    test('is silent when the owner turned it off', () async {
      await store.setIdlePolicy(const IdlePolicy(enabled: false));
      final client = await addNorthwind();
      await store.startTimer(client.id);
      now = now.add(const Duration(hours: 4));
      expect(store.pendingIdleReview, isNull);
    });
  });

  group('time added by hand', () {
    test('is accepted within a day, and refused outside it', () async {
      final client = await addNorthwind();
      expect(
        await store.addManualEntry(
          clientId: client.id,
          startedAt: now,
          workedSeconds: 3600,
          task: 'Client call',
        ),
        isNotNull,
      );
      expect(
        await store.addManualEntry(
          clientId: client.id,
          startedAt: now,
          workedSeconds: 0,
        ),
        isNull,
      );
      expect(
        await store.addManualEntry(
          clientId: client.id,
          startedAt: now,
          workedSeconds: 25 * 3600,
        ),
        isNull,
      );
      expect(
        await store.addManualEntry(
          clientId: 'nobody',
          startedAt: now,
          workedSeconds: 3600,
        ),
        isNull,
      );
      expect(store.workspace.entries, hasLength(1));
    });
  });

  group('raising an invoice', () {
    Future<Client> withHours({
      Money rate = const Money(2500, Currency.usd),
    }) async {
      final client = await addNorthwind(rate: rate);
      await store.addManualEntry(
        clientId: client.id,
        startedAt: now,
        workedSeconds: 68 * 60,
        task: 'Inbox triage',
      );
      await store.addManualEntry(
        clientId: client.id,
        startedAt: now,
        workedSeconds: 30 * 60,
        task: 'Research',
      );
      return client;
    }

    test('bills the unbilled hours and freezes them', () async {
      final client = await withHours();
      final invoice = await store.draftInvoiceFor(
        client.id,
        rate: usdRate('56.25'),
      );
      expect(invoice, isNotNull);
      expect(invoice!.number, '2026-001');
      expect(invoice.lines, hasLength(2));
      expect(invoice.status, InvoiceStatus.draft);
      // 1.25 h + 0.50 h at $25 = $31.25 + $12.50
      expect(invoice.total, const Money(4375, Currency.usd));
      expect(invoice.homeTotal!.minor, 175781 + 70313);

      expect(store.workspace.unbilledSecondsFor(client.id), 0);
      expect(
        store.workspace.entries.every((e) => e.invoiceId == invoice.id),
        isTrue,
      );
      // A billed entry cannot be deleted.
      await store.deleteEntry(store.workspace.entries.first.id);
      expect(store.workspace.entries, hasLength(2));
    });

    test('refuses when there is nothing to bill', () async {
      final client = await addNorthwind();
      expect(await store.draftInvoiceFor(client.id), isNull);
    });

    test('refuses a foreign invoice with no rate anywhere', () async {
      final client = await withHours();
      expect(
        await store.draftInvoiceFor(client.id),
        isNull,
        reason: 'the app will not raise a document it cannot state in pesos',
      );
      expect(store.workspace.unbilledSecondsFor(client.id), 98 * 60);
    });

    test('uses the rate book when no rate is passed', () async {
      final client = await withHours();
      await store.recordRate(usdRate('57.00'));
      final invoice = await store.draftInvoiceFor(client.id);
      expect(invoice!.ratesUsed.single.text, '57.00');
    });

    test('a peso client needs no rate at all', () async {
      final client = await store.addClient(
        name: 'Manila Co',
        hourlyRate: const Money(100000, Currency.php),
      );
      await store.addManualEntry(
        clientId: client.id,
        startedAt: now,
        workedSeconds: 3600,
      );
      final invoice = await store.draftInvoiceFor(client.id);
      expect(invoice!.currency, Currency.php);
      expect(invoice.homeTotal, const Money(100000, Currency.php));
    });

    test('numbers continue, and can be overridden', () async {
      final client = await withHours();
      final first = await store.draftInvoiceFor(
        client.id,
        rate: usdRate('56.25'),
      );
      await store.addManualEntry(
        clientId: client.id,
        startedAt: now,
        workedSeconds: 3600,
      );
      final second = await store.draftInvoiceFor(
        client.id,
        rate: usdRate('56.25'),
      );
      expect(first!.number, '2026-001');
      expect(second!.number, '2026-002');

      await store.setInvoiceNumber(second.id, 'OR-2026-77');
      expect(store.workspace.invoiceById(second.id)!.number, 'OR-2026-77');
      await store.setInvoiceNumber(second.id, '   ');
      expect(store.workspace.invoiceById(second.id)!.number, 'OR-2026-77');
    });

    test(
      'a draft can be restated at another rate; a sent one cannot',
      () async {
        final client = await withHours();
        final invoice = await store.draftInvoiceFor(
          client.id,
          rate: usdRate('56.25'),
        );
        await store.restateInvoice(invoice!.id, usdRate('57.50'));
        expect(
          store.workspace.invoiceById(invoice.id)!.ratesUsed.single.text,
          '57.50',
        );

        await store.markInvoiceSent(invoice.id);
        await store.restateInvoice(invoice.id, usdRate('60.00'));
        expect(
          store.workspace.invoiceById(invoice.id)!.ratesUsed.single.text,
          '57.50',
          reason: 'the client already has the old figure',
        );
      },
    );

    test('cancelling releases the hours and keeps the number', () async {
      final client = await withHours();
      final invoice = await store.draftInvoiceFor(
        client.id,
        rate: usdRate('56.25'),
      );
      await store.markInvoiceSent(invoice!.id);
      await store.cancelInvoice(invoice.id);

      final after = store.workspace.invoiceById(invoice.id)!;
      expect(after.status, InvoiceStatus.cancelled);
      expect(after.number, '2026-001', reason: 'no hole in the numbering');
      expect(store.workspace.unbilledSecondsFor(client.id), 98 * 60);
    });
  });

  group('recording what arrived', () {
    Future<(Client, Invoice)> billed() async {
      final client = await addNorthwind();
      await store.addManualEntry(
        clientId: client.id,
        startedAt: now,
        workedSeconds: 4 * 3600,
        task: 'Inbox triage',
      );
      final invoice = await store.draftInvoiceFor(
        client.id,
        rate: usdRate('57.00'),
      );
      await store.markInvoiceSent(invoice!.id);
      return (client, invoice);
    }

    test(
      'matches a payout to the open invoice and recognises the pesos',
      () async {
        final (client, invoice) = await billed();
        expect(invoice.total, const Money(10000, Currency.usd));

        final payout = await store.recordPayout(
          clientId: client.id,
          receivedAt: now,
          channel: PayoutChannel.wise,
          gross: const Money(10000, Currency.usd),
          fee: const Money(640, Currency.usd),
          rate: usdRate('56.25'),
          creditedHome: const Money(526000, Currency.php),
          reference: 'WISE-4821',
        );
        expect(payout, isNotNull);
        expect(payout!.allocations.single.invoiceId, invoice.id);

        final settlement = store.workspace.settlementFor(invoice.id)!;
        expect(settlement.isSettled, isTrue);
        expect(settlement.homeInvoiced!.minor, 570000);
        expect(settlement.homeReceived!.minor, 562500);
        expect(settlement.fxDifference!.minor, -7500);

        final log = store.workspace.incomeLog;
        expect(log.rows.single.home.minor, 526000);
        expect(log.rows.single.confirmed, isTrue);
        expect(log.invoicedNotYetReceived.isZero, isTrue);
      },
    );

    test('refuses a payout that does not make sense', () async {
      final (client, _) = await billed();
      Future<Payout?> attempt({
        Money gross = const Money(10000, Currency.usd),
        Money fee = const Money(0, Currency.usd),
        FxRate? rate,
        String clientId = '',
      }) => store.recordPayout(
        clientId: clientId.isEmpty ? client.id : clientId,
        receivedAt: now,
        channel: PayoutChannel.wise,
        gross: gross,
        fee: fee,
        rate: rate ?? usdRate('56.25'),
      );

      expect(await attempt(clientId: 'nobody'), isNull);
      expect(await attempt(gross: const Money(0, Currency.usd)), isNull);
      expect(await attempt(fee: const Money(-1, Currency.usd)), isNull);
      expect(
        await attempt(fee: const Money(20000, Currency.usd)),
        isNull,
        reason: 'a fee bigger than the transfer',
      );
      expect(
        await attempt(fee: const Money(100, Currency.php)),
        isNull,
        reason: 'a fee in another currency',
      );
      expect(
        await attempt(
          rate: FxRate.parse(
            '1.1',
            base: Currency.eur,
            quote: Currency.php,
            asOf: now,
          ),
        ),
        isNull,
        reason: 'a rate for the wrong currency',
      );
      expect(store.workspace.payouts, isEmpty);
    });

    test('a foreign payout with no rate is refused outright', () async {
      final (client, _) = await billed();
      expect(
        await store.recordPayout(
          clientId: client.id,
          receivedAt: now,
          channel: PayoutChannel.wise,
          gross: const Money(10000, Currency.usd),
          fee: const Money(0, Currency.usd),
        ),
        isNull,
      );
    });

    test('a part payment leaves the invoice open', () async {
      final (client, invoice) = await billed();
      await store.recordPayout(
        clientId: client.id,
        receivedAt: now,
        channel: PayoutChannel.payoneer,
        gross: const Money(6000, Currency.usd),
        fee: const Money(0, Currency.usd),
        rate: usdRate('56.25'),
      );
      final settlement = store.workspace.settlementFor(invoice.id)!;
      expect(settlement.isPartlyPaid, isTrue);
      expect(settlement.outstanding, const Money(4000, Currency.usd));
      expect(settlement.fxDifference, isNull, reason: 'still open');
    });

    test('money that arrived before the invoice can be re-matched', () async {
      final client = await addNorthwind();
      final early = await store.recordPayout(
        clientId: client.id,
        receivedAt: now,
        channel: PayoutChannel.gcash,
        gross: const Money(10000, Currency.usd),
        fee: const Money(0, Currency.usd),
        rate: usdRate('56.25'),
      );
      expect(early!.allocations, isEmpty);
      expect(early.unallocated, const Money(10000, Currency.usd));

      await store.addManualEntry(
        clientId: client.id,
        startedAt: now,
        workedSeconds: 4 * 3600,
      );
      final invoice = await store.draftInvoiceFor(
        client.id,
        rate: usdRate('56.25'),
      );
      await store.markInvoiceSent(invoice!.id);

      await store.reallocatePayout(early.id);
      expect(store.workspace.settlementFor(invoice.id)!.isSettled, isTrue);
    });

    test('deleting a payout reopens what it settled', () async {
      final (client, invoice) = await billed();
      final payout = await store.recordPayout(
        clientId: client.id,
        receivedAt: now,
        channel: PayoutChannel.wise,
        gross: const Money(10000, Currency.usd),
        fee: const Money(0, Currency.usd),
        rate: usdRate('56.25'),
      );
      expect(store.workspace.settlementFor(invoice.id)!.isSettled, isTrue);
      await store.deletePayout(payout!.id);
      expect(store.workspace.settlementFor(invoice.id)!.isUnpaid, isTrue);
      expect(store.workspace.incomeLog.rows, isEmpty);
    });

    test('a payout remembers the rate even after the book moves on', () async {
      final (client, _) = await billed();
      final payout = await store.recordPayout(
        clientId: client.id,
        receivedAt: now,
        channel: PayoutChannel.wise,
        gross: const Money(10000, Currency.usd),
        fee: const Money(0, Currency.usd),
        rate: usdRate('56.25'),
      );
      final before = payout!.expectedHome;

      await store.recordRate(usdRate('99.99'));
      final after = store.workspace.payouts.single.expectedHome;
      expect(after, before, reason: 'the rate lives on the payout');
      expect(store.workspace.fxBook.latestFor(Currency.usd)!.text, '99.99');
    });
  });

  group('outstanding across currencies', () {
    test('is reported per currency, never added together', () async {
      final usd = await addNorthwind();
      final php = await store.addClient(
        name: 'Manila Co',
        hourlyRate: const Money(100000, Currency.php),
      );
      for (final client in [usd, php]) {
        await store.addManualEntry(
          clientId: client.id,
          startedAt: now,
          workedSeconds: 3600,
        );
        final invoice = await store.draftInvoiceFor(
          client.id,
          rate: usdRate('56.25'),
        );
        await store.markInvoiceSent(invoice!.id);
      }
      final outstanding = store.workspace.outstandingByCurrency;
      expect(outstanding, hasLength(2));
      expect(outstanding.map((m) => m.currency.code), ['PHP', 'USD']);
      expect(
        outstanding.firstWhere((m) => m.currency == Currency.usd).minor,
        2500,
      );
    });
  });

  group('the whole book', () {
    test('survives being written and read back', () async {
      final client = await addNorthwind();
      await store.addManualEntry(
        clientId: client.id,
        startedAt: now,
        workedSeconds: 4 * 3600,
        task: 'Inbox triage',
      );
      final invoice = await store.draftInvoiceFor(
        client.id,
        rate: usdRate('56.2345'),
      );
      await store.markInvoiceSent(invoice!.id);
      await store.recordPayout(
        clientId: client.id,
        receivedAt: now,
        channel: PayoutChannel.gcash,
        gross: const Money(10000, Currency.usd),
        fee: const Money(640, Currency.usd),
        rate: usdRate('56.2345'),
        creditedHome: const Money(525000, Currency.php),
      );
      await store.setTaxSettings(
        store.workspace.tax.copyWith(registeredName: 'Juan Dela Cruz'),
      );

      final back = Workspace.fromJson(store.workspace.toJson());
      expect(back.clients, hasLength(1));
      expect(back.entries, hasLength(1));
      expect(back.invoices, hasLength(1));
      expect(back.payouts, hasLength(1));
      expect(back.tax.registeredName, 'Juan Dela Cruz');
      expect(
        back.invoiceById(invoice.id)!.homeTotal,
        store.workspace.invoiceById(invoice.id)!.homeTotal,
        reason: 'the same pesos, to the centavo, after a round trip',
      );
      expect(
        back.incomeLog.grossReceipts,
        store.workspace.incomeLog.grossReceipts,
      );
    });

    test('an empty or damaged document opens as an empty book', () {
      expect(Workspace.fromJson(null).isEmpty, isTrue);
      expect(Workspace.fromJson('nonsense').isEmpty, isTrue);
      expect(Workspace.fromJson({'clients': 'oops'}).isEmpty, isTrue);
    });

    test('says so when the device will not store anything', () async {
      final client = await addNorthwind();
      expect(store.saveError, isNotNull);
      expect(
        store.workspace.clientById(client.id),
        isNotNull,
        reason: 'the book still works, it just cannot be kept',
      );
    });

    test('can be emptied', () async {
      await addNorthwind();
      await store.deleteEverything();
      expect(store.workspace.isEmpty, isTrue);
      expect(store.isRunning, isFalse);
    });
  });
}
