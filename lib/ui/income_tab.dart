import 'package:flutter/material.dart';

import '../domain/bir_log.dart';
import '../domain/export.dart';
import '../domain/money.dart';
import 'app_scope.dart';
import 'theme.dart';
import 'widgets.dart';

/// The peso income log: gross receipts, by quarter, built from the money that
/// actually arrived.
///
/// Everything on this screen is arithmetic on figures the owner entered. The
/// app does not tell anyone what they owe, and says so on the page rather than
/// in a footnote nobody reads.
class IncomeTab extends StatelessWidget {
  const IncomeTab({super.key});

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final workspace = store.workspace;
    final log = workspace.incomeLog;
    final tax = workspace.tax;
    final now = store.now;
    final thresholdPercent = log.thresholdPercent(now);
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      children: [
        if (log.missingRateCount > 0) ...[
          Caution(
            '${log.missingRateCount} payout'
            '${log.missingRateCount == 1 ? ' has' : 's have'} no exchange rate '
            'recorded, so ${log.missingRateCount == 1 ? 'it is' : 'they are'} '
            'missing from every peso total below.',
          ),
          const SizedBox(height: 12),
        ],
        SectionCard(
          title: 'Gross receipts, all time',
          note:
              'Income is counted when the money arrives, not when the '
              'invoice is raised - Philippine percentage tax and VAT are '
              'stated on gross receipts.',
          children: [
            FigureRow(
              label: 'Received',
              value: log.grossReceipts.withCode,
              strong: true,
              ink: AppTheme.amountInk(log.grossReceipts.minor, scheme),
            ),
            FigureRow(
              label: 'Invoiced and still open',
              sub: 'Not income yet. At the rate on each invoice.',
              value: log.invoicedNotYetReceived.withCode,
            ),
            const Divider(height: 20),
            FigureRow(
              label: 'Last 12 months',
              sub: 'The window the VAT registration threshold is tested on.',
              value: log.rolling12Months(now).withCode,
            ),
            FigureRow(
              label: 'Against your threshold',
              sub:
                  '${tax.vatThreshold.withCode} - set by you in Settings, '
                  'check current rules',
              value: '$thresholdPercent%',
              ink: thresholdPercent >= 100
                  ? AppTheme.debitInk
                  : thresholdPercent >= 80
                  ? AppTheme.estimateInk
                  : null,
              strong: thresholdPercent >= 80,
            ),
            if (thresholdPercent >= 80) ...[
              const SizedBox(height: 10),
              Caution(
                thresholdPercent >= 100
                    ? 'Your twelve-month receipts are past the threshold you '
                          'entered. VAT registration is usually compulsory at '
                          'that point - talk to your accountant.'
                    : 'You are inside 20% of the threshold you entered. Worth '
                          'a conversation with your accountant before you '
                          'cross it.',
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        for (final quarter in log.quarters) ...[
          _QuarterCard(summary: log.summaryFor(quarter), log: log),
          const SizedBox(height: 12),
        ],
        if (log.quarters.isEmpty) ...[
          const SectionCard(
            title: 'By quarter',
            children: [
              EmptyNote(
                'Nothing received yet. Record a payout and it appears here, '
                'in the quarter the money landed.',
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        SectionCard(
          title: 'Receipts',
          note:
              '"computed" means the peso figure came from the fee and rate '
              'you entered, not from a statement you checked.',
          children: [
            if (log.rows.isEmpty)
              const EmptyNote('No receipts recorded.')
            else
              for (final row in log.rows.take(30)) _IncomeRowTile(row: row),
          ],
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Export',
          note:
              'One row per receipt, with the foreign amount, the fee, the '
              'exact rate and the pesos. Hand it to your bookkeeper.',
          children: [
            CopyableText(
              title: 'income log (CSV)',
              text: incomeLogCsv(log),
              lines: 12,
            ),
          ],
        ),
        const SizedBox(height: 12),
        const _WhatThisIsNot(),
      ],
    );
  }
}

class _QuarterCard extends StatelessWidget {
  const _QuarterCard({required this.summary, required this.log});

  final QuarterSummary summary;
  final IncomeLog log;

  @override
  Widget build(BuildContext context) {
    final tax = summary.settings;
    return SectionCard(
      title: summary.quarter.label,
      note:
          '${summary.receipts} receipt${summary.receipts == 1 ? '' : 's'} '
          'between ${dayLabel(summary.quarter.start)} and '
          '${dayLabel(summary.quarter.end.subtract(const Duration(days: 1)))}.',
      children: [
        FigureRow(
          label: 'Gross receipts',
          value: summary.grossReceipts.withCode,
          strong: true,
        ),
        if (summary.zeroRated.isPositive)
          FigureRow(
            label: 'Of which you marked zero-rated',
            sub:
                'Services to clients doing business abroad, paid in foreign '
                'currency - your call, recorded per client.',
            value: summary.zeroRated.withCode,
          ),
        if (summary.hasUnconfirmed)
          FigureRow(
            label: 'Of which computed, not confirmed',
            sub: 'Check these against the statement before you file anything.',
            value: summary.unconfirmed.withCode,
            ink: AppTheme.estimateInk,
          ),
        const Divider(height: 20),
        FigureRow(
          label:
              'At ${TaxSettings.rateText(tax.percentageTaxBasisPoints)} '
              'of gross receipts',
          sub:
              'Your rate, from Settings. Whether percentage tax applies to '
              'you at all is a question for your accountant.',
          value: summary.percentageTaxIfApplicable.withCode,
        ),
        FigureRow(
          label:
              '${TaxSettings.rateText(tax.flatRateBasisPoints)} on the year '
              'above ${tax.flatRateAllowance.withCode}',
          sub:
              'On ${log.receiptsInYear(summary.quarter.year).withCode} '
              'received in ${summary.quarter.year} so far. Only meaningful if '
              'you elected that option.',
          value: log
              .flatRateOn(log.receiptsInYear(summary.quarter.year))
              .withCode,
        ),
      ],
    );
  }
}

class _IncomeRowTile extends StatelessWidget {
  const _IncomeRowTile({required this.row});

  final IncomeRow row;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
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
                        row.clientName,
                        style: theme.textTheme.bodyLarge,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tag(row.channel.label),
                    if (!row.confirmed) ...[
                      const SizedBox(width: 6),
                      const Tag('computed', ink: AppTheme.estimateInk),
                    ],
                  ],
                ),
                Text(
                  '${dayLabel(row.receivedAt)} - ${row.foreign.withCode}'
                  '${row.foreign.currency == Currency.home ? '' : ' at ${row.rateText}'}'
                  '${row.invoiceNumbers.isEmpty ? '' : ' - ${row.invoiceNumbers.join(', ')}'}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          MoneyText(row.home, withCode: false),
        ],
      ),
    );
  }
}

class _WhatThisIsNot extends StatelessWidget {
  const _WhatThisIsNot();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'What this log is, and is not',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'It is a record of money received, in pesos, with the exchange '
            'rate behind every figure, so a bookkeeper can tie each peso to a '
            'receipt. The forms a Philippine service business files are its '
            'own - BIR Form 1701Q and 1701A for income tax, 2551Q for '
            'percentage tax, 2550Q if VAT-registered - and this app does '
            'not fill in or submit any of them.\n\n'
            'Rates, thresholds and allowances change by statute. Every one of '
            'them is a field you set in Settings, and nothing here is advice. '
            'Check the current rules.',
            style: TextStyle(fontSize: 14, height: 1.45),
          ),
        ],
      ),
    );
  }
}
