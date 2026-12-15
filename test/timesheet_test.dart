import 'package:flutter_test/flutter_test.dart';
import 'package:vatimesheet/domain/timesheet.dart';

void main() {
  group('rounding to the billing increment', () {
    test('nearest, a table of real sessions', () {
      const cases = <(int, BillingIncrement, int)>[
        // 68 minutes, the awkward one.
        (68 * 60, BillingIncrement.perSecond, 68 * 60),
        (68 * 60, BillingIncrement.perMinute, 68 * 60),
        (68 * 60, BillingIncrement.perSixMinutes, 66 * 60),
        (68 * 60, BillingIncrement.perQuarterHour, 75 * 60),
        (68 * 60, BillingIncrement.perHalfHour, 60 * 60),
        (68 * 60, BillingIncrement.perHour, 60 * 60),
        // Exactly on a boundary stays put.
        (3600, BillingIncrement.perQuarterHour, 3600),
        (900, BillingIncrement.perQuarterHour, 900),
        // Exactly half an increment goes up.
        (450, BillingIncrement.perQuarterHour, 900),
        (449, BillingIncrement.perQuarterHour, 0),
        // Half a minute goes up to a minute.
        (30, BillingIncrement.perMinute, 60),
        (29, BillingIncrement.perMinute, 0),
      ];
      for (final (worked, increment, expected) in cases) {
        expect(
          roundToIncrement(worked, increment, IncrementRounding.nearest),
          expected,
          reason: '$worked s at ${increment.label}',
        );
      }
    });

    test('always up bills the whole increment for any part of it', () {
      expect(
        roundToIncrement(
          1,
          BillingIncrement.perQuarterHour,
          IncrementRounding.up,
        ),
        900,
      );
      expect(
        roundToIncrement(
          901,
          BillingIncrement.perQuarterHour,
          IncrementRounding.up,
        ),
        1800,
      );
      expect(
        roundToIncrement(
          900,
          BillingIncrement.perQuarterHour,
          IncrementRounding.up,
        ),
        900,
        reason: 'exactly on the boundary is not pushed to the next block',
      );
    });

    test('always down drops any part of an increment', () {
      expect(
        roundToIncrement(
          899,
          BillingIncrement.perQuarterHour,
          IncrementRounding.down,
        ),
        0,
      );
      expect(
        roundToIncrement(
          1799,
          BillingIncrement.perQuarterHour,
          IncrementRounding.down,
        ),
        900,
      );
    });

    test('nothing worked bills nothing, under every rule', () {
      for (final mode in IncrementRounding.values) {
        for (final inc in BillingIncrement.values) {
          expect(roundToIncrement(0, inc, mode), 0);
          expect(roundToIncrement(-5, inc, mode), 0);
        }
      }
    });

    test('rounding is never negative and never loses a whole increment', () {
      for (var worked = 1; worked <= 2000; worked += 7) {
        for (final mode in IncrementRounding.values) {
          final out = roundToIncrement(
            worked,
            BillingIncrement.perQuarterHour,
            mode,
          );
          expect(out, greaterThanOrEqualTo(0));
          expect(out % 900, 0);
          expect((out - worked).abs(), lessThanOrEqualTo(900));
        }
      }
    });
  });

  group('writing durations', () {
    test('as hours and minutes', () {
      expect(formatDuration(0), '0s');
      expect(formatDuration(45), '45s');
      expect(formatDuration(60), '1m');
      expect(formatDuration(90), '1m 30s');
      expect(formatDuration(3600), '1h 0m');
      expect(formatDuration(27120), '7h 32m');
      expect(formatDuration(-60), '-1m');
    });

    test('as decimal hours, which is what an invoice line shows', () {
      expect(formatHoursDecimal(0), '0.00');
      expect(formatHoursDecimal(3600), '1.00');
      expect(formatHoursDecimal(900), '0.25');
      expect(formatHoursDecimal(360), '0.10');
      expect(formatHoursDecimal(27120), '7.53');
    });
  });

  group('the idle rule', () {
    final start = DateTime(2026, 3, 14, 9);
    const policy = IdlePolicy(thresholdSeconds: 600);

    test('says nothing before the threshold', () {
      expect(
        reviewIdle(
          now: start.add(const Duration(minutes: 9)),
          lastInteraction: start,
          wasBackgrounded: false,
          policy: policy,
        ),
        isNull,
      );
    });

    test('asks once the threshold is passed', () {
      final review = reviewIdle(
        now: start.add(const Duration(minutes: 12)),
        lastInteraction: start,
        wasBackgrounded: false,
        policy: policy,
      );
      expect(review, isNotNull);
      expect(review!.idleSeconds, 12 * 60);
      expect(review.reason, 'No typing or tapping in this app');
      expect(review.question, contains('12m'));
      expect(
        review.question,
        startsWith('Were you working'),
        reason: 'it asks; it never decides',
      );
    });

    test('says when the system had the app in the background', () {
      final review = reviewIdle(
        now: start.add(const Duration(minutes: 30)),
        lastInteraction: start,
        wasBackgrounded: true,
        policy: policy,
      );
      expect(review!.reason, 'This app was in the background');
    });

    test('says nothing at all when the rule is turned off', () {
      expect(
        reviewIdle(
          now: start.add(const Duration(hours: 3)),
          lastInteraction: start,
          wasBackgrounded: true,
          policy: const IdlePolicy(enabled: false),
        ),
        isNull,
      );
    });

    test('a damaged policy reads back with a sane threshold', () {
      expect(IdlePolicy.fromJson(null).thresholdSeconds, 600);
      expect(
        IdlePolicy.fromJson({'thresholdSeconds': 5}).thresholdSeconds,
        600,
        reason: 'a five-second threshold would ask constantly',
      );
      expect(
        IdlePolicy.fromJson(
          const IdlePolicy(thresholdSeconds: 900).toJson(),
        ).thresholdSeconds,
        900,
      );
    });
  });

  group('a running session', () {
    final start = DateTime(2026, 3, 14, 9);
    const policy = IdlePolicy(thresholdSeconds: 600);

    RunningSession session({int deducted = 0, DateTime? lastInteraction}) =>
        RunningSession(
          clientId: 'c1',
          startedAt: start,
          lastInteraction: lastInteraction ?? start,
          task: 'Inbox triage',
          deductedSeconds: deducted,
        );

    test('counts wall clock, less what the user took off', () {
      final now = start.add(const Duration(hours: 2));
      expect(session().elapsedSeconds(now), 7200);
      expect(session().workedSeconds(now), 7200);
      expect(session(deducted: 1800).workedSeconds(now), 5400);
    });

    test('never goes negative if the clock moves backwards', () {
      expect(
        session().workedSeconds(start.subtract(const Duration(hours: 1))),
        0,
      );
      expect(session(deducted: 99999).workedSeconds(start), 0);
    });

    test('asks about a gap only once', () {
      final now = start.add(const Duration(minutes: 20));
      final first = session().pendingReview(now, policy);
      expect(first, isNotNull);

      // The user answered at `now`; the same gap is not queried again.
      final answered = session().copyWith(reviewedUpTo: now);
      expect(answered.pendingReview(now, policy), isNull);
      expect(
        answered.pendingReview(now.add(const Duration(minutes: 20)), policy),
        isNotNull,
        reason: 'a new quiet stretch is a new question',
      );
    });

    test('becomes a time entry that keeps the deduction visible', () {
      final now = start.add(const Duration(hours: 3));
      final entry = session(deducted: 1800).toEntry('t1', now);
      expect(entry.workedSeconds, 9000);
      expect(entry.idleSeconds, 1800);
      expect(entry.elapsedSeconds, 10800, reason: 'what was on the clock');
      expect(entry.task, 'Inbox triage');
      expect(entry.isBilled, isFalse);
      expect(entry.endedAt, now);
    });
  });

  group('a time entry', () {
    test('survives a round trip', () {
      final entry = TimeEntry(
        id: 't1',
        clientId: 'c1',
        startedAt: DateTime(2026, 3, 14, 9),
        workedSeconds: 3600,
        idleSeconds: 300,
        task: 'Research, with a comma',
        invoiceId: 'i1',
      );
      final back = TimeEntry.fromJson(entry.toJson())!;
      expect(back.id, entry.id);
      expect(back.workedSeconds, 3600);
      expect(back.idleSeconds, 300);
      expect(back.task, entry.task);
      expect(back.invoiceId, 'i1');
    });

    test('a damaged entry reads as null rather than as zero hours', () {
      expect(TimeEntry.fromJson(null), isNull);
      expect(TimeEntry.fromJson({'id': 't1'}), isNull);
      expect(
        TimeEntry.fromJson({
          'id': 't1',
          'clientId': 'c1',
          'startedAt': '2026-03-14T09:00:00.000',
          'worked': -5,
        }),
        isNull,
      );
    });
  });
}
