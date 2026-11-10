import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/core/romaji.dart';

void main() {
  void expectRomaji(Map<String, String> cases) {
    cases.forEach((kana, romaji) {
      expect(toRomaji(kana), romaji, reason: kana);
    });
  }

  test('basic hiragana and katakana', () {
    expectRomaji({
      'みず': 'mizu',
      'たべる': 'taberu',
      'おおきい': 'ookii',
      'ミズ': 'mizu',
      'ひ': 'hi',
      'ニチ': 'nichi',
    });
  });

  test('irregular Hepburn syllables', () {
    expectRomaji({
      'し': 'shi',
      'ち': 'chi',
      'つ': 'tsu',
      'ふ': 'fu',
      'じ': 'ji',
      'ぢ': 'ji',
      'づ': 'zu',
      'を': 'o',
    });
  });

  test('small ya/yu/yo combine, dropping the y after sh/ch/j', () {
    expectRomaji({
      'きゃ': 'kya',
      'ぎゅ': 'gyu',
      'しゃ': 'sha',
      'しゅ': 'shu',
      'ちょ': 'cho',
      'じゃ': 'ja',
      'りょ': 'ryo',
      'ひゃく': 'hyaku',
    });
  });

  test('foreign-sound small vowels (katakana loanwords)', () {
    expectRomaji({
      'ファイル': 'fairu',
      'ティー': 'tii',
      'ディスク': 'disuku',
      'ウィ': 'wi',
      'ウェブ': 'webu',
      'シェフ': 'shefu',
      'チェック': 'chekku',
      'ジェット': 'jetto',
      'ヴァイオリン': 'vaiorin',
    });
  });

  test('small tsu doubles the next consonant, tch for ch', () {
    expectRomaji({
      'がっこう': 'gakkou',
      'きって': 'kitte',
      'いっしょ': 'issho',
      'まっちゃ': 'matcha',
      'ざっし': 'zasshi',
      'バック': 'bakku',
    });
  });

  test('prolonged sound mark repeats the previous vowel', () {
    expectRomaji({
      'ラーメン': 'raamen',
      'ティーバック': 'tiibakku',
      'コーヒー': 'koohii',
    });
  });

  test("n before a vowel or y gets an apostrophe, otherwise not", () {
    expectRomaji({
      'かんい': "kan'i",
      'ほんや': "hon'ya",
      'きんえん': "kin'en",
      'ほんだ': 'honda',
      'にほん': 'nihon',
      'さんぽ': 'sanpo',
    });
  });

  test('kanji reading lists keep their punctuation', () {
    expectRomaji({
      'アン / やす.い, やす.まる, やす, やす.らか': 'an / yasu.i, yasu.maru, yasu, yasu.raka',
      'わる-, あ.し, -にく.い': 'waru-, a.shi, -niku.i',
      'ニチ, ジツ': 'nichi, jitsu',
    });
  });

  test('non-kana passes through untouched', () {
    expectRomaji({
      '日本': '日本',
      'abc 123': 'abc 123',
      '': '',
    });
  });

  test('a trailing small tsu is dropped rather than crashing', () {
    expect(toRomaji('あっ'), 'a');
  });
}
