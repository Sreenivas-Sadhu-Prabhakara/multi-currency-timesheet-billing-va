import 'package:flutter/material.dart';

import '../domain/client.dart';
import '../domain/invoice.dart';
import '../domain/money.dart';
import '../domain/payout.dart';
import '../domain/timesheet.dart';
import 'app_scope.dart';
import 'invoice_screen.dart';
import 'rate_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

/// Invoices: what is ready to bill, what has been billed, and what is still
/// owed - kept in each client's own currency, never added together.
class InvoicesTab extends StatelessWidget {
  const InvoicesTab({super.key});

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final workspace = store.workspace;
    final settlements = workspace.settlements
      ..sort((a, b) => b.invoice.issuedAt.compareTo(a.invoice.issuedAt));
    final outstanding = workspace.outstandingByCurrency;
    final ready = [
      for (final client in workspace.activeClients)
        if (workspace.unbilledSecondsFor(client.id) > 0) client,
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      children: [
        SectionCard(
          title: 'Still owed',
          note:
              'One line per currency. Amounts in different currencies are '
              'never added up - only the peso income log converts, and only '
              'at a rate you entered.',
          children: [
            if (outstanding.isEmpty)
              const EmptyNote('Nothing outstanding.')
            else
              for (final amount in outstanding)
                FigureRow(
                  label: amount.currency.label,
                  value: amount.withCode,
                  strong: true,
                ),
          ],
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Ready to bill',
          note: 'Unbilled hours, grouped by task when the invoice is raised.',
          children: [
            if (ready.isEmpty)
              const EmptyNote(
                'No unbilled hours. Track some time and it will show up here.',
              )
            else
              for (final client in ready) _ReadyRow(client: client),
          ],
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Invoices',
          children: [
            if (settlements.isEmpty)
              const EmptyNote('No invoices yet.')
            else
              for (final settlement in settlements)
                _InvoiceRow(settlement: settlement),
          ],
        ),
      ],
    );
  }
}

class _ReadyRow extends StatelessWidget {
  const _ReadyRow({required this.client});

  final Client client;

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final seconds = store.workspace.unbilledSecondsFor(client.id);
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(client.name, style: theme.textTheme.titleMedium),
                Text(
                  '${formatDuration(seconds)} worked, '
                  '${formatHoursDecimal(client.billableSeconds(seconds))} h '
                  'billable',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          MoneyText(client.chargeFor(seconds)),
          const SizedBox(width: 8),
          FilledButton(
            // The theme makes buttons full width, which is right in a column
            // and an infinite-width crash inside a row.
            style: FilledButton.styleFrom(
              minimumSize: const Size(96, AppTheme.tapTarget),
            ),
            onPressed: () => _raise(context, client),
            child: const Text('Invoice'),
          ),
        ],
      ),
    );
  }

  Future<void> _raise(BuildContext context, Client client) async {
    final store = WorkspaceScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    var rate = client.currency == Currency.home
        ? null
        : store.workspace.fxBook.asOfFor(client.currency, store.now);

    if (client.currency != Currency.home) {
      // A foreign invoice has to be statable in pesos, so the rate is asked
      // for up front rather than left blank and discovered at filing time.
      rate = await showRateSheet(context, base: client.currency, initial: rate);
      if (rate == null) return;
    }

    final invoice = await store.draftInvoiceFor(client.id, rate: rate);
    if (invoice == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Nothing to bill for this client.')),
      );
      return;
    }
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (context) => InvoiceScreen(invoiceId: invoice.id),
      ),
    );
  }
}

class _InvoiceRow extends StatelessWidget {
  const _InvoiceRow({required this.settlement});

  final Settlement settlement;

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final invoice = settlement.invoice;
    final client = store.workspace.clientById(invoice.clientId);
    final theme = Theme.of(context);
    final home = invoice.homeTotal;

    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => InvoiceScreen(invoiceId: invoice.id),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '${invoice.number} - ${client?.name ?? 'Unknown'}',
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Tag(
                        invoice.status == InvoiceStatus.draft
                            ? 'Draft'
                            : settlement.label,
                        ink: settlement.isSettled && !invoice.isCancelled
                            ? AppTheme.creditInk
                            : null,
                      ),
                    ],
                  ),
                  Text(
                    '${dayLabel(invoice.issuedAt)} - '
                    '${formatHoursDecimal(invoice.billableSeconds)} h'
                    '${home == null ? '' : ' - ${home.withCode}'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                MoneyText(invoice.total),
                if (settlement.outstanding.isPositive &&
                    !invoice.isCancelled &&
                    invoice.status != InvoiceStatus.draft)
                  Text(
                    '${settlement.outstanding.withCode} open',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppTheme.debitInk,
                    ),
                  ),
              ],
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}
