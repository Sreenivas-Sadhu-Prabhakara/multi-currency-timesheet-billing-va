import 'package:flutter_test/flutter_test.dart';
import 'package:vatimesheet/domain/fx.dart';
import 'package:vatimesheet/domain/money.dart';

final DateTime march = DateTime(2026, 3, 14);
final DateTime april = DateTime(2026, 4, 2);

FxRate rate(String text, Currency base, {DateTime? asOf}) => FxRate.parse(
  text,
  base: base,
  quote: Currency.php,
  asOf: asOf ?? march,
  source: 'test',
)!;

void main() {
  group('a rate is stored exactly, not as a double', () {
    test('keeps the digits and the scale the user typed', () {
      final r = rate('56.2345', Currency.usd);
      expect(r.scaled, 562345);
      expect(r.scale, 4);
      expect(r.text, '56.2345');
      expect(r.sentence, '1 USD = 56.2345 PHP');
    });

    test('keeps trailing zeros, because the receipt has them', () {
      expect(rate('56.2500', Currency.usd).scale, 4);
      expect(rate('56.2500', Currency.usd).text, '56.2500');
      expect(rate('56.25', Currency.usd).text, '56.25');
      // Same number either way.
      expect(
        rate('56.2500', Currency.usd).convert(const Money(10000, Currency.usd)),
        rate('56.25', Currency.usd).convert(const Money(10000, Currency.usd)),
      );
    });

    test('refuses what is not a positive decimal', () {
      for (final raw in <String>[
        '',
        '0',
        '-5',
        'abc',
        '1.2.3',
        '1.12345678901',
      ]) {
        expect(
          FxRate.parse(
            raw,
            base: Currency.usd,
            quote: Currency.php,
            asOf: march,
          ),
          isNull,
          reason: raw,
        );
      }
    });
  });

  group('conversion is exact across currency exponents', () {
    test('two decimals to two decimals', () {
      // USD 1,200.00 at 56.25 = PHP 67,500.00
      final php = rate(
        '56.25',
        Currency.usd,
      ).convert(const Money(120000, Currency.usd));
      expect(php.currency, Currency.php);
      expect(php.minor, 6750000);
      expect(php.format(), '₱67,500.00');
    });

    test('zero decimals to two decimals', () {
      // JPY 50,000 (= 50000 minor units, not 5,000,000) at 0.38 = PHP 19,000.00
      final php = rate(
        '0.38',
        Currency.jpy,
      ).convert(const Money(50000, Currency.jpy));
      expect(php.minor, 1900000, reason: 'PHP 19,000.00 in centavos');
      expect(php.format(), '₱19,000.00');
    });

    test('three decimals to two decimals', () {
      // KWD 1.250 at 190.50 = PHP 238.125 -> 238.13 (half up)
      final php = rate(
        '190.50',
        Currency.kwd,
      ).convert(const Money(1250, Currency.kwd));
      expect(php.minor, 23813);
    });

    test('a flat "times 100" would be wrong, and these prove it', () {
      // If the code assumed 100 minor units for JPY, this would come out a
      // hundred times too small.
      final jpy = rate(
        '0.38',
        Currency.jpy,
      ).convert(const Money(1, Currency.jpy));
      expect(jpy.minor, 38, reason: 'one yen is 0.38 pesos = 38 centavos');
    });

    test('rounds half away from zero, once, at the end', () {
      // 1 unit at 0.005 = 0.005 pesos = half a centavo -> 1 centavo.
      expect(
        rate('0.005', Currency.jpy).convert(const Money(1, Currency.jpy)).minor,
        1,
      );
      // 0.004 rounds down.
      expect(
        rate('0.004', Currency.jpy).convert(const Money(1, Currency.jpy)).minor,
        0,
      );
      // Negative amounts round away from zero too.
      expect(
        rate(
          '0.005',
          Currency.jpy,
        ).convert(const Money(-1, Currency.jpy)).minor,
        -1,
      );
    });

    test('is exact for an amount that would overflow a 53-bit integer', () {
      // USD 1,000,000.00 at 56.123456 - the intermediate product is about
      // 5.6e14 before the power-of-ten factors, which is why the arithmetic
      // runs on BigInt.
      final php = rate(
        '56.123456',
        Currency.usd,
      ).convert(const Money(100000000, Currency.usd));
      expect(php.minor, 5612345600);
      expect(php.format(), '₱56,123,456.00');
    });

    test('refuses an amount in the wrong currency', () {
      expect(
        () =>
            rate('56.25', Currency.usd).convert(const Money(100, Currency.eur)),
        throwsArgumentError,
      );
    });

    test('an identity rate leaves the amount alone', () {
      final identity = FxRate.identity(Currency.php, march);
      expect(identity.isIdentity, isTrue);
      expect(identity.convert(const Money(12345, Currency.php)).minor, 12345);
    });

    test('shows the inverse for a human, without using it in the maths', () {
      expect(rate('56.25', Currency.usd).inverseText, '0.017778');
    });
  });

  group('a stored rate reproduces the same pesos forever', () {
    test('survives a JSON round trip to the digit', () {
      final original = rate('56.234567', Currency.usd);
      final restored = FxRate.fromJson(original.toJson())!;
      expect(restored, original);
      expect(
        restored.convert(const Money(123456, Currency.usd)),
        original.convert(const Money(123456, Currency.usd)),
      );
    });

    test('a damaged rate reads as null rather than as some other rate', () {
      expect(FxRate.fromJson(null), isNull);
      expect(FxRate.fromJson({'scaled': 0, 'scale': 2}), isNull);
      expect(
        FxRate.fromJson({
          'base': 'ZZZ',
          'quote': 'PHP',
          'scaled': 100,
          'scale': 2,
          'asOf': march.toIso8601String(),
        }),
        isNull,
      );
    });
  });

  group('the rate book', () {
    final book = FxBook([
      rate('56.00', Currency.usd, asOf: DateTime(2026, 1, 10)),
      rate('57.10', Currency.usd, asOf: DateTime(2026, 3, 20)),
      rate('61.40', Currency.eur, asOf: DateTime(2026, 2, 1)),
    ]);

    test('offers the newest rate for a pair', () {
      expect(book.latestFor(Currency.usd)!.text, '57.10');
      expect(book.latestFor(Currency.gbp), isNull);
      expect(book.latestFor(Currency.php), isNull, reason: 'pesos to pesos');
    });

    test('offers the rate that was current on a date', () {
      expect(book.asOfFor(Currency.usd, DateTime(2026, 2, 1))!.text, '56.00');
      expect(book.asOfFor(Currency.usd, DateTime(2026, 4, 1))!.text, '57.10');
      // Nothing that early: falls back to the newest, and the line records
      // which rate it used either way.
      expect(book.asOfFor(Currency.usd, DateTime(2025, 1, 1))!.text, '57.10');
    });

    test('one rate per pair per day: a correction replaces it', () {
      final corrected = book.with_(
        rate('57.25', Currency.usd, asOf: DateTime(2026, 3, 20)),
      );
      expect(
        corrected.rates.where((r) => r.base == Currency.usd).length,
        2,
        reason: 'the 10 Jan rate stays, the 20 Mar one is replaced',
      );
      expect(corrected.latestFor(Currency.usd)!.text, '57.25');
    });

    test('a rate can be forgotten', () {
      final r = rate('61.40', Currency.eur, asOf: DateTime(2026, 2, 1));
      expect(book.without(r).latestFor(Currency.eur), isNull);
    });

    test('survives a round trip', () {
      expect(FxBook.fromJson(book.toJson()).rates.length, 3);
      expect(FxBook.fromJson(null).rates, isEmpty);
    });
  });

  group('mixed-currency totals', () {
    test('each amount converts at its own rate, then they add', () {
      final total = FxBook.totalIn(Currency.php, [
        (const Money(120000, Currency.usd), rate('56.25', Currency.usd)),
        (const Money(50000, Currency.jpy), rate('0.38', Currency.jpy)),
        (const Money(25000, Currency.php), null),
      ]);
      // 67,500.00 + 19,000.00 + 250.00
      expect(total.minor, 6750000 + 1900000 + 25000);
      expect(total.format(), '₱86,750.00');
    });

    test(
      'a foreign amount with no rate stops the total instead of being skipped',
      () {
        expect(
          () => FxBook.totalIn(Currency.php, [
            (const Money(120000, Currency.usd), null),
          ]),
          throwsArgumentError,
        );
      },
    );

    test('an empty list totals zero in the target currency', () {
      final total = FxBook.totalIn(Currency.php, const []);
      expect(total, const Money(0, Currency.php));
    });

    test('two currencies are never added as raw minor units', () {
      // The bug this guards: USD 1,200.00 and JPY 50,000 both look like
      // "120000" and "50000" as integers. Converted properly they are worth
      // nothing like each other.
      final usd = rate(
        '56.25',
        Currency.usd,
      ).convert(const Money(120000, Currency.usd));
      final jpy = rate(
        '0.38',
        Currency.jpy,
      ).convert(const Money(50000, Currency.jpy));
      expect(usd.minor, isNot(jpy.minor));
      expect(usd.minor + jpy.minor, 8650000);
    });
  });
}
