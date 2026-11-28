import 'package:flutter_test/flutter_test.dart';
import 'package:jellyone/utils/media_names.dart';

void main() {
  group('isSampleFile', () {
    for (final name in [
      '(Sample) Heads of State.mkv',
      'Heads.of.State.2025.1080p.WEB-DL-sample.mkv',
      'Dune.Part.Two.2024.SAMPLE.mkv',
      'sample.mkv',
      'Movie [sample].mp4',
    ]) {
      test('skips $name', () => expect(isSampleFile(name), isTrue));
    }

    for (final name in [
      'Samples of Love 2020.mkv',
      'Sampler.2019.mkv',
      'The.Amateur.2025.1080p.WEBRip.mkv',
      'Kaleidoscope S00E01.mkv',
    ]) {
      test('keeps $name', () => expect(isSampleFile(name), isFalse));
    }
  });

  group('cleanTitle', () {
    final cases = {
      ('Heads of State (2025) D', '2025'): 'Heads of State',
      ('The Amateur 2025 1080p WEBRip D', '2025'): 'The Amateur',
      ('(Sample) Heads of State', '2025'): 'Heads of State',
      ('Young Sherlock 2026', '2026'): 'Young Sherlock',
      ('Blade Runner 2049', '2017'): 'Blade Runner 2049',
      ('1917', '2019'): '1917',
      ('2012', '2012'): '2012',
      ("Charlotte's Web", '2006'): "Charlotte's Web",
      ('Plan B', null): 'Plan B',
      ('Dune Part Two', '2024'): 'Dune Part Two',
      ('Gen.V.S02.1080p.x265-ELiTE', null): 'Gen V S02',
    };
    cases.forEach((input, expected) {
      test('"${input.$1}" -> "$expected"',
          () => expect(cleanTitle(input.$1, year: input.$2), expected));
    });
  });

  test('searchAttempts falls back to cleaned name, then no year', () {
    expect(searchAttempts('Heads of State (2025) D', '2025'), [
      (name: 'Heads of State (2025) D', year: '2025'),
      (name: 'Heads of State', year: '2025'),
      (name: 'Heads of State', year: null),
    ]);
  });

  test('searchAttempts drops duplicates for already-clean names', () {
    expect(searchAttempts('Dune Part Two', '2024'), [
      (name: 'Dune Part Two', year: '2024'),
      (name: 'Dune Part Two', year: null),
    ]);
  });
}
