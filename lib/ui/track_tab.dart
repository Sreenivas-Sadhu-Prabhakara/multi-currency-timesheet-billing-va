import 'package:flutter/material.dart';

import '../domain/client.dart';
import '../domain/timesheet.dart';
import 'app_scope.dart';
import 'client_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

/// The clock: who is being worked for right now, what has been worked today,
/// and what each client's unbilled hours are worth.
class TrackTab extends StatelessWidget {
  const TrackTab({super.key});

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final workspace = store.workspace;
    final clients = workspace.activeClients;
    final review = store.pendingIdleReview;
    final session = store.session;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
      children: [
        if (store.saveError != null || !store.isPersistent) ...[
          Caution(
            store.saveError ??
                'This device gave the app nowhere to keep the book. Everything '
                    'still adds up, but nothing will survive closing the app.',
          ),
          const SizedBox(height: 12),
        ],
        if (review != null) ...[
          _IdlePrompt(review: review),
          const SizedBox(height: 12),
        ],
        if (session != null) _RunningCard(session: session),
        if (session != null) const SizedBox(height: 12),
        SectionCard(
          title: 'Today',
          note: 'Hours started today, across every client.',
          children: [
            FigureRow(
              label: 'Worked',
              value: formatDuration(workspace.secondsOn(store.now)),
              strong: true,
            ),
            FigureRow(
              label: 'Entries',
              value: '${workspace.entriesOn(store.now).length}',
            ),
          ],
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Clients',
          note: clients.isEmpty
              ? null
              : 'Unbilled hours and what they are worth at the agreed rate.',
          trailing: TextButton.icon(
            onPressed: () => showClientSheet(context),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add'),
          ),
          children: [
            if (clients.isEmpty)
              const EmptyNote(
                'No clients yet. Add one with their hourly rate and the '
                'currency they pay in, and the clock can start.',
              )
            else
              for (final client in clients)
                _ClientRow(
                  client: client,
                  running: session?.clientId == client.id,
                ),
          ],
        ),
        const SizedBox(height: 12),
        if (workspace.entries.isNotEmpty) const _RecentEntries(),
      ],
    );
  }
}

class _IdlePrompt extends StatelessWidget {
  const _IdlePrompt({required this.review});

  final IdleReview review;

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.read(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            review.question,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: scheme.onTertiaryContainer,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${review.reason} since ${stampLabel(review.since)}. '
            'This app watches its own window only - it cannot see whether you '
            'were working in another program, so you decide.',
            style: TextStyle(fontSize: 13, color: scheme.onTertiaryContainer),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: store.keepIdle,
                  child: const Text('Yes, keep it'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => store.deductIdle(review),
                  child: Text(
                    'No, take off ${formatDuration(review.idleSeconds)}',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RunningCard extends StatelessWidget {
  const _RunningCard({required this.session});

  final RunningSession session;

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final client = store.workspace.clientById(session.clientId);
    final now = store.now;
    final worked = session.workedSeconds(now);
    final scheme = Theme.of(context).colorScheme;

    return Card(
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.timer_outlined, color: scheme.onPrimaryContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    client?.name ?? 'Unknown client',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
                Text(
                  formatDuration(worked),
                  style: AppTheme.figures.copyWith(
                    fontSize: 26,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ],
            ),
            if (session.task.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  session.task,
                  style: TextStyle(
                    color: scheme.onPrimaryContainer,
                    fontSize: 14,
                  ),
                ),
              ),
            if (session.deductedSeconds > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${formatDuration(session.deductedSeconds)} taken off as idle '
                  '(${formatDuration(session.elapsedSeconds(now))} on the clock).',
                  style: TextStyle(
                    color: scheme.onPrimaryContainer,
                    fontSize: 13,
                  ),
                ),
              ),
            if (client != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Billable so far: '
                  '${formatHoursDecimal(client.billableSeconds(worked))} h '
                  '(${client.increment.label.toLowerCase()}, '
                  '${client.rounding.label.toLowerCase()}) '
                  '= ${client.chargeFor(worked).withCode}',
                  style: TextStyle(
                    color: scheme.onPrimaryContainer,
                    fontSize: 13,
                  ),
                ),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () async {
                final entry = await store.stopTimer();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      entry == null
                          ? 'Too short to record - nothing was saved.'
                          : 'Saved ${formatDuration(entry.workedSeconds)} '
                                'to the timesheet.',
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.stop_circle_outlined),
              label: const Text('Stop and save'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClientRow extends StatelessWidget {
  const _ClientRow({required this.client, required this.running});

  final Client client;
  final bool running;

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final unbilledSeconds = store.workspace.unbilledSecondsFor(client.id);
    final value = client.chargeFor(unbilledSeconds);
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
                        client.name,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tag(client.currency.code),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${client.hourlyRate.withCode}/h - '
                  '${formatDuration(unbilledSeconds)} unbilled',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (!value.isZero) MoneyText(value, withCode: false),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Edit client',
            onPressed: () => showClientSheet(context, client: client),
            icon: const Icon(Icons.tune, size: 20),
          ),
          IconButton(
            tooltip: 'Add time by hand',
            onPressed: () => showManualTimeSheet(context, client),
            icon: const Icon(Icons.more_time, size: 20),
          ),
          running
              ? const SizedBox(
                  width: 48,
                  child: Center(child: Icon(Icons.graphic_eq)),
                )
              : IconButton.filled(
                  tooltip: 'Start the clock',
                  onPressed: () => _startFor(context, client),
                  icon: const Icon(Icons.play_arrow, size: 22),
                ),
        ],
      ),
    );
  }

  Future<void> _startFor(BuildContext context, Client client) async {
    final store = WorkspaceScope.read(context);
    final task = await showDialog<String>(
      context: context,
      builder: (context) => _TaskDialog(clientName: client.name),
    );
    if (task == null) return;
    await store.startTimer(client.id, task: task);
  }
}

class _TaskDialog extends StatefulWidget {
  const _TaskDialog({required this.clientName});

  final String clientName;

  @override
  State<_TaskDialog> createState() => _TaskDialogState();
}

class _TaskDialogState extends State<_TaskDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Start for ${widget.clientName}'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      decoration: const InputDecoration(
        labelText: 'What are you doing? (optional)',
        helperText: 'Entries with the same task become one invoice line.',
      ),
      onSubmitted: (value) => Navigator.of(context).pop(value),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_controller.text),
        child: const Text('Start'),
      ),
    ],
  );
}

class _RecentEntries extends StatelessWidget {
  const _RecentEntries();

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final workspace = store.workspace;
    final entries = workspace.entries.toList()
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    final recent = entries.take(12).toList();

    return SectionCard(
      title: 'Recent entries',
      note: 'An entry already on an invoice cannot be changed here.',
      children: [
        for (final entry in recent)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        workspace.clientById(entry.clientId)?.name ??
                            'Unknown client',
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      Text(
                        '${stampLabel(entry.startedAt)}'
                        '${entry.task.isEmpty ? '' : ' - ${entry.task}'}'
                        '${entry.idleSeconds > 0 ? ' - ${formatDuration(entry.idleSeconds)} idle off' : ''}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  formatDuration(entry.workedSeconds),
                  style: AppTheme.figures,
                ),
                const SizedBox(width: 6),
                if (entry.isBilled)
                  const Tag('billed')
                else
                  IconButton(
                    tooltip: 'Delete this entry',
                    onPressed: () => store.deleteEntry(entry.id),
                    icon: const Icon(Icons.delete_outline, size: 20),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Lets the user add time they worked away from the app - the honest answer to
/// an app that can only watch its own window.
Future<void> showManualTimeSheet(BuildContext context, Client client) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _ManualTimeSheet(client: client),
  );
}

class _ManualTimeSheet extends StatefulWidget {
  const _ManualTimeSheet({required this.client});

  final Client client;

  @override
  State<_ManualTimeSheet> createState() => _ManualTimeSheetState();
}

class _ManualTimeSheetState extends State<_ManualTimeSheet> {
  final TextEditingController _hours = TextEditingController();
  final TextEditingController _minutes = TextEditingController();
  final TextEditingController _task = TextEditingController();
  late DateTime _day = WorkspaceScope.read(context).now;

  @override
  void dispose() {
    _hours.dispose();
    _minutes.dispose();
    _task.dispose();
    super.dispose();
  }

  int get _seconds {
    final h = int.tryParse(_hours.text.trim()) ?? 0;
    final m = int.tryParse(_minutes.text.trim()) ?? 0;
    if (h < 0 || m < 0 || m > 59 || h > 23) return -1;
    return h * 3600 + m * 60;
  }

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.read(context);
    final seconds = _seconds;
    final valid = seconds > 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Add time for ${widget.client.name}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            'For work done away from this app - a client call, a document '
            'written in their system.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _hours,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Hours'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _minutes,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Minutes'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _task,
            decoration: const InputDecoration(labelText: 'Task (optional)'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _day,
                firstDate: DateTime(_day.year - 2),
                lastDate: _day,
              );
              if (picked != null) setState(() => _day = picked);
            },
            icon: const Icon(Icons.event_outlined),
            label: Text('Day: ${dayLabel(_day)}'),
          ),
          const SizedBox(height: 10),
          if (valid)
            Text(
              'Billable: '
              '${formatHoursDecimal(widget.client.billableSeconds(seconds))} h '
              '= ${widget.client.chargeFor(seconds).withCode}',
              style: AppTheme.figures,
            ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: !valid
                ? null
                : () async {
                    await store.addManualEntry(
                      clientId: widget.client.id,
                      startedAt: DateTime(_day.year, _day.month, _day.day, 9),
                      workedSeconds: seconds,
                      task: _task.text,
                    );
                    if (context.mounted) Navigator.of(context).pop();
                  },
            child: const Text('Add to the timesheet'),
          ),
        ],
      ),
    );
  }
}
