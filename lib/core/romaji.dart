/// Kana -> romaji (Hepburn-style, keyboard/IME spelling), pure Dart.
///
/// Meant for dictionary *readings* (single words, or KANJIDIC reading lists
/// like "アン / やす.い, やす.まる"), not running sentences: は/へ are always
/// "ha"/"he", never the particle readings "wa"/"e".
///
/// Long vowels are spelled the way you'd type them (おう -> "ou", ええ ->
/// "ee"; katakana ー repeats the previous vowel: ラーメン -> "raamen")
/// rather than with macrons, so the romaji maps one-to-one back to the kana.
///
/// Anything that isn't kana (kanji, Latin, digits, spaces, "," "/" "." "-")
/// passes through untouched, so reading-list punctuation survives.
String toRomaji(String input) {
  final chars = _katakanaToHiragana(input).runes.map(String.fromCharCode).toList();
  final units = <_Unit>[];
  var geminate = false;
  var i = 0;

  while (i < chars.length) {
    final c = chars[i];

    if (c == 'っ') {
      geminate = true;
      i++;
      continue;
    }

    if (c == 'ー') {
      final prev = units.isEmpty ? '' : units.last.text;
      if (prev.isNotEmpty && 'aiueo'.contains(prev[prev.length - 1])) {
        units.add(_Unit(prev[prev.length - 1]));
      }
      i++;
      continue;
    }

    final base = _base[c];
    if (base == null) {
      geminate = false;
      units.add(_Unit(c == '・' ? ' ' : c));
      i++;
      continue;
    }

    var text = base;
    var consumed = 1;
    if (i + 1 < chars.length) {
      final combined = _combine(c, base, chars[i + 1]);
      if (combined != null) {
        text = combined;
        consumed = 2;
      }
    }

    if (geminate) {
      text = _doubled(text);
      geminate = false;
    }
    units.add(_Unit(text, fromN: c == 'ん'));
    i += consumed;
  }

  final out = StringBuffer();
  for (var k = 0; k < units.length; k++) {
    out.write(units[k].text);
    // ん before a vowel or y needs an apostrophe so かんい (kan'i) doesn't
    // read as かに (kani) and ほんや (hon'ya) as ほにゃ (honya).
    if (units[k].fromN && k + 1 < units.length) {
      final next = units[k + 1].text;
      if (next.isNotEmpty && 'aiueoy'.contains(next[0])) out.write("'");
    }
  }
  return out.toString();
}

class _Unit {
  final String text;
  final bool fromN;
  const _Unit(this.text, {this.fromN = false});
}

String _katakanaToHiragana(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    // ァ..ヶ -> ぁ..ゖ (ー U+30FC and ・ U+30FB are outside this range).
    if (r >= 0x30A1 && r <= 0x30F6) {
      b.writeCharCode(r - 0x60);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// っ doubles the next consonant (きって -> kitte, いっしょ -> issho), with
/// ch as the Hepburn exception (まっちゃ -> matcha, not "mccha").
String _doubled(String unit) {
  if (unit.startsWith('ch')) return 't$unit';
  if ('aiueon'.contains(unit[0])) return unit;
  return '${unit[0]}$unit';
}

const _smallVowels = {'ぁ': 'a', 'ぃ': 'i', 'ぅ': 'u', 'ぇ': 'e', 'ぉ': 'o'};
const _smallY = {'ゃ': 'a', 'ゅ': 'u', 'ょ': 'o'};

/// Irregular small-vowel combinations the general rule would get wrong
/// (うぃ is "wi", not "i"; くぁ is "kwa", not "ka").
const _irregular = {
  'うぃ': 'wi', 'うぇ': 'we', 'うぉ': 'wo', 'いぇ': 'ye',
  'くぁ': 'kwa', 'くぃ': 'kwi', 'くぇ': 'kwe', 'くぉ': 'kwo',
  'ぐぁ': 'gwa',
};

/// Merge a kana with a following small kana into one syllable
/// (き+ゃ -> kya, て+ぃ -> ti, ふ+ぁ -> fa), or null if [next] doesn't combine.
String? _combine(String c, String base, String next) {
  final y = _smallY[next];
  final v = _smallVowels[next];
  if (y == null && v == null) return null;

  final irregular = _irregular['$c$next'];
  if (irregular != null) return irregular;

  // Need a consonant+vowel base (not a bare vowel, ん, or a small kana).
  if (base.length < 2 || c == 'ん' || _smallY.containsKey(c) || _smallVowels.containsKey(c)) {
    return null;
  }
  final stem = base.substring(0, base.length - 1);
  if (y != null) {
    // し/ち/じ + ゃゅょ drop the y: しゃ = sha, not "shya".
    final palatal = stem == 'sh' || stem == 'ch' || stem == 'j';
    return palatal ? '$stem$y' : '${stem}y$y';
  }
  return '$stem$v';
}

const _base = <String, String>{
  'あ': 'a', 'い': 'i', 'う': 'u', 'え': 'e', 'お': 'o',
  'か': 'ka', 'き': 'ki', 'く': 'ku', 'け': 'ke', 'こ': 'ko',
  'が': 'ga', 'ぎ': 'gi', 'ぐ': 'gu', 'げ': 'ge', 'ご': 'go',
  'さ': 'sa', 'し': 'shi', 'す': 'su', 'せ': 'se', 'そ': 'so',
  'ざ': 'za', 'じ': 'ji', 'ず': 'zu', 'ぜ': 'ze', 'ぞ': 'zo',
  'た': 'ta', 'ち': 'chi', 'つ': 'tsu', 'て': 'te', 'と': 'to',
  'だ': 'da', 'ぢ': 'ji', 'づ': 'zu', 'で': 'de', 'ど': 'do',
  'な': 'na', 'に': 'ni', 'ぬ': 'nu', 'ね': 'ne', 'の': 'no',
  'は': 'ha', 'ひ': 'hi', 'ふ': 'fu', 'へ': 'he', 'ほ': 'ho',
  'ば': 'ba', 'び': 'bi', 'ぶ': 'bu', 'べ': 'be', 'ぼ': 'bo',
  'ぱ': 'pa', 'ぴ': 'pi', 'ぷ': 'pu', 'ぺ': 'pe', 'ぽ': 'po',
  'ま': 'ma', 'み': 'mi', 'む': 'mu', 'め': 'me', 'も': 'mo',
  'や': 'ya', 'ゆ': 'yu', 'よ': 'yo',
  'ら': 'ra', 'り': 'ri', 'る': 'ru', 'れ': 're', 'ろ': 'ro',
  'わ': 'wa', 'ゐ': 'i', 'ゑ': 'e', 'を': 'o', 'ん': 'n',
  'ゔ': 'vu',
  'ぁ': 'a', 'ぃ': 'i', 'ぅ': 'u', 'ぇ': 'e', 'ぉ': 'o',
  'ゃ': 'ya', 'ゅ': 'yu', 'ょ': 'yo', 'ゎ': 'wa',
};
