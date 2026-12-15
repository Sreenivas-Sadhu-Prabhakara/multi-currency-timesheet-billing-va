import 'package:flutter/material.dart';

import '../domain/client.dart';
import '../domain/fx.dart';
import '../domain/money.dart';
import 'app_scope.dart';
import 'rate_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

/// Records one receipt of money, from the receipt or statement in front of the
/// user.
///
/// Four figures, in the order they appear on a Wise or Payoneer receipt: what
/// the client sent, what the provider took, the rate, and the pesos that
/// landed. The last one is optional and the app says what it loses without it.
Future<void> showPayoutSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => const _PayoutSheet(),
  );
}

class _PayoutSheet extends StatefulWidget {
  const _PayoutSheet();

  @override
  State<_PayoutSheet> createState() => _PayoutSheetState();
}

class _PayoutSheetState extends State<_PayoutSheet> {
  final TextEditingController _gross = TextEditingController();
  final TextEditingController _fee = TextEditingController();
  final TextEditingController _landed = TextEditingController();
  final TextEditingController _reference = TextEditingController();

  Client? _client;
  PayoutChannel? _channel;
  FxRate? _rate;
  late DateTime _receivedAt = WorkspaceScope.read(context).now;

  @override
  void initState() {
    super.initState();
    final clients = WorkspaceScope.read(context).workspace.activeClients;
    if (clients.isNotEmpty) _pick(clients.first);
  }

  void _pick(Client client) {
    final store = WorkspaceScope.read(context);
    _client = client;
    _channel = client.channel;
    _rate = client.currency == Currency.home
        ? null
        : store.workspace.fxBook.asOfFor(client.currency, _receivedAt);
  }

  @override
  void dispose() {
    _gross.dispose();
    _fee.dispose();
    _landed.dispose();
    _reference.dispose();
    super.dispose();
  }

  Currency get _currency => _client?.currency ?? Currency.usd;

  Money? get _grossMoney => parseMoney(_gross.text, _currency);

  Money get _feeMoney =>
      parseMoney(_fee.text, _currency) ?? Money.zero(_currency);

  Money? get _landedMoney => _landed.text.trim().isEmpty
      ? null
      : parseMoney(_landed.text, Currency.home);

  bool get _needsRate => _currency != Currency.home;

  String? get _problem {
    final gross = _grossMoney;
    if (_gross.text.trim().isNotEmpty && gross == null) {
      return 'Write the gross like 1200 or 1200.50';
    }
    if (gross != null && !gross.isPositive) {
      return 'A payout has to be more than zero.';
    }
    if (_fee.text.trim().isNotEmpty &&
        parseMoney(_fee.text, _currency) == null) {
      return 'Write the fee like 6.40';
    }
    if (gross != null && _feeMoney > gross) {
      return 'The fee cannot be bigger than what was sent.';
    }
    if (_landed.text.trim().isNotEmpty && _landedMoney == null) {
      return 'Write the pesos that landed like 66142.37';
    }
    if (_needsRate && _rate == null) {
      return 'Enter the rate from the receipt.';
    }
    return null;
  }

  bool get _canSave =>
      _client != null &&
      _grossMoney != null &&
      _grossMoney!.isPositive &&
      _problem == null;

  /// What the app will record, computed with the same code the book uses.
  Money? get _expectedHome {
    final gross = _grossMoney;
    if (gross == null) return null;
    final net = gross - _feeMoney;
    if (_currency == Currency.home) return net;
    return _rate?.convert(net);
  }

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.read(context);
    final clients = store.workspace.activeClients;
    final theme = Theme.of(context);
    final expected = _expectedHome;
    final landed = _landedMoney;
    final variance = (expected != null && landed != null)
        ? landed - expected
        : null;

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
            Text('Money came in', style: theme.textTheme.titleLarge),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _client?.id,
              decoration: const InputDecoration(labelText: 'From'),
              items: [
                for (final c in clients)
                  DropdownMenuItem(
                    value: c.id,
                    child: Text('${c.name} (${c.currency.code})'),
                  ),
              ],
              onChanged: (id) {
                final client = clients.where((c) => c.id == id).toList();
                if (client.isNotEmpty) setState(() => _pick(client.first));
              },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<PayoutChannel>(
              initialValue: _channel,
              decoration: const InputDecoration(labelText: 'Through'),
              items: [
                for (final c in PayoutChannel.values)
                  DropdownMenuItem(value: c, child: Text(c.label)),
              ],
              onChanged: (value) => setState(() => _channel = value),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _receivedAt,
                  firstDate: DateTime(_receivedAt.year - 3),
                  lastDate: _receivedAt,
                );
                if (picked != null) setState(() => _receivedAt = picked);
              },
              icon: const Icon(Icons.event_outlined),
              label: Text('Received ${dayLabel(_receivedAt)}'),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _gross,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Gross sent (${_currency.code})',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _fee,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Provider fee (${_currency.code}, optional)',
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (_needsRate) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final rate = await showRateSheet(
                    context,
                    base: _currency,
                    asOf: _receivedAt,
                    initial: _rate,
                  );
                  if (rate != null) setState(() => _rate = rate);
                },
                icon: const Icon(Icons.currency_exchange),
                label: Text(
                  _rate == null
                      ? 'Enter the rate from the receipt'
                      : 'Rate: ${_rate!.sentence}',
                ),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _landed,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Pesos that actually landed (optional)',
                helperText:
                    'Leave it blank and the income log marks this row '
                    '"computed" instead of confirmed.',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _reference,
              decoration: const InputDecoration(
                labelText: 'Reference (optional)',
                hintText: 'Transfer ID from the statement',
              ),
            ),
            if (expected != null) ...[
              const SizedBox(height: 14),
              SectionCard(
                title: 'What gets recorded',
                children: [
                  FigureRow(
                    label: 'Net after the fee',
                    value: (_grossMoney! - _feeMoney).withCode,
                  ),
                  FigureRow(
                    label: landed == null
                        ? 'Pesos (computed)'
                        : 'Pesos expected',
                    value: expected.withCode,
                  ),
                  if (variance != null)
                    FigureRow(
                      label: 'Difference against what landed',
                      sub: variance.isZero
                          ? 'The receipt and the arithmetic agree.'
                          : 'The provider kept a spread it did not state, or '
                                'took a second fee on the peso side.',
                      value: variance.withCode,
                      ink: AppTheme.amountInk(
                        variance.minor,
                        theme.colorScheme,
                      ),
                      strong: !variance.isZero,
                    ),
                ],
              ),
            ],
            if (_problem != null) ...[
              const SizedBox(height: 12),
              Caution(_problem!),
            ],
            const SizedBox(height: 14),
            FilledButton(
              onPressed: !_canSave
                  ? null
                  : () async {
                      await store.recordPayout(
                        clientId: _client!.id,
                        receivedAt: _receivedAt,
                        channel: _channel ?? PayoutChannel.other,
                        gross: _grossMoney!,
                        fee: _feeMoney,
                        rate: _rate,
                        creditedHome: landed,
                        reference: _reference.text,
                      );
                      if (context.mounted) Navigator.of(context).pop();
                    },
              child: const Text('Record it'),
            ),
          ],
        ),
      ),
    );
  }
}
