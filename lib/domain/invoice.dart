/// Invoices: hours turned into an amount a client owes, in the client's
/// currency, with the peso value of every line recorded alongside it.
///
/// The shape of an invoice line here is the answer to one question: *can this
/// document be reproduced, to the centavo, two years from now?* It can,
/// because every line stores its inputs - the billable seconds, the rate per
/// hour and the FX rate that was used - and the amounts are derived from them
/// on the spot. Nothing is stored as a result that could drift away from the
/// inputs that produced it, and no rate is ever looked up again later.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'fx.dart';
import 'money.dart';
import 'timesheet.dart';

/// Where an invoice stands. There is no "paid" state: whether an invoice is
/// paid is decided by the payouts allocated to it, so it cannot be ticked by
/// hand and then disagree with the money that arrived.
enum InvoiceStatus {
  draft('Draft'),
  sent('Sent'),
  cancelled('Cancelled');

  const InvoiceStatus(this.label);

  final String label;

  static InvoiceStatus fromName(Object? name) {
    for (final v in InvoiceStatus.values) {
      if (v.name == name) return v;
    }
    return InvoiceStatus.draft;
  }
}

/// One line of an invoice: a block of billable time at an agreed rate.
class InvoiceLine {
  const InvoiceLine({
    required this.description,
    required this.billableSeconds,
    required this.ratePerHour,
    this.fxRate,
    this.timeEntryIds = const <String>[],
  });

  final String description;

  /// Seconds after the client's rounding rule was applied. Stored rounded, so
  /// the hours printed on the invoice are the hours charged for.
  final int billableSeconds;

  /// The agreed rate per hour, in the invoice's currency.
  final Money ratePerHour;

  /// The rate used to state this line in pesos. `null` only when the line is
  /// already in pesos; a foreign line without a rate cannot be totalled and
  /// the app says so rather than guessing.
  ///
  /// Kept per line, not per invoice, because a long engagement can legitimately
  /// have lines agreed at different rates - a retainer fixed when the contract
  /// was signed alongside overtime converted at the month's rate.
  final FxRate? fxRate;

  /// Which timesheet entries this line came from, so the annex can show them.
  final List<String> timeEntryIds;

  Currency get currency => ratePerHour.currency;

  /// What the client owes for this line.
  ///
  /// `rate.minor x seconds / 3600`, rounded half up exactly once. The same
  /// computation as [Client.chargeFor]; the rate and the seconds on the line
  /// are the record, so re-deriving the amount always gives the same answer.
  Money get amount => Money(
    divRoundHalfUp(
      BigInt.from(ratePerHour.minor) * BigInt.from(billableSeconds),
      BigInt.from(3600),
    ),
    currency,
  );

  /// This line in pesos, at the rate stored on the line.
  ///
  /// Rounding happens here, once per line, and the invoice's peso total is the
  /// sum of these - so the total always equals what the lines show. Converting
  /// the total instead would be off by a centavo or two against the lines, and
  /// an invoice whose column does not add up gets queried.
  Money? get homeAmount {
    if (currency == Currency.home) return amount;
    final rate = fxRate;
    if (rate == null) return null;
    return rate.convert(amount);
  }

  /// `12.50 h` - for the printed line.
  String get hoursText => '${formatHoursDecimal(billableSeconds)} h';

  InvoiceLine copyWith({
    String? description,
    int? billableSeconds,
    Money? ratePerHour,
    Object? fxRate = _unset,
  }) => InvoiceLine(
    description: description ?? this.description,
    billableSeconds: billableSeconds ?? this.billableSeconds,
    ratePerHour: ratePerHour ?? this.ratePerHour,
    fxRate: fxRate == _unset ? this.fxRate : fxRate as FxRate?,
    timeEntryIds: timeEntryIds,
  );

  static const Object _unset = Object();

  Map<String, Object?> toJson() => {
    'description': description,
    'seconds': billableSeconds,
    'rate': ratePerHour.toJson(),
    if (fxRate != null) 'fx': fxRate!.toJson(),
    'entries': timeEntryIds,
  };

  static InvoiceLine? fromJson(Object? json) {
    if (json is! Map) return null;
    final seconds = json['seconds'];
    if (seconds is! int || seconds < 0) return null;
    final rate = json['rate'];
    if (rate is! Map) return null;
    return InvoiceLine(
      description: json['description'] as String? ?? '',
      billableSeconds: seconds,
      ratePerHour: Money.fromJson(rate, fallback: Currency.usd),
      fxRate: FxRate.fromJson(json['fx']),
      timeEntryIds:
          storedList(
            json['entries'],
          )?.whereType<String>().toList(growable: false) ??
          const <String>[],
    );
  }
}

/// One invoice to one client, in one currency.
class Invoice {
  const Invoice({
    required this.id,
    required this.number,
    required this.clientId,
    required this.currency,
    required this.issuedAt,
    required this.lines,
    this.status = InvoiceStatus.draft,
    this.dueAt,
    this.note = '',
    this.zeroRatedVat = true,
  });

  final String id;

  /// The number the client sees, e.g. `2026-014`. The agency controls it; the
  /// app only suggests the next one.
  final String number;

  final String clientId;

  /// The currency every line on this invoice is in. A line in another
  /// currency is rejected by [currencyIsConsistent] - mixing currencies inside
  /// one invoice is a billing error, not a feature.
  final Currency currency;

  final DateTime issuedAt;
  final DateTime? dueAt;
  final List<InvoiceLine> lines;
  final InvoiceStatus status;
  final String note;

  /// Copied from the client when the invoice is raised, then frozen: a change
  /// of opinion next year must not rewrite a document already sent.
  final bool zeroRatedVat;

  bool get isCancelled => status == InvoiceStatus.cancelled;

  /// False when a line has drifted into another currency - a guard against a
  /// bug upstream, checked by the store before saving.
  bool get currencyIsConsistent => lines.every((l) => l.currency == currency);

  /// Billable seconds across the invoice.
  int get billableSeconds => lines.fold(0, (sum, l) => sum + l.billableSeconds);

  /// The amount the client owes, in the invoice's currency. The sum of the
  /// lines as printed.
  Money get total {
    var sum = Money.zero(currency);
    for (final line in lines) {
      sum += line.amount;
    }
    return sum;
  }

  /// The invoice in pesos, or `null` when a foreign line has no stored rate.
  ///
  /// The sum of the per-line peso amounts, so it matches the column on the
  /// page. Never a conversion of [total], which would differ by a centavo.
  Money? get homeTotal {
    var sum = Money.zero(Currency.home);
    for (final line in lines) {
      final home = line.homeAmount;
      if (home == null) return null;
      sum += home;
    }
    return sum;
  }

  /// True when every foreign line carries the rate it was converted at.
  bool get hasAllRates =>
      lines.every((l) => l.currency == Currency.home || l.fxRate != null);

  /// The distinct rates used on this invoice, newest first - printed under the
  /// total so the client and the auditor see what was applied.
  List<FxRate> get ratesUsed {
    final out = <FxRate>[];
    for (final line in lines) {
      final rate = line.fxRate;
      if (rate != null && !out.contains(rate)) out.add(rate);
    }
    out.sort((a, b) => b.asOf.compareTo(a.asOf));
    return out;
  }

  Invoice copyWith({
    String? number,
    DateTime? issuedAt,
    Object? dueAt = _unset,
    List<InvoiceLine>? lines,
    InvoiceStatus? status,
    String? note,
  }) => Invoice(
    id: id,
    number: number ?? this.number,
    clientId: clientId,
    currency: currency,
    issuedAt: issuedAt ?? this.issuedAt,
    dueAt: dueAt == _unset ? this.dueAt : dueAt as DateTime?,
    lines: lines ?? this.lines,
    status: status ?? this.status,
    note: note ?? this.note,
    zeroRatedVat: zeroRatedVat,
  );

  static const Object _unset = Object();

  Map<String, Object?> toJson() => {
    'id': id,
    'number': number,
    'clientId': clientId,
    'currency': currency.code,
    'issuedAt': issuedAt.toIso8601String(),
    if (dueAt != null) 'dueAt': dueAt!.toIso8601String(),
    'status': status.name,
    'note': note,
    'zeroRatedVat': zeroRatedVat,
    'lines': lines.map((l) => l.toJson()).toList(),
  };

  static Invoice? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final clientId = json['clientId'];
    final issuedAt = DateTime.tryParse(json['issuedAt'] as String? ?? '');
    if (id is! String || clientId is! String || issuedAt == null) return null;
    final currency = Currency.fromCodeOr(json['currency'], Currency.usd);
    return Invoice(
      id: id,
      number: json['number'] as String? ?? id,
      clientId: clientId,
      currency: currency,
      issuedAt: issuedAt,
      dueAt: DateTime.tryParse(json['dueAt'] as String? ?? ''),
      status: InvoiceStatus.fromName(json['status']),
      note: json['note'] as String? ?? '',
      zeroRatedVat: json['zeroRatedVat'] as bool? ?? true,
      lines:
          storedList(json['lines'])
              ?.map(InvoiceLine.fromJson)
              .whereType<InvoiceLine>()
              .where((l) => l.currency == currency)
              .toList(growable: false) ??
          const <InvoiceLine>[],
    );
  }
}

/// Suggests the next invoice number: `<year>-<serial>`, the serial continuing
/// from the highest one already used this year.
///
/// A suggestion only. Philippine rules on receipt and invoice numbering are
/// strict and are set by the BIR when it approves the taxpayer's own invoices,
/// so the agency must be able to type their own number over this one.
String nextInvoiceNumber(Iterable<Invoice> existing, DateTime now) {
  final prefix = '${now.year}-';
  var highest = 0;
  for (final inv in existing) {
    if (!inv.number.startsWith(prefix)) continue;
    final serial = int.tryParse(inv.number.substring(prefix.length));
    if (serial != null && serial > highest) highest = serial;
  }
  return '$prefix${(highest + 1).toString().padLeft(3, '0')}';
}

/// Groups unbilled time entries for one client into invoice lines, one line
/// per task description, and rounds each line once.
///
/// Rounding per line, not per entry: a client billing in quarter hours and
/// charged for eight separate nine-minute entries would otherwise pay for two
/// hours instead of seventy-two minutes. Grouping first and rounding the
/// group is both cheaper for the client and what the contract means.
List<InvoiceLine> linesFromEntries({
  required Iterable<TimeEntry> entries,
  required Money ratePerHour,
  required BillingIncrement increment,
  required IncrementRounding rounding,
  required FxRate? fxRate,
}) {
  final order = <String>[];
  final workedByTask = <String, int>{};
  final idsByTask = <String, List<String>>{};
  for (final entry in entries) {
    final key = entry.task.trim().isEmpty ? 'Hours worked' : entry.task.trim();
    if (!workedByTask.containsKey(key)) {
      order.add(key);
      workedByTask[key] = 0;
      idsByTask[key] = <String>[];
    }
    workedByTask[key] = workedByTask[key]! + entry.workedSeconds;
    idsByTask[key]!.add(entry.id);
  }
  return [
    for (final task in order)
      if (roundToIncrement(workedByTask[task]!, increment, rounding) > 0)
        InvoiceLine(
          description: task,
          billableSeconds: roundToIncrement(
            workedByTask[task]!,
            increment,
            rounding,
          ),
          ratePerHour: ratePerHour,
          fxRate: ratePerHour.currency == Currency.home ? null : fxRate,
          timeEntryIds: idsByTask[task]!,
        ),
  ];
}
