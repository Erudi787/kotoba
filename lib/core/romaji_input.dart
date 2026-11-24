// Romaji typed on an English keyboard -> hiragana, so the Dictionary can be
// searched with "taberu" instead of switching to a Japanese keyboard. The
// opposite direction (kana -> romaji, for display) is romaji.dart.
//
// Accepts the common spellings people actually type: Hepburn (shi, chi, tsu,
// fu, ji) and kunrei/IME style (si, ti, tu, hu, zi), doubled consonants for the
// small tsu (gakkou, matcha / mattya), "n" before a consonant or at the end,
// "nn" and "n'" for ん.

const _syllables = <String, String>{
  'a': 'あ', 'i': 'い', 'u': 'う', 'e': 'え', 'o': 'お',
  'ka': 'か', 'ki': 'き', 'ku': 'く', 'ke': 'け', 'ko': 'こ',
  'kya': 'きゃ', 'kyu': 'きゅ', 'kyo': 'きょ',
  'ga': 'が', 'gi': 'ぎ', 'gu': 'ぐ', 'ge': 'げ', 'go': 'ご',
  'gya': 'ぎゃ', 'gyu': 'ぎゅ', 'gyo': 'ぎょ',
  'sa': 'さ', 'shi': 'し', 'si': 'し', 'su': 'す', 'se': 'せ', 'so': 'そ',
  'sha': 'しゃ', 'shu': 'しゅ', 'sho': 'しょ', 'she': 'しぇ',
  'sya': 'しゃ', 'syu': 'しゅ', 'syo': 'しょ',
  'za': 'ざ', 'ji': 'じ', 'zi': 'じ', 'zu': 'ず', 'ze': 'ぜ', 'zo': 'ぞ',
  'ja': 'じゃ', 'ju': 'じゅ', 'jo': 'じょ', 'je': 'じぇ',
  'jya': 'じゃ', 'jyu': 'じゅ', 'jyo': 'じょ',
  'zya': 'じゃ', 'zyu': 'じゅ', 'zyo': 'じょ',
  'ta': 'た', 'chi': 'ち', 'ti': 'ち', 'tsu': 'つ', 'tu': 'つ', 'te': 'て', 'to': 'と',
  'cha': 'ちゃ', 'chu': 'ちゅ', 'cho': 'ちょ', 'che': 'ちぇ',
  'tya': 'ちゃ', 'tyu': 'ちゅ', 'tyo': 'ちょ',
  'da': 'だ', 'di': 'ぢ', 'du': 'づ', 'de': 'で', 'do': 'ど',
  'na': 'な', 'ni': 'に', 'nu': 'ぬ', 'ne': 'ね', 'no': 'の',
  'nya': 'にゃ', 'nyu': 'にゅ', 'nyo': 'にょ',
  'ha': 'は', 'hi': 'ひ', 'fu': 'ふ', 'hu': 'ふ', 'he': 'へ', 'ho': 'ほ',
  'hya': 'ひゃ', 'hyu': 'ひゅ', 'hyo': 'ひょ',
  'fa': 'ふぁ', 'fi': 'ふぃ', 'fe': 'ふぇ', 'fo': 'ふぉ',
  'ba': 'ば', 'bi': 'び', 'bu': 'ぶ', 'be': 'べ', 'bo': 'ぼ',
  'bya': 'びゃ', 'byu': 'びゅ', 'byo': 'びょ',
  'pa': 'ぱ', 'pi': 'ぴ', 'pu': 'ぷ', 'pe': 'ぺ', 'po': 'ぽ',
  'pya': 'ぴゃ', 'pyu': 'ぴゅ', 'pyo': 'ぴょ',
  'ma': 'ま', 'mi': 'み', 'mu': 'む', 'me': 'め', 'mo': 'も',
  'mya': 'みゃ', 'myu': 'みゅ', 'myo': 'みょ',
  'ya': 'や', 'yu': 'ゆ', 'yo': 'よ',
  'ra': 'ら', 'ri': 'り', 'ru': 'る', 're': 'れ', 'ro': 'ろ',
  'rya': 'りゃ', 'ryu': 'りゅ', 'ryo': 'りょ',
  'wa': 'わ', 'wo': 'を',
};

/// Consonants that, doubled, mean a small っ ("kk" in gakkou).
const _doublable = 'bdfgjkmprstwz';

/// Converts [input] to hiragana, or null if it isn't entirely valid romaji
/// ("eat" is not: the trailing "t" has no vowel). Null is the normal answer for
/// English words, which is exactly how the search tells the two apart.
String? kanaFromRomaji(String input) {
  final s = input.trim().toLowerCase();
  if (s.isEmpty || !RegExp(r"^[a-z']+$").hasMatch(s)) return null;

  final out = StringBuffer();
  var i = 0;
  while (i < s.length) {
    final c = s[i];

    if (c == "'") return null; // only meaningful right after an n (below)

    if (c == 'n') {
      final next = i + 1 < s.length ? s[i + 1] : '';
      if (next == "'") {
        out.write('ん');
        i += 2;
        continue;
      }
      // "nn" is one ん when a consonant or the end follows (sennsei, honn), but
      // in konnichiwa the second n starts "ni", so only the first is ん.
      if (next == 'n') {
        final after = i + 2 < s.length ? s[i + 2] : '';
        final startsSyllable = after.isNotEmpty && 'aiueoy'.contains(after);
        out.write('ん');
        i += startsSyllable ? 1 : 2;
        continue;
      }
      // ん at the end or before a consonant. (Before a vowel or y it's the
      // start of na/ni/nya..., handled below.)
      if (next.isEmpty || !'aiueoy'.contains(next)) {
        out.write('ん');
        i++;
        continue;
      }
    }

    // っ: a doubled consonant (gakkou), or the t of "tch" (matcha).
    if ((i + 1 < s.length && c == s[i + 1] && _doublable.contains(c)) || s.startsWith('tch', i)) {
      out.write('っ');
      i++;
      continue;
    }

    String? kana;
    var length = 0;
    for (final l in const [3, 2, 1]) {
      if (i + l > s.length) continue;
      final k = _syllables[s.substring(i, i + l)];
      if (k != null) {
        kana = k;
        length = l;
        break;
      }
    }
    if (kana == null) return null;
    out.write(kana);
    i += length;
  }
  return out.toString();
}
