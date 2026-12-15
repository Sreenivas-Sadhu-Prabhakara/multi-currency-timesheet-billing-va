import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `lib/domain/` is the whole of the business logic - the money, the rates,
/// the rounding, the income log - and it must stay runnable without a device,
/// so this test fails the build if a Flutter import ever creeps into it.
///
/// The second test is the promise the README makes: this app opens no sockets.
/// It is cheap to state and expensive to discover is false.
void main() {
  final domain = Directory('lib/domain');

  List<File> dartFiles(Directory dir) => dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  test('the domain directory exists and holds the rules', () {
    expect(domain.existsSync(), isTrue);
    expect(dartFiles(domain).length, greaterThanOrEqualTo(7));
  });

  test('no file in lib/domain imports Flutter or anything platform-bound', () {
    const banned = <String>[
      'package:flutter/',
      'package:flutter_test/',
      'dart:ui',
      'dart:io',
      'package:shared_preferences/',
    ];

    final offences = <String>[];
    for (final file in dartFiles(domain)) {
      for (final line in file.readAsStringSync().split('\n')) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('import ') && !trimmed.startsWith('export ')) {
          continue;
        }
        for (final needle in banned) {
          if (trimmed.contains(needle)) offences.add('${file.path}: $trimmed');
        }
      }
    }

    expect(offences, isEmpty);
  });

  test('no file anywhere in lib makes a network call', () {
    const banned = <String>[
      'package:http/',
      'dart:html',
      'HttpClient',
      'Socket.connect',
      'WebSocket',
      'http://',
      'https://',
    ];

    final offences = <String>[];
    for (final file in dartFiles(Directory('lib'))) {
      final source = file.readAsStringSync();
      for (final needle in banned) {
        if (source.contains(needle)) offences.add('${file.path}: $needle');
      }
    }

    expect(
      offences,
      isEmpty,
      reason: 'the app fetches nothing, including exchange rates',
    );
  });

  test('no currency amount is held in a double', () {
    // A `double` near a money field is the one mistake this app cannot
    // tolerate, and it is easy to introduce by accident in a getter.
    final offences = <String>[];
    for (final file in dartFiles(domain)) {
      for (final line in file.readAsStringSync().split('\n')) {
        if (!RegExp(r'\bdouble\b').hasMatch(line)) continue;
        if (line.trimLeft().startsWith('///')) continue;
        offences.add('${file.path}: ${line.trim()}');
      }
    }
    expect(offences, isEmpty);
  });

  test('every character the UI shows is in the bundled font', () {
    // Flutter's web engine silently downloads a fallback font from
    // fonts.gstatic.com for any glyph the bundled Roboto cannot draw. One
    // stray arrow is enough to turn an app that promises no network calls
    // into one that makes them, so the allowed set is pinned here. Adding a
    // character means checking Roboto covers it first.
    //
    // Measured in a real browser, not assumed: the em dash, the middle dot and
    // the curly apostrophe all triggered a download even though the font file
    // declares them, so the set below is what was proved silent. Only the
    // currency signs and the no-break space between a code and its amount are
    // allowed; everything else is written in ASCII.
    const allowed = <int>{
      0x00a0, // no-break space
      0x00a3, 0x00a5, 0x20ac, 0x20a9, 0x20ab, 0x20b1, 0x20b9, // currency signs
    };

    final offences = <String>[];
    for (final file in dartFiles(Directory('lib'))) {
      final source = file.readAsStringSync();
      for (final rune in source.runes) {
        if (rune < 0x80 || allowed.contains(rune)) continue;
        offences.add(
          '${file.path}: U+${rune.toRadixString(16).toUpperCase().padLeft(4, '0')}',
        );
      }
      for (final m in RegExp(r'\\u([0-9a-fA-F]{4})').allMatches(source)) {
        final rune = int.parse(m.group(1)!, radix: 16);
        if (rune < 0x80 || allowed.contains(rune)) continue;
        offences.add('${file.path}: escaped U+${m.group(1)!.toUpperCase()}');
      }
    }
    expect(offences.toSet(), isEmpty);
  });

  test('the bundled font is declared, so no font is ever downloaded', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('family: Roboto'));
    expect(pubspec, contains('fonts/Roboto-Regular.ttf'));
    expect(File('fonts/Roboto-Regular.ttf').existsSync(), isTrue);
    expect(
      File('fonts/Roboto_LICENSE.txt').existsSync(),
      isTrue,
      reason: 'a bundled font ships with its licence',
    );
  });

  test('only one runtime dependency, as the README says', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final deps = pubspec
        .split('dev_dependencies:')
        .first
        .split('dependencies:')
        .last;
    expect(deps, contains('shared_preferences'));
    for (final package in <String>['http', 'dio', 'provider', 'intl', 'pdf']) {
      expect(
        deps,
        isNot(contains('\n  $package:')),
        reason: '$package was added without a line in the README',
      );
    }
  });
}
