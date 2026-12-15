/// Hours: what was worked, what is billable, and what the app may not claim
/// to know.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// The increment a client's contract bills in.
///
/// Agencies rarely bill raw seconds. "Tenth of an hour" (6 minutes) is the
/// common professional-services unit; quarter-hour is the common VA one.
enum BillingIncrement {
  perSecond('Exact seconds', 1),
  perMinute('Nearest minute', 60),
  perSixMinutes('6 minutes (0.1 h)', 360),
  perQuarterHour('15 minutes (0.25 h)', 900),
  perHalfHour('30 minutes (0.5 h)', 1800),
  perHour('1 hour', 3600);

  const BillingIncrement(this.label, this.seconds);

  final String label;

  /// The increment in seconds.
  final int seconds;

  static BillingIncrement fromName(
    Object? name, {
    BillingIncrement fallback = BillingIncrement.perMinute,
  }) {
    for (final v in BillingIncrement.values) {
      if (v.name == name) return v;
    }
    return fallback;
  }
}

/// Which way a part-increment goes.
enum IncrementRounding {
  /// Half and over goes up. Fair both ways, and the default.
  nearest('Nearest'),

  /// Any part of an increment is billed whole - only with it in the contract.
  up('Always up'),

  /// Any part of an increment is dropped.
  down('Always down');

  const IncrementRounding(this.label);

  final String label;

  static IncrementRounding fromName(Object? name) {
    for (final v in IncrementRounding.values) {
      if (v.name == name) return v;
    }
    return IncrementRounding.nearest;
  }
}

/// Rounds [workedSeconds] to the client's billing increment.
///
/// A rounded value is never negative and never below zero increments; a
/// worked session of a few seconds under [IncrementRounding.up] bills one
/// whole increment, which is why that mode needs to be in the contract.
/// Exactly zero worked seconds bills zero under every mode.
int roundToIncrement(
  int workedSeconds,
  BillingIncrement increment,
  IncrementRounding rounding,
) {
  if (workedSeconds <= 0) return 0;
  final step = increment.seconds;
  if (step <= 1) return workedSeconds;
  final whole = workedSeconds ~/ step;
  final remainder = workedSeconds % step;
  if (remainder == 0) return workedSeconds;
  switch (rounding) {
    case IncrementRounding.nearest:
      return (remainder * 2 >= step ? whole + 1 : whole) * step;
    case IncrementRounding.up:
      return (whole + 1) * step;
    case IncrementRounding.down:
      return whole * step;
  }
}

/// `7h 32m`, or `0m` - how hours are written on a timesheet.
String formatDuration(int seconds) {
  final abs = seconds.abs();
  final h = abs ~/ 3600;
  final m = (abs % 3600) ~/ 60;
  final s = abs % 60;
  final sign = seconds < 0 ? '-' : '';
  if (h > 0) return '$sign${h}h ${m}m';
  if (m > 0) return s > 0 ? '$sign${m}m ${s}s' : '$sign${m}m';
  return '$sign${s}s';
}

/// `7.53` - decimal hours, which is how an hourly invoice line reads.
///
/// Two decimals, rounded half up, for display only; the money arithmetic
/// multiplies by seconds and never by this number.
String formatHoursDecimal(int seconds) {
  final hundredths = (seconds * 100 + 1800) ~/ 3600;
  return '${hundredths ~/ 100}.${(hundredths % 100).toString().padLeft(2, '0')}';
}

/// One stretch of work against one client.
///
/// [workedSeconds] is wall-clock time with [idleSeconds] already excluded -
/// the two are kept apart so the deduction stays visible on the timesheet and
/// in the invoice annex, instead of vanishing into a smaller number.
class TimeEntry {
  const TimeEntry({
    required this.id,
    required this.clientId,
    required this.startedAt,
    required this.workedSeconds,
    this.idleSeconds = 0,
    this.task = '',
    this.invoiceId,
  });

  final String id;
  final String clientId;
  final DateTime startedAt;

  /// Seconds the agency is claiming for, before the client's rounding rule.
  final int workedSeconds;

  /// Seconds that were on the clock but have been taken off the claim.
  final int idleSeconds;

  /// What was done, for the invoice annex.
  final String task;

  /// Set once the entry has been put on an invoice. A billed entry is frozen:
  /// it cannot be edited or deleted while the invoice stands.
  final String? invoiceId;

  bool get isBilled => invoiceId != null;

  /// Wall-clock seconds the timer was open, including what was deducted.
  int get elapsedSeconds => workedSeconds + idleSeconds;

  DateTime get endedAt => startedAt.add(Duration(seconds: elapsedSeconds));

  TimeEntry copyWith({
    DateTime? startedAt,
    int? workedSeconds,
    int? idleSeconds,
    String? task,
    String? clientId,
    Object? invoiceId = _unset,
  }) => TimeEntry(
    id: id,
    clientId: clientId ?? this.clientId,
    startedAt: startedAt ?? this.startedAt,
    workedSeconds: workedSeconds ?? this.workedSeconds,
    idleSeconds: idleSeconds ?? this.idleSeconds,
    task: task ?? this.task,
    invoiceId: invoiceId == _unset ? this.invoiceId : invoiceId as String?,
  );

  static const Object _unset = Object();

  Map<String, Object?> toJson() => {
    'id': id,
    'clientId': clientId,
    'startedAt': startedAt.toIso8601String(),
    'worked': workedSeconds,
    'idle': idleSeconds,
    'task': task,
    if (invoiceId != null) 'invoiceId': invoiceId,
  };

  static TimeEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final clientId = json['clientId'];
    final startedAt = DateTime.tryParse(json['startedAt'] as String? ?? '');
    final worked = json['worked'];
    if (id is! String || clientId is! String || startedAt == null) return null;
    if (worked is! int || worked < 0) return null;
    final idle = json['idle'];
    return TimeEntry(
      id: id,
      clientId: clientId,
      startedAt: startedAt,
      workedSeconds: worked,
      idleSeconds: idle is int && idle >= 0 ? idle : 0,
      task: json['task'] as String? ?? '',
      invoiceId: json['invoiceId'] as String?,
    );
  }
}

/// How long the app waits before it treats an open timer as idle.
///
/// This is a policy, not a measurement. See [IdleReview] for exactly what the
/// app can and cannot observe.
class IdlePolicy {
  const IdlePolicy({this.thresholdSeconds = 600, this.enabled = true});

  /// A gap at least this long is brought to the user's attention. Ten minutes
  /// by default: short enough to catch a lunch break, long enough not to flag
  /// reading a brief.
  final int thresholdSeconds;

  /// Turned off for clients whose work is mostly reading or phone calls, where
  /// a quiet keyboard means nothing.
  final bool enabled;

  IdlePolicy copyWith({int? thresholdSeconds, bool? enabled}) => IdlePolicy(
    thresholdSeconds: thresholdSeconds ?? this.thresholdSeconds,
    enabled: enabled ?? this.enabled,
  );

  Map<String, Object?> toJson() => {
    'thresholdSeconds': thresholdSeconds,
    'enabled': enabled,
  };

  static IdlePolicy fromJson(Object? json) {
    if (json is! Map) return const IdlePolicy();
    final t = json['thresholdSeconds'];
    return IdlePolicy(
      thresholdSeconds: t is int && t >= 60 ? t : 600,
      enabled: json['enabled'] as bool? ?? true,
    );
  }
}

/// What the app noticed while a timer was open, and what it is asking the
/// user to decide.
///
/// The app watches **its own window**: the last time this app saw a tap, a key
/// or a scroll, and whether the operating system had it in the background. It
/// cannot see the rest of the machine - a VA who spent forty minutes writing
/// in a client's Google Doc was working, and this app has no way to know that.
/// So an idle stretch is never deducted automatically. It is reported, with
/// the reason, and the user answers.
class IdleReview {
  const IdleReview({
    required this.idleSeconds,
    required this.since,
    required this.wasBackgrounded,
  });

  final int idleSeconds;

  /// When the quiet stretch began.
  final DateTime since;

  /// True when the operating system had the app in the background for part of
  /// it - a stronger hint than a quiet keyboard, and still only a hint.
  final bool wasBackgrounded;

  String get reason => wasBackgrounded
      ? 'This app was in the background'
      : 'No typing or tapping in this app';

  /// The sentence the prompt leads with. Deliberately a question.
  String get question =>
      'Were you working on this client for the last ${formatDuration(idleSeconds)}?';
}

/// Decides whether an open timer has a stretch worth asking about.
///
/// Pure, so the rule is tested without a clock: [now] and [lastInteraction]
/// are passed in.
IdleReview? reviewIdle({
  required DateTime now,
  required DateTime lastInteraction,
  required bool wasBackgrounded,
  required IdlePolicy policy,
}) {
  if (!policy.enabled) return null;
  final quiet = now.difference(lastInteraction).inSeconds;
  if (quiet < policy.thresholdSeconds) return null;
  return IdleReview(
    idleSeconds: quiet,
    since: lastInteraction,
    wasBackgrounded: wasBackgrounded,
  );
}

/// A timer that is running right now.
///
/// Kept apart from [TimeEntry] because it is the one piece of state in the app
/// that changes with the clock rather than with a user action. It becomes a
/// [TimeEntry] when the timer is stopped, and only then.
///
/// Pure: [workedSeconds] takes `now`, so the whole rule is tested without
/// waiting for a real clock.
class RunningSession {
  const RunningSession({
    required this.clientId,
    required this.startedAt,
    required this.lastInteraction,
    this.task = '',
    this.deductedSeconds = 0,
    this.reviewedUpTo,
    this.sawBackground = false,
  });

  final String clientId;
  final DateTime startedAt;
  final String task;

  /// The last time this app saw a tap, a key or a scroll. Used by
  /// [reviewIdle]; see [IdleReview] for what that can and cannot mean.
  final DateTime lastInteraction;

  /// Seconds the user has agreed to take off this session.
  final int deductedSeconds;

  /// The end of the last stretch the user has already answered for, so the
  /// same gap is not queried twice.
  final DateTime? reviewedUpTo;

  /// Whether the operating system put the app in the background during the
  /// stretch now under review.
  final bool sawBackground;

  /// Wall-clock seconds since the timer was started.
  int elapsedSeconds(DateTime now) {
    final seconds = now.difference(startedAt).inSeconds;
    return seconds < 0 ? 0 : seconds;
  }

  /// Seconds that would be claimed if the timer were stopped now.
  int workedSeconds(DateTime now) {
    final worked = elapsedSeconds(now) - deductedSeconds;
    return worked < 0 ? 0 : worked;
  }

  /// The gap the user should be asked about, or `null`.
  ///
  /// Anything already answered for is skipped: [reviewedUpTo] moves forward
  /// each time the user replies, so a long day does not produce the same
  /// question every minute.
  IdleReview? pendingReview(DateTime now, IdlePolicy policy) {
    final from = reviewedUpTo == null || reviewedUpTo!.isBefore(lastInteraction)
        ? lastInteraction
        : reviewedUpTo!;
    return reviewIdle(
      now: now,
      lastInteraction: from,
      wasBackgrounded: sawBackground,
      policy: policy,
    );
  }

  RunningSession copyWith({
    String? task,
    DateTime? lastInteraction,
    int? deductedSeconds,
    DateTime? reviewedUpTo,
    bool? sawBackground,
  }) => RunningSession(
    clientId: clientId,
    startedAt: startedAt,
    task: task ?? this.task,
    lastInteraction: lastInteraction ?? this.lastInteraction,
    deductedSeconds: deductedSeconds ?? this.deductedSeconds,
    reviewedUpTo: reviewedUpTo ?? this.reviewedUpTo,
    sawBackground: sawBackground ?? this.sawBackground,
  );

  /// The entry this session becomes when the timer is stopped.
  TimeEntry toEntry(String id, DateTime now) => TimeEntry(
    id: id,
    clientId: clientId,
    startedAt: startedAt,
    workedSeconds: workedSeconds(now),
    idleSeconds: deductedSeconds,
    task: task,
  );
}
