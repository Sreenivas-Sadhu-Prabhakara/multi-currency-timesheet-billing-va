import 'package:flutter/material.dart';

import '../domain/client.dart';
import '../domain/money.dart';
import '../domain/timesheet.dart';
import 'app_scope.dart';
import 'widgets.dart';

/// Adds a client, or changes one. The terms set here - currency, rate,
/// rounding - are what every invoice for this client is built from, so they
/// are all on one screen with their consequences spelled out.
Future<void> showClientSheet(BuildContext context, {Client? client}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _ClientSheet(client: client),
  );
}

class _ClientSheet extends StatefulWidget {
  const _ClientSheet({this.client});

  final Client? client;

  @override
  State<_ClientSheet> createState() => _ClientSheetState();
}

class _ClientSheetState extends State<_ClientSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.client?.name ?? '',
  );
  late final TextEditingController _country = TextEditingController(
    text: widget.client?.country ?? '',
  );
  late final TextEditingController _rate = TextEditingController(
    text: widget.client?.hourlyRate.plain ?? '',
  );
  late Currency _currency = widget.client?.currency ?? Currency.usd;
  late BillingIncrement _increment =
      widget.client?.increment ?? BillingIncrement.perQuarterHour;
  late IncrementRounding _rounding =
      widget.client?.rounding ?? IncrementRounding.nearest;
  late PayoutChannel _channel = widget.client?.channel ?? PayoutChannel.wise;
  late bool _zeroRated = widget.client?.zeroRatedVat ?? true;

  @override
  void dispose() {
    _name.dispose();
    _country.dispose();
    _rate.dispose();
    super.dispose();
  }

  Money? get _parsedRate => parseMoney(_rate.text, _currency);

  String? get _rateProblem {
    if (_rate.text.trim().isEmpty) return null;
    if (_parsedRate == null) {
      return _currency.exponent == 0
          ? 'Write it in whole ${_currency.code}, e.g. 5000'
          : 'Write it like 25 or 25.${'5'.padRight(_currency.exponent, '0')}';
    }
    if (!_parsedRate!.isPositive) return 'The rate has to be more than zero.';
    return null;
  }

  bool get _canSave =>
      _name.text.trim().isNotEmpty &&
      _parsedRate != null &&
      _parsedRate!.isPositive;

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.read(context);
    final theme = Theme.of(context);
    final rate = _parsedRate;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: Centred(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.client == null
                  ? 'New client'
                  : 'Edit ${widget.client!.name}',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _name,
              autofocus: widget.client == null,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Client name'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _country,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Country or city (optional)',
                helperText: 'Printed on the invoice.',
              ),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<Currency>(
              initialValue: _currency,
              decoration: const InputDecoration(labelText: 'Billed in'),
              items: [
                for (final c in Currency.values)
                  DropdownMenuItem(
                    value: c,
                    child: Text('${c.code} - ${c.label}'),
                  ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _currency = value);
              },
            ),
            const SizedBox(height: 4),
            Text(
              _currency.exponent == 0
                  ? '${_currency.code} has no minor unit: amounts are whole '
                        '${_currency.code}.'
                  : '${_currency.code} has ${_currency.exponent} decimal places '
                        '(${_currency.minorPerMajor} minor units to one).',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _rate,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Rate per hour (${_currency.code})',
                errorText: _rateProblem,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<BillingIncrement>(
              initialValue: _increment,
              decoration: const InputDecoration(
                labelText: 'Billed in blocks of',
              ),
              items: [
                for (final i in BillingIncrement.values)
                  DropdownMenuItem(value: i, child: Text(i.label)),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _increment = value);
              },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<IncrementRounding>(
              initialValue: _rounding,
              decoration: const InputDecoration(labelText: 'Part blocks go'),
              items: [
                for (final r in IncrementRounding.values)
                  DropdownMenuItem(value: r, child: Text(r.label)),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _rounding = value);
              },
            ),
            const SizedBox(height: 6),
            Text(
              _roundingExample(rate),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (_rounding == IncrementRounding.up) ...[
              const SizedBox(height: 10),
              const Caution(
                'Always rounding up bills a client for time nobody worked. '
                'Only use it when the contract says so.',
              ),
            ],
            const SizedBox(height: 14),
            DropdownButtonFormField<PayoutChannel>(
              initialValue: _channel,
              decoration: const InputDecoration(
                labelText: 'Usually pays through',
              ),
              items: [
                for (final c in PayoutChannel.values)
                  DropdownMenuItem(value: c, child: Text(c.label)),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _channel = value);
              },
            ),
            const SizedBox(height: 14),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _zeroRated,
              onChanged: (value) => setState(() => _zeroRated = value),
              title: const Text('Treat as VAT zero-rated'),
              subtitle: const Text(
                'Your decision, not the app\'s: services to a client doing '
                'business outside the Philippines, paid in foreign currency. '
                'Check the current rules with your accountant.',
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: !_canSave
                  ? null
                  : () async {
                      final existing = widget.client;
                      if (existing == null) {
                        await store.addClient(
                          name: _name.text,
                          hourlyRate: rate!,
                          increment: _increment,
                          rounding: _rounding,
                          channel: _channel,
                          country: _country.text,
                          zeroRatedVat: _zeroRated,
                        );
                      } else {
                        await store.updateClient(
                          existing.copyWith(
                            name: _name.text.trim(),
                            hourlyRate: rate,
                            increment: _increment,
                            rounding: _rounding,
                            channel: _channel,
                            country: _country.text.trim(),
                            zeroRatedVat: _zeroRated,
                          ),
                        );
                      }
                      if (context.mounted) Navigator.of(context).pop();
                    },
              child: Text(
                widget.client == null ? 'Add client' : 'Save changes',
              ),
            ),
            if (widget.client != null) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: () async {
                  await store.archiveClient(
                    widget.client!.id,
                    archived: !widget.client!.archived,
                  );
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: Text(
                  widget.client!.archived
                      ? 'Bring this client back'
                      : 'Archive this client',
                ),
              ),
              Text(
                'Archiving hides the client. Their hours, invoices and payouts '
                'stay in the book - they have to, or the income log would '
                'not add up.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Shows what the rounding rule does to a real session, because "nearest 15
  /// minutes" means nothing until you see 68 minutes become 1.25 hours.
  String _roundingExample(Money? rate) {
    const worked = 68 * 60;
    final billable = roundToIncrement(worked, _increment, _rounding);
    final shown =
        '68 minutes worked bills as ${formatHoursDecimal(billable)} h';
    if (rate == null || !rate.isPositive) return '$shown.';
    final client = Client(
      id: 'preview',
      name: '',
      hourlyRate: rate,
      increment: _increment,
      rounding: _rounding,
    );
    return '$shown = ${client.chargeFor(worked).withCode}.';
  }
}
