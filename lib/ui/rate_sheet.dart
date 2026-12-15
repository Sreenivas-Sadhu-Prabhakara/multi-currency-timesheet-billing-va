import 'package:flutter/material.dart';

import '../domain/fx.dart';
import '../domain/money.dart';
import 'app_scope.dart';
import 'widgets.dart';

/// Asks for one exchange rate, off the receipt that the money arrived with.
///
/// The app never fetches a rate. This sheet is the only way a rate gets into
/// the book, and it says so: the figure has to come from the Wise receipt, the
/// Payoneer statement, the GCash message or the BSP reference the owner looked
/// up, because that is the figure they can defend later.
Future<FxRate?> showRateSheet(
  BuildContext context, {
  required Currency base,
  DateTime? asOf,
  FxRate? initial,
}) {
  return showModalBottomSheet<FxRate>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _RateSheet(base: base, asOf: asOf, initial: initial),
  );
}

class _RateSheet extends StatefulWidget {
  const _RateSheet({required this.base, this.asOf, this.initial});

  final Currency base;
  final DateTime? asOf;
  final FxRate? initial;

  @override
  State<_RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends State<_RateSheet> {
  late final TextEditingController _rate = TextEditingController(
    text: widget.initial?.text ?? '',
  );
  late final TextEditingController _source = TextEditingController(
    text: widget.initial?.source ?? '',
  );
  late DateTime _asOf =
      widget.asOf ?? widget.initial?.asOf ?? WorkspaceScope.read(context).now;

  @override
  void dispose() {
    _rate.dispose();
    _source.dispose();
    super.dispose();
  }

  FxRate? get _parsed => FxRate.parse(
    _rate.text,
    base: widget.base,
    quote: Currency.home,
    asOf: _asOf,
    source: _source.text.trim(),
  );

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.read(context);
    final parsed = _parsed;
    final previous = store.workspace.fxBook.latestFor(widget.base);
    final theme = Theme.of(context);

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
              'Rate for ${widget.base.code} to ${Currency.home.code}',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Copy the rate off the receipt or statement that this money came '
              'with. This app never looks a rate up - a rate you can point '
              'at is one you can defend.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _rate,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: '1 ${widget.base.code} buys how many pesos?',
                errorText: _rate.text.trim().isEmpty || parsed != null
                    ? null
                    : 'Write it like 56.2345 (up to 10 decimals)',
                helperText: previous == null
                    ? null
                    : 'Last recorded: ${previous.text} on ${dayLabel(previous.asOf)}',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _source,
              decoration: const InputDecoration(
                labelText: 'Where it came from',
                hintText: 'Wise receipt 48201, Payoneer statement, BSP',
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _asOf,
                  firstDate: DateTime(_asOf.year - 5),
                  lastDate: DateTime(_asOf.year + 1),
                );
                if (picked != null) setState(() => _asOf = picked);
              },
              icon: const Icon(Icons.event_outlined),
              label: Text('Rate dated ${dayLabel(_asOf)}'),
            ),
            if (parsed != null) ...[
              const SizedBox(height: 14),
              SectionCard(
                title: 'Check it',
                note: 'The same arithmetic the invoice will use.',
                children: [
                  FigureRow(label: 'The rate', value: parsed.sentence),
                  FigureRow(
                    label: '1 ${Currency.home.code} buys',
                    value: '${parsed.inverseText} ${widget.base.code}',
                  ),
                  FigureRow(
                    label: '100 ${widget.base.code}',
                    value: parsed
                        .convert(
                          Money(100 * widget.base.minorPerMajor, widget.base),
                        )
                        .withCode,
                    strong: true,
                  ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            FilledButton(
              onPressed: parsed == null
                  ? null
                  : () => Navigator.of(context).pop(parsed),
              child: const Text('Use this rate'),
            ),
          ],
        ),
      ),
    );
  }
}
