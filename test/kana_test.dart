import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/core/kana.dart';

void main() {
  test('toHiragana converts katakana and leaves the rest', () {
    expect(toHiragana('ニチ, ジツ'), 'にち, じつ');
    expect(toHiragana('ヴァイオリン'), 'ゔぁいおりん');
    expect(toHiragana('ひ'), 'ひ');
    expect(toHiragana('日 abc 1-2.'), '日 abc 1-2.');
  });

  test('toKatakana converts hiragana and leaves the rest', () {
    expect(toKatakana('ひ, -び, -か'), 'ヒ, -ビ, -カ');
    expect(toKatakana('き, こ-'), 'キ, コ-');
    expect(toKatakana('ニチ'), 'ニチ');
    expect(toKatakana('日 abc'), '日 abc');
  });

  test('the prolonged sound mark and small kana survive both directions', () {
    expect(toHiragana('ラーメン'), 'らーめん');
    expect(toKatakana('らーめん'), 'ラーメン');
    expect(toKatakana('きょう'), 'キョウ');
    expect(toHiragana('キョウ'), 'きょう');
  });

  test('round trip is stable for kana', () {
    const s = 'やす.い, ニチ / ひ';
    expect(toHiragana(toKatakana(s)), toHiragana(s));
  });
}
