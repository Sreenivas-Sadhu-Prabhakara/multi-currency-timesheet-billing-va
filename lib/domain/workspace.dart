/// The whole book: clients, hours, invoices, payouts, rates and the agency's
/// own tax parameters, in one immutable document.
///
/// Every change returns a new [Workspace], which is what makes the undo in the
/// UI a one-liner and makes the whole state testable without a device. The
/// document is small - a year of a five-person agency is a few hundred
/// kilobytes of JSON - so there is nothing to gain from a database engine and
/// a great deal to gain from a file a person can read with their own eyes.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'bir_log.dart';
import 'client.dart';
import 'fx.dart';
import 'invoice.dart';
import 'money.dart';
import 'payout.dart';
import 'timesheet.dart';

class Workspace {
  const Workspace({
    this.clients = const <Client>[],
    this.entries = const <TimeEntry>[],
    this.invoices = const <Invoice>[],
    this.payouts = const <Payout>[],
    this.fxBook = const FxBook.empty(),
    this.tax = const TaxSettings(),
    this.idlePolicy = const IdlePolicy(),
  });

  static const Workspace empty = Workspace();

  final List<Client> clients;
  final List<TimeEntry> entries;
  final List<Invoice> invoices;
  final List<Payout> payouts;
  final FxBook fxBook;
  final TaxSettings tax;
  final IdlePolicy idlePolicy;

  /// The storage key's version. Bumped only by a format change that needs a
  /// migration, so an old document is never read as if it were a new one.
  static const String formatVersion = '1';

  bool get isEmpty =>
      clients.isEmpty && entries.isEmpty && invoices.isEmpty && payouts.isEmpty;

  Client? clientById(String id) {
    for (final c in clients) {
      if (c.id == id) return c;
    }
    return null;
  }

  Invoice? invoiceById(String id) {
    for (final i in invoices) {
      if (i.id == id) return i;
    }
    return null;
  }

  TimeEntry? entryById(String id) {
    for (final e in entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// Clients still being worked for, in the order they were added.
  List<Client> get activeClients =>
      clients.where((c) => !c.archived).toList(growable: false);

  /// Entries for [clientId] that no invoice has claimed yet, oldest first.
  List<TimeEntry> unbilledFor(String clientId) =>
      (entries.where((e) => e.clientId == clientId && !e.isBilled).toList()
            ..sort((a, b) => a.startedAt.compareTo(b.startedAt)))
          .toList(growable: false);

  /// Worked seconds not yet on an invoice, for one client.
  int unbilledSecondsFor(String clientId) =>
      unbilledFor(clientId).fold(0, (sum, e) => sum + e.workedSeconds);

  /// What that unbilled time is worth to the client, at today's agreed rate.
  /// `null` for an unknown client.
  Money? unbilledValueFor(String clientId) {
    final client = clientById(clientId);
    if (client == null) return null;
    return client.chargeFor(unbilledSecondsFor(clientId));
  }

  /// Entries that started on the same calendar day as [day].
  List<TimeEntry> entriesOn(DateTime day) => entries
      .where(
        (e) =>
            e.startedAt.year == day.year &&
            e.startedAt.month == day.month &&
            e.startedAt.day == day.day,
      )
      .toList(growable: false);

  /// Seconds worked on [day], across all clients.
  int secondsOn(DateTime day) =>
      entriesOn(day).fold(0, (sum, e) => sum + e.workedSeconds);

  /// Invoices for one client, newest first.
  List<Invoice> invoicesFor(String clientId) =>
      (invoices.where((i) => i.clientId == clientId).toList()
            ..sort((a, b) => b.issuedAt.compareTo(a.issuedAt)))
          .toList(growable: false);

  /// Where every invoice stands once the payouts are counted.
  List<Settlement> get settlements =>
      settlementsFor(invoices: invoices, payouts: payouts);

  Settlement? settlementFor(String invoiceId) {
    for (final s in settlements) {
      if (s.invoice.id == invoiceId) return s;
    }
    return null;
  }

  /// Payouts newest first.
  List<Payout> get payoutsNewestFirst =>
      (payouts.toList()..sort((a, b) => b.receivedAt.compareTo(a.receivedAt)))
          .toList(growable: false);

  /// The peso income log: gross sales on the rule of each date, and receipts.
  IncomeLog get incomeLog => buildIncomeLog(
    payouts: payouts,
    invoices: invoices,
    clients: clients,
    settings: tax,
  );

  /// Everything sent and not yet settled, per client currency. Returned as a
  /// list because the amounts are in different currencies and must not be
  /// added without a stated rate.
  List<Money> get outstandingByCurrency {
    final byCurrency = <Currency, int>{};
    for (final s in settlements) {
      if (s.invoice.isCancelled) continue;
      if (s.invoice.status == InvoiceStatus.draft) continue;
      if (!s.outstanding.isPositive) continue;
      byCurrency.update(
        s.invoice.currency,
        (v) => v + s.outstanding.minor,
        ifAbsent: () => s.outstanding.minor,
      );
    }
    final out = [for (final e in byCurrency.entries) Money(e.value, e.key)]
      ..sort((a, b) => a.currency.code.compareTo(b.currency.code));
    return out;
  }

  Workspace copyWith({
    List<Client>? clients,
    List<TimeEntry>? entries,
    List<Invoice>? invoices,
    List<Payout>? payouts,
    FxBook? fxBook,
    TaxSettings? tax,
    IdlePolicy? idlePolicy,
  }) => Workspace(
    clients: clients ?? this.clients,
    entries: entries ?? this.entries,
    invoices: invoices ?? this.invoices,
    payouts: payouts ?? this.payouts,
    fxBook: fxBook ?? this.fxBook,
    tax: tax ?? this.tax,
    idlePolicy: idlePolicy ?? this.idlePolicy,
  );

  Workspace withClient(Client client) =>
      copyWith(clients: _upsert(clients, client, (c) => c.id == client.id));

  Workspace withEntry(TimeEntry entry) =>
      copyWith(entries: _upsert(entries, entry, (e) => e.id == entry.id));

  Workspace withInvoice(Invoice invoice) =>
      copyWith(invoices: _upsert(invoices, invoice, (i) => i.id == invoice.id));

  Workspace withPayout(Payout payout) =>
      copyWith(payouts: _upsert(payouts, payout, (p) => p.id == payout.id));

  /// Removes a time entry. A billed entry stays: deleting the hours an invoice
  /// was built from would leave the invoice unexplainable.
  Workspace withoutEntry(String entryId) {
    final entry = entryById(entryId);
    if (entry == null || entry.isBilled) return this;
    return copyWith(
      entries: entries.where((e) => e.id != entryId).toList(growable: false),
    );
  }

  /// Cancels an invoice and releases its hours back to unbilled, so they can be
  /// put on a corrected invoice.
  ///
  /// Cancel rather than delete: a number that was issued to a client must stay
  /// in the book, marked cancelled, or the numbering has a hole in it.
  Workspace withCancelledInvoice(String invoiceId) {
    final invoice = invoiceById(invoiceId);
    if (invoice == null || invoice.isCancelled) return this;
    return copyWith(
      invoices: _upsert(
        invoices,
        invoice.copyWith(status: InvoiceStatus.cancelled),
        (i) => i.id == invoiceId,
      ),
      entries: [
        for (final e in entries)
          if (e.invoiceId == invoiceId) e.copyWith(invoiceId: null) else e,
      ],
    );
  }

  Workspace withoutPayout(String payoutId) => copyWith(
    payouts: payouts.where((p) => p.id != payoutId).toList(growable: false),
  );

  static List<T> _upsert<T>(List<T> list, T value, bool Function(T) matches) {
    final out = list.toList();
    final at = out.indexWhere(matches);
    if (at >= 0) {
      out[at] = value;
    } else {
      out.add(value);
    }
    return List<T>.unmodifiable(out);
  }

  Map<String, Object?> toJson() => {
    'version': formatVersion,
    'clients': clients.map((c) => c.toJson()).toList(),
    'entries': entries.map((e) => e.toJson()).toList(),
    'invoices': invoices.map((i) => i.toJson()).toList(),
    'payouts': payouts.map((p) => p.toJson()).toList(),
    'fx': fxBook.toJson(),
    'tax': tax.toJson(),
    'idle': idlePolicy.toJson(),
  };

  /// Reads a stored document. A missing or damaged section comes back empty
  /// rather than throwing: a VA opening the app between client calls cannot
  /// act on a parse error, and losing one damaged payout is better than losing
  /// the book.
  static Workspace fromJson(Object? json) {
    if (json is! Map) return Workspace.empty;
    final clients =
        storedList(
          json['clients'],
        )?.map(Client.fromJson).whereType<Client>().toList(growable: false) ??
        const <Client>[];
    final invoices =
        storedList(
          json['invoices'],
        )?.map(Invoice.fromJson).whereType<Invoice>().toList(growable: false) ??
        const <Invoice>[];
    return Workspace(
      clients: clients,
      entries:
          storedList(json['entries'])
              ?.map(TimeEntry.fromJson)
              .whereType<TimeEntry>()
              .toList(growable: false) ??
          const <TimeEntry>[],
      invoices: invoices,
      payouts:
          storedList(
            json['payouts'],
          )?.map(Payout.fromJson).whereType<Payout>().toList(growable: false) ??
          const <Payout>[],
      fxBook: FxBook.fromJson(json['fx']),
      tax: TaxSettings.fromJson(json['tax']),
      idlePolicy: IdlePolicy.fromJson(json['idle']),
    );
  }
}
