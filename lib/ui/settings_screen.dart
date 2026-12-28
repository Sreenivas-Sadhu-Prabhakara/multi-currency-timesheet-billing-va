import 'package:flutter/material.dart';

import '../domain/bir_log.dart';
import '../domain/export.dart';
import '../domain/money.dart';
import '../domain/timesheet.dart';
import 'app_scope.dart';
import 'rate_sheet.dart';
import 'widgets.dart';

/// Everything the owner sets: who they are to the BIR, the rates and
/// thresholds the income log applies, the idle rule, the rate book, the
/// exports, and the plain statement of what the app does not do.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final workspace = store.workspace;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Centred(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
          children: [
            const _TaxIdentityCard(),
            const SizedBox(height: 12),
            const _TaxParametersCard(),
            const SizedBox(height: 12),
            const _IdleCard(),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Rate book',
              note:
                  'The last rate you entered per currency, offered as the '
                  'default next time. Changing it never changes an invoice or '
                  'a payout already recorded.',
              children: [
                if (workspace.fxBook.rates.isEmpty)
                  const EmptyNote('No rates recorded yet.')
                else
                  for (final rate in workspace.fxBook.rates)
                    FigureRow(
                      label: rate.sentence,
                      sub:
                          '${dayLabel(rate.asOf)}'
                          '${rate.source.isEmpty ? '' : ' - ${rate.source}'}',
                      value: '',
                    ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final currency = await showDialog<Currency>(
                      context: context,
                      builder: (context) => const _CurrencyPicker(),
                    );
                    if (currency == null || !context.mounted) return;
                    final rate = await showRateSheet(context, base: currency);
                    if (rate != null) await store.recordRate(rate);
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Record a rate'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Export the timesheet',
              note:
                  'Every entry with the hours, the rounding and the amount, '
                  'so an invoice can be checked line by line.',
              children: [
                CopyableText(
                  title: 'timesheet (CSV)',
                  text: timesheetCsv(
                    entries: workspace.entries,
                    clients: workspace.clients,
                    invoices: workspace.invoices,
                  ),
                  lines: 8,
                ),
              ],
            ),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Back up the whole book',
              note:
                  'The only backup there is. Keep a copy somewhere you '
                  'control - if this device is lost or reset, the book '
                  'goes with it.',
              children: [
                CopyableText(
                  title: 'backup (JSON)',
                  text: prettyJson(workspace.toJson()),
                  lines: 8,
                ),
              ],
            ),
            const SizedBox(height: 12),
            const _ScopeCard(),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Delete everything',
              note:
                  'Clients, hours, invoices, payouts and rates, off this '
                  'device. There is no copy anywhere else.',
              children: [
                OutlinedButton(
                  onPressed: () => _confirmWipe(context),
                  child: const Text('Delete all data'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Part of Open MSME - MIT licensed - no account, no '
              'server, no network calls.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmWipe(BuildContext context) async {
    final store = WorkspaceScope.read(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete everything?'),
        content: const Text(
          'Every client, hour, invoice, payout and rate on this device. This '
          'cannot be undone and there is no cloud copy. Export a backup first '
          'if you want one.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep my data'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete everything'),
          ),
        ],
      ),
    );
    if (ok ?? false) await store.deleteEverything();
  }
}

class _TaxIdentityCard extends StatefulWidget {
  const _TaxIdentityCard();

  @override
  State<_TaxIdentityCard> createState() => _TaxIdentityCardState();
}

class _TaxIdentityCardState extends State<_TaxIdentityCard> {
  late final TaxSettings _initial = WorkspaceScope.read(context).workspace.tax;
  late final TextEditingController _name = TextEditingController(
    text: _initial.registeredName,
  );
  late final TextEditingController _tin = TextEditingController(
    text: _initial.tin,
  );
  late final TextEditingController _rdo = TextEditingController(
    text: _initial.rdo,
  );

  @override
  void dispose() {
    _name.dispose();
    _tin.dispose();
    _rdo.dispose();
    super.dispose();
  }

  void _save() {
    final store = WorkspaceScope.read(context);
    store.setTaxSettings(
      store.workspace.tax.copyWith(
        registeredName: _name.text.trim(),
        tin: _tin.text.trim(),
        rdo: _rdo.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SectionCard(
    title: 'Who you are on an invoice',
    note:
        'Printed at the top of the invoice text. Blank until you fill it in '
        '- the app will not invent a registered name or a TIN.',
    children: [
      TextField(
        controller: _name,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(labelText: 'Registered name'),
        onEditingComplete: _save,
        onTapOutside: (_) => _save(),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _tin,
        decoration: const InputDecoration(labelText: 'TIN'),
        onEditingComplete: _save,
        onTapOutside: (_) => _save(),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _rdo,
        decoration: const InputDecoration(labelText: 'RDO (optional)'),
        onEditingComplete: _save,
        onTapOutside: (_) => _save(),
      ),
      const SizedBox(height: 10),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: WorkspaceScope.of(context).workspace.tax.vatRegistered,
        onChanged: (value) {
          final store = WorkspaceScope.read(context);
          store.setTaxSettings(
            store.workspace.tax.copyWith(vatRegistered: value),
          );
        },
        title: const Text('I am VAT-registered'),
      ),
    ],
  );
}

class _TaxParametersCard extends StatelessWidget {
  const _TaxParametersCard();

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final tax = store.workspace.tax;

    return SectionCard(
      title: 'Rates and thresholds - check current rules',
      note:
          'The app applies these figures and nothing else. They change by '
          'statute, so they are yours to set and yours to keep current. The '
          'defaults are the figures introduced by RA 10963 (the TRAIN law) '
          'and Section 116 of the NIRC; verify them before you rely on them.',
      children: [
        _RateField(
          label: 'VAT registration threshold',
          value: tax.vatThreshold.plain,
          suffix: 'PHP of gross sales, over 12 months',
          onSaved: (text) {
            final minor = parseMinor(text, Currency.home);
            if (minor != null && minor > 0) {
              store.setTaxSettings(tax.copyWith(vatThresholdMinor: minor));
            }
          },
        ),
        _RateField(
          label: 'Percentage tax rate',
          value: TaxSettings.rateText(tax.percentageTaxBasisPoints),
          suffix:
              'of gross sales (gross receipts before ${dayLabel(grossSalesRuleFrom)})',
          onSaved: (text) {
            final bp = _basisPoints(text);
            if (bp != null) {
              store.setTaxSettings(tax.copyWith(percentageTaxBasisPoints: bp));
            }
          },
        ),
        _RateField(
          label: 'Optional flat rate',
          value: TaxSettings.rateText(tax.flatRateBasisPoints),
          suffix: 'of gross receipts above the allowance',
          onSaved: (text) {
            final bp = _basisPoints(text);
            if (bp != null) {
              store.setTaxSettings(tax.copyWith(flatRateBasisPoints: bp));
            }
          },
        ),
        _RateField(
          label: 'Allowance before the flat rate',
          value: tax.flatRateAllowance.plain,
          suffix: 'PHP a year',
          onSaved: (text) {
            final minor = parseMinor(text, Currency.home);
            if (minor != null && minor >= 0) {
              store.setTaxSettings(tax.copyWith(flatRateAllowanceMinor: minor));
            }
          },
        ),
      ],
    );
  }

  /// Reads `3`, `3.0`, `1.5` as basis points.
  static int? _basisPoints(String text) {
    final s = text.trim().replaceAll('%', '');
    final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(s);
    if (match == null) return null;
    final whole = int.parse(match.group(1)!);
    if (whole > 100) return null;
    final frac = int.parse((match.group(2) ?? '').padRight(2, '0'));
    return whole * 100 + frac;
  }
}

class _RateField extends StatefulWidget {
  const _RateField({
    required this.label,
    required this.value,
    required this.suffix,
    required this.onSaved,
  });

  final String label;
  final String value;
  final String suffix;
  final void Function(String) onSaved;

  @override
  State<_RateField> createState() => _RateFieldState();
}

class _RateFieldState extends State<_RateField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: TextField(
      controller: _controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.suffix,
      ),
      onEditingComplete: () => widget.onSaved(_controller.text),
      onTapOutside: (_) => widget.onSaved(_controller.text),
    ),
  );
}

class _IdleCard extends StatelessWidget {
  const _IdleCard();

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final policy = store.workspace.idlePolicy;

    return SectionCard(
      title: 'Idle time',
      note:
          'The app watches its own window: the last tap or keystroke it saw, '
          'and whether the system put it in the background. It cannot see the '
          'rest of your computer, so it never deducts anything by itself - '
          'it asks, and you answer.',
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: policy.enabled,
          onChanged: (value) =>
              store.setIdlePolicy(policy.copyWith(enabled: value)),
          title: const Text('Ask about quiet stretches'),
          subtitle: const Text(
            'Turn it off for work that is mostly reading or calls, where a '
            'quiet keyboard means nothing.',
          ),
        ),
        if (policy.enabled) ...[
          const SizedBox(height: 6),
          Text('Ask after ${formatDuration(policy.thresholdSeconds)}'),
          Slider(
            value: policy.thresholdSeconds.toDouble(),
            min: 120,
            max: 3600,
            divisions: 29,
            label: formatDuration(policy.thresholdSeconds),
            onChanged: (value) => store.setIdlePolicy(
              policy.copyWith(thresholdSeconds: (value ~/ 60) * 60),
            ),
          ),
        ],
      ],
    );
  }
}

class _ScopeCard extends StatelessWidget {
  const _ScopeCard();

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
            'What this app does not do',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'No account, no server, no sync and no network calls. The book is '
            'on this device only. Two people cannot keep it at once, and the '
            'manual backup above is the only backup.\n\n'
            'It never fetches an exchange rate. Every rate is one you typed '
            'off a receipt, and it stays on the invoice or payout it was used '
            'for, forever.\n\n'
            'It cannot see your whole computer. Idle detection watches this '
            'app\'s own window - no screenshots, no keylogging, no '
            'monitoring of other programs - so every deduction is one you '
            'agreed to.\n\n'
            'It does not send invoices, chase clients, move money, or file '
            'anything. It writes the figures; you send them.\n\n'
            'It is not an accounting package and not tax advice. Rates and '
            'thresholds are yours to set and verify.',
            style: TextStyle(fontSize: 14, height: 1.45),
          ),
        ],
      ),
    );
  }
}

class _CurrencyPicker extends StatelessWidget {
  const _CurrencyPicker();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Rate for which currency?'),
    content: SizedBox(
      width: 320,
      height: 380,
      child: ListView(
        children: [
          for (final c in Currency.values)
            if (c != Currency.home)
              ListTile(
                title: Text('${c.code} - ${c.label}'),
                subtitle: Text(
                  c.exponent == 2
                      ? '2 decimal places'
                      : '${c.exponent} decimal place'
                            '${c.exponent == 1 ? '' : 's'}',
                ),
                onTap: () => Navigator.of(context).pop(c),
              ),
        ],
      ),
    ),
  );
}
