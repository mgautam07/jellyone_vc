/// Helpers for turning video file names into TMDB search queries.
library;

final _sampleToken = RegExp(
  r'(^|[\s._\-\[\(])sample([\s._\-\]\)]|$)',
  caseSensitive: false,
);

/// True for release "sample" clips, which should not be imported.
/// but not titles that merely contain the letters, e.g. `Samples of Love.mkv`.
bool isSampleFile(String fileName) => _sampleToken.hasMatch(fileName);

final _releaseJunk = RegExp(
  r'(^|\s)(\d{3,4}p|4k|uhd|hdr|sdr|web-?dl|web-?rip|blu-?ray|brrip|bdrip|hdrip|'
  r'dvdrip|hdtv|amzn|nf|x26[45]|h\s?26[45]|hevc|av1|10bit|ddp?\d?|aac\d?|'
  r'complete|multi|esubs?|s\d{1,2}(e\d{1,3})?)(\s|$)',
  caseSensitive: false,
);

/// Strips release noise from a parsed title, e.g.
/// The [year] is only cut when something precedes it, so titles such as
/// `1917` or `2012` survive, and other numbers (`Blade Runner 2049`) are kept.
String cleanTitle(String name, {String? year}) {
  var s = name.replaceAll(RegExp(r'[._]'), ' ');

  if (year != null && year.isNotEmpty) {
    final m = RegExp('[\\s(\\[]$year(?=[\\s)\\]-]|\$)').firstMatch(s);
    if (m != null && s.substring(0, m.start).trim().isNotEmpty) {
      s = s.substring(0, m.start);
    }
  }

  s = s.replaceAll(RegExp(r'[\[\(\{][^\]\)\}]*[\]\)\}]'), ' ');

  final junk = _releaseJunk.firstMatch(s);
  if (junk != null && s.substring(0, junk.start).trim().isNotEmpty) {
    s = s.substring(0, junk.start);
  }

  return s
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[\s\-]+|[\s\-]+$'), '')
      .trim();
}

/// Title from the raw file name, for when the parser finds none. The parser
/// needs a year to locate the title, so `John.Wick.2.1080p.Vegamovies.NL.mkv`
/// parses to no name at all; this gives `John Wick 2`.
String titleFromFileName(String fileName) {
  final dot = fileName.lastIndexOf('.');
  final base = dot > 0 ? fileName.substring(0, dot) : fileName;
  return cleanTitle(base);
}

/// Ordered, de-duplicated search attempts: the parsed name with its year,
/// then the cleaned name with the year, then the cleaned name without it.
List<({String name, String? year})> searchAttempts(String name, String? year) {
  final cleaned = cleanTitle(name, year: year);
  final attempts = <({String name, String? year})>[
    (name: name, year: year),
    if (cleaned.isNotEmpty) (name: cleaned, year: year),
    if (cleaned.isNotEmpty && year != null) (name: cleaned, year: null),
  ];
  final seen = <String>{};
  return [
    for (final a in attempts)
      if (seen.add('${a.name}|${a.year}')) a
  ];
}
