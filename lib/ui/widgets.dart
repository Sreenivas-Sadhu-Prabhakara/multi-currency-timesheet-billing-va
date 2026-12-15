import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/money.dart';
import 'theme.dart';

/// Keeps a column of figures to a readable width on a wide window instead of
/// letting a table stretch across a 27-inch monitor.
class Centred extends StatelessWidget {
  const Centred({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: AppTheme.contentWidth),
      child: child,
    ),
  );
}

/// A titled block. Every screen is a stack of these.
class SectionCard extends StatelessWidget {
  const SectionCard({
    required this.title,
    required this.children,
    this.trailing,
    this.note,
    super.key,
  });

  final String title;
  final List<Widget> children;
  final Widget? trailing;

  /// One line under the title saying what the block means, where that is not
  /// obvious. Used a lot: most of this app is numbers that need a caption.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: text.titleMedium)),
                ?trailing,
              ],
            ),
            if (note != null) ...[
              const SizedBox(height: 4),
              Text(
                note!,
                style: text.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// A label on the left, a figure on the right, lined up with every other row.
class FigureRow extends StatelessWidget {
  const FigureRow({
    required this.label,
    required this.value,
    this.ink,
    this.sub,
    this.strong = false,
    super.key,
  });

  final String label;
  final String value;
  final Color? ink;
  final String? sub;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: strong
                      ? theme.textTheme.titleMedium
                      : theme.textTheme.bodyMedium,
                ),
                if (sub != null)
                  Text(
                    sub!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            textAlign: TextAlign.right,
            style: AppTheme.figures.copyWith(
              fontSize: strong ? 18 : 15,
              color: ink ?? theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

/// A money figure with its currency, coloured by sign.
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.amount, {
    this.withCode = true,
    this.colour = false,
    this.size = 15,
    super.key,
  });

  final Money amount;
  final bool withCode;
  final bool colour;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
    withCode ? amount.withCode : amount.format(),
    style: AppTheme.figures.copyWith(
      fontSize: size,
      color: colour
          ? AppTheme.amountInk(amount.minor, Theme.of(context).colorScheme)
          : null,
    ),
  );
}

/// The empty state of a list: says what would be here and what to do.
class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// A small badge: `Draft`, `Paid`, `computed`, `GCash`.
class Tag extends StatelessWidget {
  const Tag(this.text, {this.ink, super.key});

  final String text;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colour = ink ?? scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colour.withValues(alpha: 0.45)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: colour,
        ),
      ),
    );
  }
}

/// A caution the user has to be able to read, not a decoration.
class Caution extends StatelessWidget {
  const Caution(this.text, {this.action, super.key});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(Icons.info_outline, size: 20, color: scheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: scheme.onErrorContainer, fontSize: 14),
            ),
          ),
          if (action != null) ...[const SizedBox(width: 8), action!],
        ],
      ),
    );
  }
}

/// Shows text the user is meant to take away - a CSV, an invoice - with a
/// button that puts it on the clipboard.
///
/// The clipboard rather than a share sheet or a file picker: it is in the
/// Flutter SDK, it works on every platform this app builds for including the
/// browser, and it saved the app a dependency.
class CopyableText extends StatelessWidget {
  const CopyableText({
    required this.title,
    required this.text,
    this.lines = 10,
    super.key,
  });

  final String title;
  final String text;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          constraints: BoxConstraints(maxHeight: 22.0 * lines),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SingleChildScrollView(
            child: SelectableText(
              text.isEmpty ? '(nothing to export yet)' : text,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: text.isEmpty
              ? null
              : () async {
                  await Clipboard.setData(ClipboardData(text: text));
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text('$title copied')));
                },
          icon: const Icon(Icons.copy_all_outlined),
          label: Text('Copy $title'),
        ),
      ],
    );
  }
}

/// `14 Mar 2026`
String dayLabel(DateTime d) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

/// `14 Mar 09:32`
String stampLabel(DateTime d) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${d.day} ${months[d.month - 1]} '
      '${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}';
}
