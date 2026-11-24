import '../../data/dictionary_models.dart';

/// Short, plain names for the JMdict tags learners actually meet. Anything not
/// listed falls back to JMdict's own description (still readable, just longer).
const _short = {
  'hon': 'honorific',
  'hum': 'humble',
  'pol': 'polite',
  'form': 'formal',
  'col': 'colloquial',
  'fam': 'familiar',
  'sl': 'slang',
  'net-sl': 'internet slang',
  'vulg': 'vulgar',
  'derog': 'derogatory',
  'sens': 'sensitive',
  'male': 'male speech',
  'fem': 'female speech',
  'arch': 'archaic',
  'obs': 'obsolete',
  'dated': 'dated',
  'rare': 'rare',
  'joc': 'humorous',
  'id': 'idiom',
  'uk': 'usually kana',
  'uK': 'usually kanji',
  'abbr': 'abbreviation',
  'on-mim': 'sound/mimetic',
  'proverb': 'proverb',
  'yoji': 'four-character idiom',
  'poet': 'poetic',
  'X': 'rude',
};

/// The label to show for a tag code. [descriptions] is the dictionary's
/// code -> description table, used as the fallback.
String tagLabel(String code, Map<String, String> descriptions) =>
    _short[code] ?? descriptions[code] ?? code;

/// Whether a tag says something about how/when a word is used (as opposed to
/// plain bookkeeping). These are the ones worth a visible chip.
bool isUsageTag(String code) => _short.containsKey(code) && code != 'uk' && code != 'uK';

/// Whether a register chip is worth showing for these tags (anything other
/// than the everyday default).
bool hasVisibleRegister(List<String> tags) => Register.classify(tags) != Register.neutral;
