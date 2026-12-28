/// Plain-text exports: the income log, the timesheet and one invoice.
///
/// CSV, because the agency's accountant opens spreadsheets, and because a
/// local file the owner can read is the only backup this app has. Every money
/// column is written as a plain decimal with the currency in its own column,
/// so a spreadsheet reads it as a number and nobody has to guess which
/// currency a figure is in.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'bir_log.dart';
import 'client.dart';
import 'invoice.dart';
import 'money.dart';
import 'timesheet.dart';

/// Quotes one CSV field. A field is quoted whenever it contains a comma, a
/// quote or a newline, and an embedded quote is doubled - RFC 4180.
String csvField(String value) {
  if (!value.contains(RegExp('[",\n\r]'))) return value;
  return '"${value.replaceAll('"', '""')}"';
}

String csvRow(Iterable<String> fields) => fields.map(csvField).join(',');

/// `2026-03-14`
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// The income log, the cash view: one row per receipt, in pesos, with the
/// foreign amount and the exact rate beside it. Percentage tax and VAT are on
/// gross sales from [grossSalesRuleFrom]; see [grossSalesCsv].
///
/// The `confirmed` column is the one an accountant should read first: `yes`
/// means the peso figure was copied off a statement, `computed` means the app
/// derived it from the stated fee and rate and nobody has checked it against
/// the bank.
String incomeLogCsv(IncomeLog log) {
  final out = StringBuffer()
    ..writeln(
      csvRow([
        'date_received',
        'client',
        'channel',
        'e_wallet',
        'foreign_currency',
        'foreign_gross',
        'provider_fee',
        'fx_rate_to_php',
        'php_received',
        'php_confirmed',
        'vat_zero_rated_per_owner',
        'invoices',
        'reference',
      ]),
    );
  for (final r in log.rows) {
    out.writeln(
      csvRow([
        isoDate(r.receivedAt),
        r.clientName,
        r.channel.label,
        r.channel.isEWallet ? 'yes' : 'no',
        r.foreign.currency.code,
        r.foreign.plain,
        r.fee.plain,
        r.rateText,
        r.home.plain,
        r.confirmed ? 'yes' : 'computed',
        r.zeroRatedVat ? 'yes' : 'no',
        r.invoiceNumbers.join(' '),
        r.reference,
      ]),
    );
  }
  return out.toString();
}

/// The base for percentage tax and VAT: one row per amount, with the rule it
/// counts under - `billed` (an invoice from [grossSalesRuleFrom]), `received`
/// (money before it), `collected, old invoice` (the changeover) - and the
/// `received, no invoice` amounts that are not counted, marked `no`.
String grossSalesCsv(IncomeLog log) {
  final out = StringBuffer()
    ..writeln(
      csvRow([
        'date',
        'quarter',
        'basis',
        'counted_in_gross_sales',
        'client',
        'document',
        'php',
        'php_confirmed',
        'vat_zero_rated_per_owner',
      ]),
    );
  for (final s in log.sales) {
    out.writeln(
      csvRow([
        isoDate(s.date),
        s.quarter.label,
        s.basis.label,
        s.basis.counts ? 'yes' : 'no',
        s.clientName,
        s.document,
        s.home.plain,
        s.confirmed ? 'yes' : 'computed',
        s.zeroRatedVat ? 'yes' : 'no',
      ]),
    );
  }
  return out.toString();
}

/// Every time entry, so the hours behind an invoice can be checked.
String timesheetCsv({
  required Iterable<TimeEntry> entries,
  required Iterable<Client> clients,
  required Iterable<Invoice> invoices,
}) {
  final clientById = {for (final c in clients) c.id: c};
  final invoiceById = {for (final i in invoices) i.id: i};
  final out = StringBuffer()
    ..writeln(
      csvRow([
        'started',
        'client',
        'task',
        'worked_seconds',
        'idle_deducted_seconds',
        'billable_seconds',
        'billable_hours',
        'currency',
        'rate_per_hour',
        'amount',
        'invoice',
      ]),
    );
  final sorted = entries.toList()
    ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  for (final e in sorted) {
    final client = clientById[e.clientId];
    final billable =
        client?.billableSeconds(e.workedSeconds) ?? e.workedSeconds;
    final amount = client?.chargeFor(e.workedSeconds);
    out.writeln(
      csvRow([
        '${isoDate(e.startedAt)} '
            '${e.startedAt.hour.toString().padLeft(2, '0')}:'
            '${e.startedAt.minute.toString().padLeft(2, '0')}',
        client?.name ?? 'Unknown client',
        e.task,
        '${e.workedSeconds}',
        '${e.idleSeconds}',
        '$billable',
        formatHoursDecimal(billable),
        client?.currency.code ?? '',
        client?.hourlyRate.plain ?? '',
        amount?.plain ?? '',
        e.invoiceId == null
            ? ''
            : invoiceById[e.invoiceId]?.number ?? e.invoiceId!,
      ]),
    );
  }
  return out.toString();
}

/// One invoice as plain text, ready to paste into an email.
///
/// Printed rather than rendered to PDF on purpose: a PDF library is a large
/// dependency and every client the agency has already accepts an emailed
/// statement or pastes it into their own system.
String invoiceText({
  required Invoice invoice,
  required Client client,
  required TaxSettings settings,
}) {
  final out = StringBuffer();
  if (settings.registeredName.isNotEmpty) {
    out.writeln(settings.registeredName);
  }
  if (settings.tin.isNotEmpty) out.writeln('TIN ${settings.tin}');
  out
    ..writeln()
    ..writeln('INVOICE ${invoice.number}')
    ..writeln('Date issued: ${isoDate(invoice.issuedAt)}');
  if (invoice.dueAt != null) {
    out.writeln('Due: ${isoDate(invoice.dueAt!)}');
  }
  out
    ..writeln(
      'Bill to: ${client.name}${client.country.isEmpty ? '' : ', ${client.country}'}',
    )
    ..writeln()
    ..writeln('Hours      Rate/hour        Amount   Description');
  for (final line in invoice.lines) {
    out.writeln(
      '${line.hoursText.padLeft(9)}  '
      '${line.ratePerHour.withCode.padLeft(14)}  '
      '${line.amount.withCode.padLeft(14)}   '
      '${line.description}',
    );
  }
  out
    ..writeln()
    ..writeln('Total: ${invoice.total.withCode}');
  final home = invoice.homeTotal;
  if (home != null && invoice.currency != Currency.home) {
    out.writeln('Equivalent: ${home.withCode} at the rates below');
    for (final rate in invoice.ratesUsed) {
      out.writeln(
        '  ${rate.sentence} (${isoDate(rate.asOf)}'
        '${rate.source.isEmpty ? '' : ', ${rate.source}'})',
      );
    }
  }
  if (invoice.zeroRatedVat) {
    out
      ..writeln()
      ..writeln(
        'Services rendered to a client doing business outside the '
        'Philippines, paid in foreign currency.',
      );
  }
  if (invoice.note.isNotEmpty) {
    out
      ..writeln()
      ..writeln(invoice.note);
  }
  return out.toString();
}

/// The whole workspace as JSON text, for a backup the owner keeps themselves.
String prettyJson(Object? json) {
  final out = StringBuffer();
  _write(out, json, 0);
  return out.toString();
}

void _write(StringBuffer out, Object? value, int indent) {
  const step = '  ';
  final pad = step * indent;
  if (value is Map) {
    if (value.isEmpty) {
      out.write('{}');
      return;
    }
    out.writeln('{');
    final keys = value.keys.toList();
    for (var i = 0; i < keys.length; i++) {
      out.write('$pad$step${_quote('${keys[i]}')}: ');
      _write(out, value[keys[i]], indent + 1);
      out.writeln(i == keys.length - 1 ? '' : ',');
    }
    out.write('$pad}');
  } else if (value is List) {
    if (value.isEmpty) {
      out.write('[]');
      return;
    }
    out.writeln('[');
    for (var i = 0; i < value.length; i++) {
      out.write('$pad$step');
      _write(out, value[i], indent + 1);
      out.writeln(i == value.length - 1 ? '' : ',');
    }
    out.write('$pad]');
  } else if (value is String) {
    out.write(_quote(value));
  } else if (value == null) {
    out.write('null');
  } else {
    out.write('$value');
  }
}

String _quote(String s) {
  final escaped = s
      .replaceAll('\\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r')
      .replaceAll('\t', r'\t');
  return '"$escaped"';
}
