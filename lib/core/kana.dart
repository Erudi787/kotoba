// Hiragana <-> katakana, pure Dart. Both leave everything that isn't kana
// (kanji, Latin, digits, spaces, and reading-list punctuation like "," "/"
// "." "-") untouched, and keep the prolonged sound mark ー as is.

/// Katakana -> hiragana: ニチ -> にち. ァ..ヶ (U+30A1..U+30F6) shift down by
/// 0x60; ー (U+30FC) and ・ (U+30FB) sit outside that range.
String toHiragana(String s) => _shift(s, 0x30A1, 0x30F6, -0x60);

/// Hiragana -> katakana: ひ -> ヒ. ぁ..ゖ (U+3041..U+3096) shift up by 0x60.
String toKatakana(String s) => _shift(s, 0x3041, 0x3096, 0x60);

String _shift(String s, int from, int to, int delta) {
  final b = StringBuffer();
  for (final r in s.runes) {
    b.writeCharCode(r >= from && r <= to ? r + delta : r);
  }
  return b.toString();
}
