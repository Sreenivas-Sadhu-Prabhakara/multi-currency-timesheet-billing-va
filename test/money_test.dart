import 'package:flutter_test/flutter_test.dart';
import 'package:vatimesheet/domain/money.dart';

/// Currency arithmetic is the whole risk in this app, so these tests pin down
/// the three things that go wrong in multi-currency tools: assuming every
/// currency has two decimals, adding two currencies together, and rounding
/// with a `double`.
void main() {
  group('ISO 4217 exponents', () {
    test('are not all two', () {
      expect(Currency.php.exponent, 2);
      expect(Currency.usd.exponent, 2);
      expect(Currency.jpy.exponent, 0, reason: 'yen has no minor unit');
      expect(Currency.krw.exponent, 0);
      expect(Currency.vnd.exponent, 0);
      expect(Currency.kwd.exponent, 3, reason: '1000 fils to the dinar');
      expect(Currency.bhd.exponent, 3);
      expect(Currency.omr.exponent, 3);
    });

    test('decide how many minor units are in one major unit', () {
      expect(Currency.php.minorPerMajor, 100);
      expect(Currency.jpy.minorPerMajor, 1);
      expect(Currency.kwd.minorPerMajor, 1000);
    });

    test('decide how an amount is written', () {
      // The same integer means a completely different amount per currency.
      expect(const Money(50000, Currency.php).format(), '₱500.00');
      expect(const Money(50000, Currency.jpy).format(), '¥50,000');
      expect(const Money(50000, Currency.kwd).format(), 'KWD 50.000');
    });

    test('decide how many decimals an input may have', () {
      expect(parseMinor('1.25', Currency.usd), 125);
      expect(parseMinor('1.250', Currency.kwd), 1250);
      expect(parseMinor('1.2', Currency.kwd), 1200);
      // Yen has no fractions at all, and a typo is rejected, not rounded.
      expect(parseMinor('50000', Currency.jpy), 50000);
      expect(parseMinor('50000.5', Currency.jpy), isNull);
      expect(parseMinor('1.555', Currency.usd), isNull);
    });
  });

  group('formatting', () {
    test('groups digits the western way by default', () {
      expect(const Money(123456789, Currency.php).format(), '₱1,234,567.89');
      expect(const Money(100, Currency.usd).format(), r'$1.00');
    });

    test('groups Indian rupees the Indian way', () {
      expect(const Money(123456789, Currency.inr).format(), '₹12,34,567.89');
    });

    test('keeps the minus sign in front of the symbol', () {
      expect(const Money(-5000, Currency.php).format(), '-₱50.00');
    });

    test('writes a plain decimal for a spreadsheet', () {
      expect(const Money(123456, Currency.usd).plain, '1234.56');
      expect(const Money(50000, Currency.jpy).plain, '50000');
      expect(const Money(1250, Currency.kwd).plain, '1.250');
      expect(const Money(-25, Currency.php).plain, '-0.25');
    });

    test('names the currency when amounts sit side by side', () {
      expect(const Money(120000, Currency.usd).withCode, r'USD 1,200.00');
    });
  });

  group('parsing', () {
    test('accepts the shapes a person types', () {
      for (final raw in <String>[
        '1200',
        '1,200',
        r'$1200',
        r'$1,200.00',
        'USD 1200',
        ' 1200 ',
        '1 200',
      ]) {
        expect(
          parseMinor(raw, Currency.usd),
          120000,
          reason: 'could not read "$raw"',
        );
      }
    });

    test('rejects what is not a number', () {
      for (final raw in <String>['', 'abc', '1.2.3', '12-00', '--5', '.5']) {
        expect(parseMinor(raw, Currency.usd), isNull, reason: raw);
      }
    });

    test('reads a negative amount', () {
      expect(parseMinor('-12.50', Currency.usd), -1250);
    });

    test('refuses an absurd amount rather than overflowing', () {
      expect(parseMinor('9999999999999', Currency.usd), isNull);
      expect(parseMinor('1000000000', Currency.usd), 100000000000);
    });
  });

  group('addition', () {
    test('adds within one currency', () {
      const a = Money(1000, Currency.usd);
      const b = Money(2550, Currency.usd);
      expect((a + b).minor, 3550);
      expect((b - a).minor, 1550);
      expect(a < b, isTrue);
      expect(b > a, isTrue);
      expect(a <= a, isTrue);
    });

    test('refuses to add two currencies, which is the point', () {
      const usd = Money(1000, Currency.usd);
      const php = Money(1000, Currency.php);
      expect(() => usd + php, throwsArgumentError);
      expect(() => usd - php, throwsArgumentError);
      expect(() => usd < php, throwsArgumentError);
      expect(() => usd.compareTo(php), throwsArgumentError);
    });

    test('sumMoney adds a list of one currency and rejects a mixed one', () {
      expect(
        sumMoney(const [
          Money(100, Currency.usd),
          Money(250, Currency.usd),
          Money(1, Currency.usd),
        ]),
        const Money(351, Currency.usd),
      );
      expect(
        () =>
            sumMoney(const [Money(100, Currency.usd), Money(1, Currency.jpy)]),
        throwsArgumentError,
      );
      expect(() => sumMoney(const <Money>[]), throwsArgumentError);
    });

    test('a long column of centavos does not drift', () {
      // The case floating point gets wrong: 0.1 + 0.2 != 0.3 in binary.
      var total = const Money(0, Currency.php);
      for (var i = 0; i < 10000; i++) {
        total += const Money(10, Currency.php); // ten centavos
      }
      expect(total.minor, 100000);
      expect(total.format(), '₱1,000.00');
    });
  });

  group('divRoundHalfUp', () {
    test('rounds half away from zero', () {
      expect(divRoundHalfUp(BigInt.from(5), BigInt.from(2)), 3);
      expect(divRoundHalfUp(BigInt.from(4), BigInt.from(2)), 2);
      expect(divRoundHalfUp(BigInt.from(3), BigInt.from(2)), 2);
      expect(divRoundHalfUp(BigInt.from(1), BigInt.from(2)), 1);
      expect(divRoundHalfUp(BigInt.from(1), BigInt.from(3)), 0);
      expect(divRoundHalfUp(BigInt.from(-5), BigInt.from(2)), -3);
      expect(divRoundHalfUp(BigInt.from(5), BigInt.from(-2)), -3);
      expect(divRoundHalfUp(BigInt.from(-5), BigInt.from(-2)), 3);
    });

    test('is exact past the range a double can represent', () {
      // 2^53 + 1 doubled: a double would lose the last digit.
      final big = BigInt.parse('18014398509481986');
      expect(divRoundHalfUp(big, BigInt.one), 18014398509481986);
    });

    test('refuses to divide by zero', () {
      expect(
        () => divRoundHalfUp(BigInt.one, BigInt.zero),
        throwsArgumentError,
      );
    });
  });

  group('round trip', () {
    test('an amount survives being stored and read back', () {
      for (final amount in const [
        Money(123456, Currency.usd),
        Money(50000, Currency.jpy),
        Money(1250, Currency.kwd),
        Money(-99, Currency.php),
      ]) {
        expect(Money.fromJson(amount.toJson()), amount);
      }
    });

    test('a damaged amount reads as zero in the fallback currency', () {
      expect(Money.fromJson(null), const Money(0, Currency.php));
      expect(
        Money.fromJson({'minor': 'oops', 'ccy': 'ZZZ'}, fallback: Currency.usd),
        const Money(0, Currency.usd),
      );
    });

    test('an unknown currency code throws rather than being guessed', () {
      expect(() => Currency.fromCode('ZZZ'), throwsArgumentError);
      expect(Currency.fromCode('KWD'), Currency.kwd);
    });
  });
}
