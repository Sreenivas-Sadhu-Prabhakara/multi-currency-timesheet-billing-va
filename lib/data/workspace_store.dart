import 'dart:async';

import 'package:flutter/foundation.dart';

import '../domain/bir_log.dart';
import '../domain/client.dart';
import '../domain/fx.dart';
import '../domain/invoice.dart';
import '../domain/money.dart';
import '../domain/payout.dart';
import '../domain/timesheet.dart';
import '../domain/workspace.dart';
import 'workspace_repository.dart';

/// Holds the one book the app is showing, plus the timer that is running right
/// now, and writes every change straight to the device.
///
/// All the arithmetic lives in `lib/domain/`; this class only decides *when* to
/// save, where new ids come from, and what the clock says.
class WorkspaceStore extends ChangeNotifier {
  WorkspaceStore(this._repository, {DateTime Function()? clock})
    : _workspace = _repository.load(),
      _now = clock ?? DateTime.now;

  final WorkspaceRepository _repository;

  /// Injected so the timer and the idle rule can be driven from a test.
  final DateTime Function() _now;

  Workspace _workspace;
  Workspace get workspace => _workspace;

  RunningSession? _session;
  RunningSession? get session => _session;

  Timer? _ticker;

  /// Set when the last write could not be stored, so the UI can say so instead
  /// of pretending the change is safe.
  String? _saveError;
  String? get saveError => _saveError;

  /// False when the device gave the app nowhere to keep the book. Reported
  /// before the first change rather than after one is lost.
  bool get isPersistent => _repository.isPersistent;

  int _sequence = 0;

  DateTime get now => _now();

  /// Ids only have to be unique inside one device's book, so the clock plus a
  /// counter is enough and keeps the app free of another dependency.
  String _newId(String prefix) {
    _sequence++;
    final stamp = _now().microsecondsSinceEpoch.toRadixString(36);
    return '$prefix-$stamp-$_sequence';
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _commit(Workspace next) async {
    _workspace = next;
    notifyListeners();
    final ok = await _repository.save(next);
    final error = ok ? null : 'This device would not store the last change.';
    if (error != _saveError) {
      _saveError = error;
      notifyListeners();
    }
  }

  // --- clients -------------------------------------------------------------

  Future<Client> addClient({
    required String name,
    required Money hourlyRate,
    BillingIncrement increment = BillingIncrement.perQuarterHour,
    IncrementRounding rounding = IncrementRounding.nearest,
    PayoutChannel channel = PayoutChannel.wise,
    String country = '',
    bool zeroRatedVat = true,
  }) async {
    final client = Client(
      id: _newId('c'),
      name: name.trim(),
      hourlyRate: hourlyRate,
      increment: increment,
      rounding: rounding,
      channel: channel,
      country: country.trim(),
      zeroRatedVat: zeroRatedVat,
    );
    await _commit(_workspace.withClient(client));
    return client;
  }

  Future<void> updateClient(Client client) =>
      _commit(_workspace.withClient(client));

  /// Archives rather than deletes: the invoices and hours already recorded
  /// against a client have to keep naming someone.
  Future<void> archiveClient(String clientId, {bool archived = true}) async {
    final client = _workspace.clientById(clientId);
    if (client == null) return;
    if (_session?.clientId == clientId && archived) await stopTimer();
    await _commit(_workspace.withClient(client.copyWith(archived: archived)));
  }

  // --- the timer -----------------------------------------------------------

  bool get isRunning => _session != null;

  /// Starts the clock for one client. Any clock already running is stopped
  /// first and saved, so two clients can never be billed for the same minute.
  Future<void> startTimer(String clientId, {String task = ''}) async {
    if (_workspace.clientById(clientId) == null) return;
    if (_session != null) await stopTimer();
    final at = _now();
    _session = RunningSession(
      clientId: clientId,
      startedAt: at,
      lastInteraction: at,
      task: task.trim(),
    );
    _ticker ??= Timer.periodic(
      const Duration(seconds: 1),
      (_) => notifyListeners(),
    );
    notifyListeners();
  }

  /// Stops the clock and writes the session to the book.
  ///
  /// A session shorter than a second is dropped rather than written as a
  /// zero-hour line - a mis-tap should not leave a row in the timesheet.
  Future<TimeEntry?> stopTimer() async {
    final session = _session;
    _session = null;
    _ticker?.cancel();
    _ticker = null;
    if (session == null) {
      notifyListeners();
      return null;
    }
    final entry = session.toEntry(_newId('t'), _now());
    if (entry.workedSeconds <= 0) {
      notifyListeners();
      return null;
    }
    await _commit(_workspace.withEntry(entry));
    return entry;
  }

  /// Called from the UI whenever the user touches the app, and when the app
  /// comes back to the foreground.
  void noteInteraction({bool fromBackground = false}) {
    final session = _session;
    if (session == null) return;
    _session = session.copyWith(
      lastInteraction: _now(),
      sawBackground: fromBackground || session.sawBackground,
    );
  }

  /// Records that the operating system put the app in the background.
  void noteBackgrounded() {
    final session = _session;
    if (session == null) return;
    _session = session.copyWith(sawBackground: true);
  }

  /// The gap the app wants the user to answer for, or `null`.
  IdleReview? get pendingIdleReview =>
      _session?.pendingReview(_now(), _workspace.idlePolicy);

  /// The user says the quiet stretch was work after all.
  void keepIdle() {
    final session = _session;
    if (session == null) return;
    _session = session.copyWith(
      reviewedUpTo: _now(),
      lastInteraction: _now(),
      sawBackground: false,
    );
    notifyListeners();
  }

  /// The user says the quiet stretch was not work: take it off the session.
  void deductIdle(IdleReview review) {
    final session = _session;
    if (session == null) return;
    _session = session.copyWith(
      deductedSeconds: session.deductedSeconds + review.idleSeconds,
      reviewedUpTo: _now(),
      lastInteraction: _now(),
      sawBackground: false,
    );
    notifyListeners();
  }

  /// Adds a stretch of work the user did away from the app, or corrects one.
  Future<TimeEntry?> addManualEntry({
    required String clientId,
    required DateTime startedAt,
    required int workedSeconds,
    String task = '',
  }) async {
    if (_workspace.clientById(clientId) == null) return null;
    if (workedSeconds <= 0 || workedSeconds > 24 * 3600) return null;
    final entry = TimeEntry(
      id: _newId('t'),
      clientId: clientId,
      startedAt: startedAt,
      workedSeconds: workedSeconds,
      task: task.trim(),
    );
    await _commit(_workspace.withEntry(entry));
    return entry;
  }

  Future<void> deleteEntry(String entryId) =>
      _commit(_workspace.withoutEntry(entryId));

  Future<void> setIdlePolicy(IdlePolicy policy) =>
      _commit(_workspace.copyWith(idlePolicy: policy));

  // --- rates ---------------------------------------------------------------

  Future<void> recordRate(FxRate rate) =>
      _commit(_workspace.copyWith(fxBook: _workspace.fxBook.with_(rate)));

  Future<void> forgetRate(FxRate rate) =>
      _commit(_workspace.copyWith(fxBook: _workspace.fxBook.without(rate)));

  // --- invoices ------------------------------------------------------------

  /// Raises a draft invoice from everything unbilled for one client.
  ///
  /// Returns `null` when there is nothing to bill, or when the client is
  /// billed in a foreign currency and no rate has been recorded for it - the
  /// app will not raise a document it cannot state in pesos.
  Future<Invoice?> draftInvoiceFor(String clientId, {FxRate? rate}) async {
    final client = _workspace.clientById(clientId);
    if (client == null) return null;
    final unbilled = _workspace.unbilledFor(clientId);
    if (unbilled.isEmpty) return null;

    final issuedAt = _now();
    final fx = client.currency == Currency.home
        ? null
        : rate ?? _workspace.fxBook.asOfFor(client.currency, issuedAt);
    if (client.currency != Currency.home && fx == null) return null;

    final lines = linesFromEntries(
      entries: unbilled,
      ratePerHour: client.hourlyRate,
      increment: client.increment,
      rounding: client.rounding,
      fxRate: fx,
    );
    if (lines.isEmpty) return null;

    final invoice = Invoice(
      id: _newId('i'),
      number: nextInvoiceNumber(_workspace.invoices, issuedAt),
      clientId: clientId,
      currency: client.currency,
      issuedAt: issuedAt,
      lines: lines,
      zeroRatedVat: client.zeroRatedVat,
    );
    if (!invoice.currencyIsConsistent) return null;

    final billedIds = {for (final l in lines) ...l.timeEntryIds};
    await _commit(
      _workspace
          .withInvoice(invoice)
          .copyWith(
            entries: [
              for (final e in _workspace.entries)
                if (billedIds.contains(e.id))
                  e.copyWith(invoiceId: invoice.id)
                else
                  e,
            ],
          ),
    );
    return invoice;
  }

  Future<void> markInvoiceSent(String invoiceId) async {
    final invoice = _workspace.invoiceById(invoiceId);
    if (invoice == null || invoice.status != InvoiceStatus.draft) return;
    await _commit(
      _workspace.withInvoice(invoice.copyWith(status: InvoiceStatus.sent)),
    );
  }

  Future<void> cancelInvoice(String invoiceId) =>
      _commit(_workspace.withCancelledInvoice(invoiceId));

  Future<void> setInvoiceNumber(String invoiceId, String number) async {
    final invoice = _workspace.invoiceById(invoiceId);
    if (invoice == null || number.trim().isEmpty) return;
    await _commit(
      _workspace.withInvoice(invoice.copyWith(number: number.trim())),
    );
  }

  /// Replaces the FX rate on every line of a draft invoice. A sent invoice is
  /// left alone: the client already has the old figure.
  Future<void> restateInvoice(String invoiceId, FxRate rate) async {
    final invoice = _workspace.invoiceById(invoiceId);
    if (invoice == null || invoice.status != InvoiceStatus.draft) return;
    if (invoice.currency != rate.base) return;
    await _commit(
      _workspace.withInvoice(
        invoice.copyWith(
          lines: [for (final l in invoice.lines) l.copyWith(fxRate: rate)],
        ),
      ),
    );
  }

  // --- payouts -------------------------------------------------------------

  /// Records money that arrived and spreads it over that client's open
  /// invoices, oldest first.
  Future<Payout?> recordPayout({
    required String clientId,
    required DateTime receivedAt,
    required PayoutChannel channel,
    required Money gross,
    required Money fee,
    FxRate? rate,
    Money? creditedHome,
    String reference = '',
  }) async {
    if (_workspace.clientById(clientId) == null) return null;
    if (!gross.isPositive || fee.isNegative) return null;
    if (fee.currency != gross.currency) return null;
    if (fee > gross) return null;
    if (gross.currency != Currency.home && rate == null) return null;
    if (rate != null && rate.base != gross.currency) return null;

    final draft = Payout(
      id: _newId('p'),
      clientId: clientId,
      receivedAt: receivedAt,
      channel: channel,
      gross: gross,
      fee: fee,
      rate: gross.currency == Currency.home ? null : rate,
      creditedHome: creditedHome,
      reference: reference.trim(),
    );
    final payout = draft.copyWith(
      allocations: allocate(payout: draft, settlements: _workspace.settlements),
    );
    var next = _workspace.withPayout(payout);
    if (rate != null) next = next.copyWith(fxBook: next.fxBook.with_(rate));
    await _commit(next);
    return payout;
  }

  /// Re-runs the allocation for one payout, after an invoice was added or
  /// cancelled.
  Future<void> reallocatePayout(String payoutId) async {
    final payout = _workspace.payouts
        .where((p) => p.id == payoutId)
        .firstOrNull;
    if (payout == null) return;
    final others = _workspace.copyWith(
      payouts: _workspace.payouts
          .where((p) => p.id != payoutId)
          .toList(growable: false),
    );
    await _commit(
      _workspace.withPayout(
        payout.copyWith(
          allocations: allocate(
            payout: payout,
            settlements: others.settlements,
          ),
        ),
      ),
    );
  }

  Future<void> deletePayout(String payoutId) =>
      _commit(_workspace.withoutPayout(payoutId));

  // --- tax parameters ------------------------------------------------------

  Future<void> setTaxSettings(TaxSettings settings) =>
      _commit(_workspace.copyWith(tax: settings));

  /// Empties the book on this device. There is no copy anywhere else, so the
  /// caller must confirm first.
  Future<void> deleteEverything() async {
    await _repository.clear();
    _session = null;
    _ticker?.cancel();
    _ticker = null;
    _workspace = Workspace.empty;
    notifyListeners();
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final it = iterator;
    return it.moveNext() ? it.current : null;
  }
}
