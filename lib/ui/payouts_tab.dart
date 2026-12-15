import 'package:flutter/material.dart';

import '../domain/payout.dart';
import 'app_scope.dart';
import 'payout_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

/// Money in: what actually landed, matched against what was invoiced, with the
/// fee and the exchange difference separated out.
class PayoutsTab extends StatelessWidget {
  const PayoutsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final workspace = store.workspace;
    final payouts = workspace.payoutsNewestFirst;
    final costs = channelCosts(workspace.payouts);

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      children: [
        SectionCard(
          title: 'Record a payout',
          note:
              'Enter it from the receipt: gross, fee, rate, and the pesos '
              'that landed. The app matches it to the open invoices itself.',
          children: [
            FilledButton.icon(
              onPressed: workspace.activeClients.isEmpty
                  ? null
                  : () => showPayoutSheet(context),
              icon: const Icon(Icons.south_east),
              label: const Text('Money came in'),
            ),
            if (workspace.activeClients.isEmpty)
              const EmptyNote('Add a client first.'),
          ],
        ),
        const SizedBox(height: 12),
        if (costs.isNotEmpty) ...[
          SectionCard(
            title: 'What each channel costs you',
            note:
                'Stated fees plus the spread the provider did not state - '
                'the only comparison that means anything. Needs the pesos that '
                'landed to be entered.',
            children: [
              for (final cost in costs)
                FigureRow(
                  label:
                      '${cost.channel.label}'
                      '${cost.channel.isEWallet ? ' (e-wallet)' : ''}',
                  sub:
                      '${cost.payouts} payout${cost.payouts == 1 ? '' : 's'} - '
                      'fees ${cost.feesHome.withCode}'
                      '${cost.varianceHome.isZero ? '' : ' - variance ${cost.varianceHome.withCode}'}',
                  value: cost.costText,
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        SectionCard(
          title: 'Payouts',
          children: [
            if (payouts.isEmpty)
              const EmptyNote(
                'Nothing recorded yet. A payout is what turns an invoice into '
                'income - the income log is built from these, not from the '
                'invoices.',
              )
            else
              for (final payout in payouts) _PayoutRow(payout: payout),
          ],
        ),
      ],
    );
  }
}

class _PayoutRow extends StatelessWidget {
  const _PayoutRow({required this.payout});

  final Payout payout;

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final workspace = store.workspace;
    final client = workspace.clientById(payout.clientId);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final income = payout.incomeHome;
    final variance = payout.variance;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            client?.name ?? 'Unknown client',
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tag(payout.channel.label),
                        if (payout.incomeIsEstimated) ...[
                          const SizedBox(width: 6),
                          const Tag('computed', ink: AppTheme.estimateInk),
                        ],
                      ],
                    ),
                    Text(
                      '${dayLabel(payout.receivedAt)}'
                      '${payout.reference.isEmpty ? '' : ' - ${payout.reference}'}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  MoneyText(payout.gross),
                  if (income != null)
                    Text(
                      income.withCode,
                      style: AppTheme.figures.copyWith(
                        fontSize: 13,
                        color: AppTheme.amountInk(income.minor, scheme),
                      ),
                    ),
                ],
              ),
              IconButton(
                tooltip: 'Delete this payout',
                onPressed: () => _confirmDelete(context, payout),
                icon: const Icon(Icons.delete_outline, size: 20),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 2, top: 4),
            child: Text(
              _breakdown(payout),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          if (variance != null && !variance.isZero)
            Padding(
              padding: const EdgeInsets.only(left: 2, top: 2),
              child: Text(
                '${variance.isNegative ? 'Short by' : 'Over by'} '
                '${variance.abs.withCode} against the stated fee and rate - '
                'usually a spread the provider did not show.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppTheme.amountInk(variance.minor, scheme),
                ),
              ),
            ),
          if (payout.allocations.isEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 2, top: 2),
              child: Text(
                'Not matched to an invoice. Raise and send the invoice, then '
                'use "Re-match" below.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppTheme.estimateInk,
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(left: 2, top: 2),
              child: Text(
                'Settles ${payout.allocations.map((a) => workspace.invoiceById(a.invoiceId)?.number ?? '?').join(', ')}'
                '${payout.unallocated.isZero ? '' : ' - ${payout.unallocated.withCode} unmatched'}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => store.reallocatePayout(payout.id),
              child: const Text('Re-match to invoices'),
            ),
          ),
        ],
      ),
    );
  }

  String _breakdown(Payout payout) {
    final parts = <String>['gross ${payout.gross.withCode}'];
    if (payout.fee.isPositive) parts.add('fee ${payout.fee.withCode}');
    final rate = payout.rate;
    if (rate != null) parts.add('at ${rate.text}');
    final expected = payout.expectedHome;
    if (expected != null) {
      parts.add(
        payout.incomeIsEstimated
            ? 'computed ${expected.withCode}'
            : 'expected ${expected.withCode}',
      );
    }
    final credited = payout.creditedHome;
    if (credited != null) parts.add('landed ${credited.withCode}');
    return parts.join(' - ');
  }

  Future<void> _confirmDelete(BuildContext context, Payout payout) async {
    final store = WorkspaceScope.read(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this payout?'),
        content: const Text(
          'It will come out of the income log, and the invoices it settled go '
          'back to open. There is no copy anywhere else.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok ?? false) await store.deletePayout(payout.id);
  }
}
