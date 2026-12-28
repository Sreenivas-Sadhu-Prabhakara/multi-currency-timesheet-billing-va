import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vatimesheet/data/workspace_repository.dart';
import 'package:vatimesheet/data/workspace_store.dart';
import 'package:vatimesheet/domain/bir_log.dart';
import 'package:vatimesheet/domain/client.dart';
import 'package:vatimesheet/domain/money.dart';
import 'package:vatimesheet/main.dart';

/// These run the real widget tree over a book held in memory, so they cover
/// the things a unit test cannot: that a client can actually be added through
/// the form, that an invoice can be raised through the screen, and that the
/// app refuses to raise a foreign invoice until a rate has been typed in.
///
/// `WorkspaceRepository.unavailable()` keeps the test off the storage plugin;
/// the store, the screens and the arithmetic are the real ones.
Future<WorkspaceStore> pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(900, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final store = WorkspaceStore(WorkspaceRepository.unavailable());
  await tester.pumpWidget(VaTimesheetApp(store: store));
  await tester.pumpAndSettle();
  return store;
}

Future<void> addClient(
  WidgetTester tester, {
  required String name,
  required String rate,
  String currency = 'USD - US dollar',
}) async {
  await tester.tap(find.widgetWithText(TextButton, 'Add'));
  await tester.pumpAndSettle();

  await tester.enterText(find.widgetWithText(TextField, 'Client name'), name);
  await tester.pumpAndSettle();

  if (currency != 'USD - US dollar') {
    await tester.tap(find.byType(DropdownButtonFormField<Currency>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(currency).last);
    await tester.pumpAndSettle();
  }

  await tester.enterText(
    find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          (w.decoration?.labelText?.startsWith('Rate per hour') ?? false),
    ),
    rate,
  );
  await tester.pumpAndSettle();

  await tester.tap(find.widgetWithText(FilledButton, 'Add client'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an empty book says what to do first', (tester) async {
    await pumpApp(tester);

    expect(find.text('Track'), findsWidgets);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Clients'), findsOneWidget);
    expect(
      find.textContaining('No clients yet'),
      findsOneWidget,
      reason: 'the empty state tells the user what is missing',
    );
    expect(
      find.textContaining('nowhere to keep the book'),
      findsOneWidget,
      reason: 'a device with no storage is flagged before any work is lost',
    );
  });

  testWidgets('a client can be added through the form', (tester) async {
    final store = await pumpApp(tester);
    await addClient(tester, name: 'Northwind Ltd', rate: '25');

    expect(store.workspace.clients, hasLength(1));
    final client = store.workspace.clients.single;
    expect(client.name, 'Northwind Ltd');
    expect(client.hourlyRate, const Money(2500, Currency.usd));
    expect(find.text('Northwind Ltd'), findsOneWidget);
    expect(find.text('USD'), findsOneWidget);
  });

  testWidgets('the rate field refuses more decimals than the currency has', (
    tester,
  ) async {
    final store = await pumpApp(tester);

    await tester.tap(find.widgetWithText(TextButton, 'Add'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Client name'),
      'Tokyo client',
    );
    await tester.enterText(
      find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.labelText?.startsWith('Rate per hour') ?? false),
      ),
      '25.555',
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Write it like 25'), findsOneWidget);
    final save = find.widgetWithText(FilledButton, 'Add client');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(store.workspace.clients, isEmpty);
  });

  testWidgets('the rounding rule is shown as a worked example', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.widgetWithText(TextButton, 'Add'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.labelText?.startsWith('Rate per hour') ?? false),
      ),
      '25',
    );
    await tester.pumpAndSettle();

    expect(
      find.text('68 minutes worked bills as 1.25 h = USD 31.25.'),
      findsOneWidget,
      reason: '"nearest 15 minutes" means nothing until you see it applied',
    );
  });

  testWidgets('hours added by hand reach the timesheet and the invoice tab', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await addClient(tester, name: 'Northwind Ltd', rate: '25');

    await tester.tap(find.byTooltip('Add time by hand'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Hours'), '2');
    await tester.enterText(find.widgetWithText(TextField, 'Minutes'), '30');
    await tester.pumpAndSettle();
    expect(find.text('Billable: 2.50 h = USD 62.50'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Add to the timesheet'));
    await tester.pumpAndSettle();

    expect(store.workspace.entries, hasLength(1));
    expect(store.workspace.entries.single.workedSeconds, 9000);
    expect(find.text('Recent entries'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Ready to bill'), findsOneWidget);
    expect(find.textContaining('2h 30m worked'), findsOneWidget);
  });

  testWidgets('a foreign invoice cannot be raised without a rate', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await addClient(tester, name: 'Northwind Ltd', rate: '25');

    await tester.tap(find.byTooltip('Add time by hand'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Hours'), '4');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add to the timesheet'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Invoice'));
    await tester.pumpAndSettle();

    // The rate sheet is the gate, and it says where the figure must come from.
    expect(find.text('Rate for USD to PHP'), findsOneWidget);
    expect(find.textContaining('never looks a rate up'), findsOneWidget);
    final use = find.widgetWithText(FilledButton, 'Use this rate');
    expect(
      tester.widget<FilledButton>(use).onPressed,
      isNull,
      reason: 'no rate typed, no invoice',
    );
    expect(store.workspace.invoices, isEmpty);

    await tester.enterText(find.byType(TextField).first, '56.25');
    await tester.pumpAndSettle();
    expect(find.text('1 USD = 56.25 PHP'), findsOneWidget);
    expect(find.text('PHP 5,625.00'), findsWidgets, reason: '100 USD');

    await tester.tap(use);
    await tester.pumpAndSettle();

    // Straight onto the invoice, with every figure it was built from.
    expect(store.workspace.invoices, hasLength(1));
    final invoice = store.workspace.invoices.single;
    expect(invoice.total, const Money(10000, Currency.usd));
    expect(invoice.homeTotal!.minor, 562500);
    expect(find.text('Invoice 2026-001'), findsOneWidget);
    expect(find.text('USD 100.00'), findsWidgets);
    expect(find.text('In pesos'), findsOneWidget);
    expect(find.text('PHP 5,625.00'), findsWidgets);
    expect(find.text('Rates used'), findsOneWidget);
    expect(find.text('The hours behind it'), findsOneWidget);
  });

  testWidgets('a peso client needs no rate and bills straight away', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await addClient(
      tester,
      name: 'Manila Co',
      rate: '1000',
      currency: 'PHP - Philippine peso',
    );
    expect(store.workspace.clients.single.currency, Currency.php);

    await tester.tap(find.byTooltip('Add time by hand'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Hours'), '3');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add to the timesheet'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Invoice'));
    await tester.pumpAndSettle();

    expect(store.workspace.invoices, hasLength(1));
    expect(
      store.workspace.invoices.single.total,
      const Money(300000, Currency.php),
    );
  });

  testWidgets('the income tab explains what it is and is not', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byIcon(Icons.account_balance_outlined));
    await tester.pumpAndSettle();

    expect(find.text('Gross sales and receipts'), findsOneWidget);
    expect(
      find.textContaining('percentage tax and VAT are stated on gross sales'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Nothing billed or received yet'),
      findsOneWidget,
    );

    await tester.scrollUntilVisible(
      find.text('What this log is, and is not'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('does not fill in or submit'), findsOneWidget);
    expect(find.textContaining('Check the current rules'), findsOneWidget);
  });

  testWidgets('settings state the rules used and what the app will not do', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

    expect(
      find.text('Rates and thresholds - check current rules'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(TextField, 'VAT registration threshold'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(TextField, 'Percentage tax rate'),
      findsOneWidget,
    );

    await tester.scrollUntilVisible(
      find.text('What this app does not do'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('No account, no server, no sync'),
      findsOneWidget,
    );
    expect(
      find.textContaining('It cannot see your whole computer'),
      findsOneWidget,
    );
  });

  testWidgets('money in is blocked until there is a client', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byIcon(Icons.south_east_outlined));
    await tester.pumpAndSettle();

    final button = find.widgetWithText(FilledButton, 'Money came in');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(find.text('Add a client first.'), findsOneWidget);
  });

  testWidgets(
    'the income tab counts a billed invoice and flags money with no invoice, '
    'on a phone at 1.3x text',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final store = WorkspaceStore(
        WorkspaceRepository.unavailable(),
        clock: () => DateTime(2026, 5, 10, 9),
      );
      final client = await store.addClient(
        name: 'Makati Co',
        hourlyRate: const Money(100000, Currency.php),
        zeroRatedVat: false,
      );
      await store.addManualEntry(
        clientId: client.id,
        startedAt: DateTime(2026, 5, 4, 9),
        workedSeconds: 2 * 3600,
      );
      final invoice = await store.draftInvoiceFor(client.id);
      await store.markInvoiceSent(invoice!.id);
      // 5,000 lands: 2,000 settles the invoice, 3,000 has no invoice.
      await store.recordPayout(
        clientId: client.id,
        receivedAt: DateTime(2026, 5, 10),
        channel: PayoutChannel.gcash,
        gross: const Money(500000, Currency.php),
        fee: const Money(0, Currency.php),
        creditedHome: const Money(500000, Currency.php),
      );

      await tester.pumpWidget(VaTimesheetApp(store: store));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.account_balance_outlined));
      await tester.pumpAndSettle();

      final summary = store.workspace.incomeLog.summaryFor(
        const TaxQuarter(2026, 2),
      );
      expect(summary.grossSales, const Money(200000, Currency.php));
      expect(summary.grossReceipts, const Money(500000, Currency.php));
      expect(summary.unbilled, const Money(300000, Currency.php));

      await tester.scrollUntilVisible(
        find.textContaining('PHP 3,000.00 received this quarter is not tied'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
