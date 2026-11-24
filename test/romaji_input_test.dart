import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/core/romaji.dart';
import 'package:kotoba/core/romaji_input.dart';

void main() {
  void expectKana(Map<String, String> cases) {
    cases.forEach((romaji, kana) {
      expect(kanaFromRomaji(romaji), kana, reason: romaji);
    });
  }

  test('plain syllables', () {
    expectKana({
      'taberu': 'たべる',
      'nomu': 'のむ',
      'ame': 'あめ',
      'sakura': 'さくら',
      'tsunami': 'つなみ',
      'a': 'あ',
    });
  });

  test('Hepburn and kunrei/IME spellings both work', () {
    expectKana({
      'shi': 'し', 'si': 'し',
      'chi': 'ち', 'ti': 'ち',
      'tsu': 'つ', 'tu': 'つ',
      'fu': 'ふ', 'hu': 'ふ',
      'ji': 'じ', 'zi': 'じ',
      'sha': 'しゃ', 'sya': 'しゃ',
      'cha': 'ちゃ', 'tya': 'ちゃ',
      'ja': 'じゃ', 'jya': 'じゃ',
    });
  });

  test('small ya/yu/yo combinations', () {
    expectKana({
      'kyoto': 'きょと',
      'ryokou': 'りょこう',
      'shashin': 'しゃしん',
      'byouin': 'びょういん',
      'gyuunyuu': 'ぎゅうにゅう',
    });
  });

  test('doubled consonants become the small tsu, including tch', () {
    expectKana({
      'gakkou': 'がっこう',
      'kitte': 'きって',
      'zasshi': 'ざっし',
      'matcha': 'まっちゃ',
      'mattya': 'まっちゃ',
      'issho': 'いっしょ',
    });
  });

  test('n: at the end, before a consonant, nn, and n-apostrophe', () {
    expectKana({
      'hon': 'ほん',
      'shinbun': 'しんぶん',
      'ichiban': 'いちばん',
      'konnichiwa': 'こんにちわ',
      "kan'i": 'かんい',
      'kani': 'かに',
      'nyuusu': 'にゅうす',
      'nana': 'なな',
      'sennsei': 'せんせい',
    });
  });

  test('case and surrounding space do not matter', () {
    expectKana({'TABERU': 'たべる', '  Taberu ': 'たべる'});
  });

  test('anything that is not entirely romaji is null, so English words fall through', () {
    for (final english in ['eat', 'cat', 'school', 'umbrella', 'beautiful', 'the', 'xyz', 'zzzzqqqqxx']) {
      expect(kanaFromRomaji(english), isNull, reason: english);
    }
    expect(kanaFromRomaji(''), isNull);
    expect(kanaFromRomaji('two words'), isNull, reason: 'spaces');
    expect(kanaFromRomaji('食べる'), isNull, reason: 'already Japanese');
    expect(kanaFromRomaji('ta-be'), isNull, reason: 'punctuation');
    expect(kanaFromRomaji("'a"), isNull, reason: 'stray apostrophe');
    expect(kanaFromRomaji('k'), isNull, reason: 'a lone consonant');
    expect(kanaFromRomaji('tak'), isNull, reason: 'trailing consonant');
  });

  test('round trip: the kana for a romaji spelling reads back as that romaji', () {
    // kana -> romaji (romaji.dart) is the inverse for ordinary Hepburn words.
    for (final word in ['taberu', 'sakura', 'gakkou', 'shinbun', 'ryokou', 'matcha', 'konnichiwa']) {
      final kana = kanaFromRomaji(word)!;
      expect(toRomaji(kana).replaceAll("'", ''), word == 'konnichiwa' ? 'konnichiwa' : word, reason: word);
    }
  });
}
