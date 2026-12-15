import 'package:flutter/material.dart';

import '../domain/export.dart';
import '../domain/invoice.dart';
import '../domain/money.dart';
import '../domain/payout.dart';
import '../domain/timesheet.dart';
import 'app_scope.dart';
import 'rate_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

/// One invoice, with every figure it was built from on the same page: the
/// hours, the rate, the amount, the exchange rate used and the peso value that
/// follows from it.
///
/// The point of this screen is that nothing on it is a mystery. Any number can
/// be re-derived from the two above it.
class InvoiceScreen extends StatelessWidget {
  const InvoiceScreen({required this.invoiceId, super.key});

  final String invoiceId;

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final invoice = store.workspace.invoiceById(invoiceId);
    if (invoice == null) {
      return const Scaffold(
        body: Center(child: Text('This invoice is no longer in the book.')),
      );
    }
    final client = store.workspace.clientById(invoice.clientId);
    final settlement = store.workspace.settlementFor(invoiceId);
    final home = invoice.homeTotal;

    return Scaffold(
      appBar: AppBar(title: Text('Invoice ${invoice.number}')),
      body: Centred(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
          children: [
            SectionCard(
              title: client?.name ?? 'Unknown client',
              note:
                  '${invoice.status.label} - issued '
                  '${dayLabel(invoice.issuedAt)}',
              trailing: Tag(settlement?.label ?? invoice.status.label),
              children: [
                for (final line in invoice.lines)
                  FigureRow(
                    label: line.description,
                    sub:
                        '${line.hoursText} at ${line.ratePerHour.withCode}/h'
                        '${line.fxRate == null ? '' : ' - ${line.fxRate!.text} ₱/${line.currency.code}'}',
                    value: line.amount.format(),
                  ),
                const Divider(height: 20),
                FigureRow(
                  label: 'Total',
                  value: invoice.total.withCode,
                  strong: true,
                ),
                if (invoice.currency != Currency.home)
                  FigureRow(
                    label: 'In pesos',
                    sub: home == null
                        ? 'No rate recorded on a line - the app will not '
                              'guess one.'
                        : 'Each line converted at its own stored rate, then '
                              'added, so the total matches the lines.',
                    value: home?.withCode ?? '-',
                    strong: true,
                  ),
              ],
            ),
            if (invoice.ratesUsed.isNotEmpty) ...[
              const SizedBox(height: 12),
              SectionCard(
                title: 'Rates used',
                note:
                    'Stored on the invoice. Changing the rate book later '
                    'never changes this document.',
                children: [
                  for (final rate in invoice.ratesUsed)
                    FigureRow(
                      label: rate.sentence,
                      sub:
                          '${dayLabel(rate.asOf)}'
                          '${rate.source.isEmpty ? '' : ' - ${rate.source}'}',
                      value: '',
                    ),
                ],
              ),
            ],
            if (settlement != null && !invoice.isCancelled) ...[
              const SizedBox(height: 12),
              _SettlementCard(settlement: settlement),
            ],
            const SizedBox(height: 12),
            _HoursCard(invoice: invoice),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Actions',
              children: [
                if (invoice.status == InvoiceStatus.draft) ...[
                  FilledButton(
                    onPressed: () => store.markInvoiceSent(invoice.id),
                    child: const Text('Mark as sent'),
                  ),
                  const SizedBox(height: 8),
                  if (invoice.currency != Currency.home)
                    OutlinedButton(
                      onPressed: () async {
                        final rate = await showRateSheet(
                          context,
                          base: invoice.currency,
                          initial: invoice.ratesUsed.isEmpty
                              ? null
                              : invoice.ratesUsed.first,
                        );
                        if (rate != null) {
                          await store.restateInvoice(invoice.id, rate);
                        }
                      },
                      child: const Text('Change the rate on this draft'),
                    ),
                ],
                if (!invoice.isCancelled) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => _confirmCancel(context, invoice),
                    child: const Text('Cancel this invoice'),
                  ),
                ],
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => _editNumber(context, invoice),
                  child: const Text('Change the invoice number'),
                ),
              ],
            ),
            if (client != null) ...[
              const SizedBox(height: 12),
              SectionCard(
                title: 'Send it',
                note:
                    'Plain text, ready to paste into an email. The app does '
                    'not send anything itself.',
                children: [
                  CopyableText(
                    title: 'invoice',
                    lines: 14,
                    text: invoiceText(
                      invoice: invoice,
                      client: client,
                      settings: store.workspace.tax,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _confirmCancel(BuildContext context, Invoice invoice) async {
    final store = WorkspaceScope.read(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Cancel invoice ${invoice.number}?'),
        content: const Text(
          'The number stays in the book marked cancelled, and the hours go '
          'back to unbilled so you can raise a corrected invoice. Money '
          'already matched to it stays in the income log.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Cancel invoice'),
          ),
        ],
      ),
    );
    if (ok ?? false) await store.cancelInvoice(invoice.id);
  }

  Future<void> _editNumber(BuildContext context, Invoice invoice) async {
    final store = WorkspaceScope.read(context);
    final controller = TextEditingController(text: invoice.number);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Invoice number'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            helperText:
                'Philippine invoice numbering is set by the BIR when it '
                'approves your invoices. Use your own series.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value != null) await store.setInvoiceNumber(invoice.id, value);
  }
}

class _SettlementCard extends StatelessWidget {
  const _SettlementCard({required this.settlement});

  final Settlement settlement;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fx = settlement.fxDifference;
    return SectionCard(
      title: 'Money received',
      note: 'Matched from the payouts you recorded, oldest invoice first.',
      children: [
        FigureRow(
          label: 'Received',
          value: settlement.received.withCode,
          ink: AppTheme.amountInk(settlement.received.minor, scheme),
        ),
        FigureRow(
          label: 'Still open',
          value: settlement.outstanding.withCode,
          ink: AppTheme.amountInk(-settlement.outstanding.minor, scheme),
        ),
        if (settlement.homeInvoiced != null)
          FigureRow(
            label: 'Invoiced, in pesos',
            sub: 'At the rate on the invoice',
            value: settlement.homeInvoiced!.withCode,
          ),
        if (settlement.homeReceived != null && !settlement.homeReceived!.isZero)
          FigureRow(
            label: 'Received, in pesos',
            sub: 'At the rate on each payout',
            value: settlement.homeReceived!.withCode,
          ),
        if (fx != null)
          FigureRow(
            label: 'Exchange difference',
            sub: fx.isNegative
                ? 'Fewer pesos arrived than the invoice stated.'
                : 'More pesos arrived than the invoice stated.',
            value: fx.withCode,
            ink: AppTheme.amountInk(fx.minor, scheme),
            strong: true,
          ),
      ],
    );
  }
}

class _HoursCard extends StatelessWidget {
  const _HoursCard({required this.invoice});

  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    final workspace = WorkspaceScope.of(context).workspace;
    final entries =
        workspace.entries.where((e) => e.invoiceId == invoice.id).toList()
          ..sort((a, b) => a.startedAt.compareTo(b.startedAt));

    return SectionCard(
      title: 'The hours behind it',
      note: entries.isEmpty
          ? null
          : 'What the client can ask to see. Idle time already taken off is '
                'shown so the deduction is on the record too.',
      children: [
        if (entries.isEmpty)
          const EmptyNote(
            'The hours for this invoice are no longer linked to it - the '
            'invoice was cancelled and its time released.',
          )
        else
          for (final entry in entries)
            FigureRow(
              label: entry.task.isEmpty ? 'Hours worked' : entry.task,
              sub:
                  '${stampLabel(entry.startedAt)}'
                  '${entry.idleSeconds > 0 ? ' - ${formatDuration(entry.idleSeconds)} idle off' : ''}',
              value: formatDuration(entry.workedSeconds),
            ),
      ],
    );
  }
}
