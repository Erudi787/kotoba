// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'content_database.dart';

// ignore_for_file: type=lint
class $VocabTable extends Vocab with TableInfo<$VocabTable, VocabData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $VocabTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _kanjiFormMeta = const VerificationMeta(
    'kanjiForm',
  );
  @override
  late final GeneratedColumn<String> kanjiForm = GeneratedColumn<String>(
    'kanji_form',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _readingMeta = const VerificationMeta(
    'reading',
  );
  @override
  late final GeneratedColumn<String> reading = GeneratedColumn<String>(
    'reading',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _meaningMeta = const VerificationMeta(
    'meaning',
  );
  @override
  late final GeneratedColumn<String> meaning = GeneratedColumn<String>(
    'meaning',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _jlptLevelMeta = const VerificationMeta(
    'jlptLevel',
  );
  @override
  late final GeneratedColumn<String> jlptLevel = GeneratedColumn<String>(
    'jlpt_level',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _frequencyRankMeta = const VerificationMeta(
    'frequencyRank',
  );
  @override
  late final GeneratedColumn<int> frequencyRank = GeneratedColumn<int>(
    'frequency_rank',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    kanjiForm,
    reading,
    meaning,
    jlptLevel,
    frequencyRank,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'vocab';
  @override
  VerificationContext validateIntegrity(
    Insertable<VocabData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('kanji_form')) {
      context.handle(
        _kanjiFormMeta,
        kanjiForm.isAcceptableOrUnknown(data['kanji_form']!, _kanjiFormMeta),
      );
    }
    if (data.containsKey('reading')) {
      context.handle(
        _readingMeta,
        reading.isAcceptableOrUnknown(data['reading']!, _readingMeta),
      );
    } else if (isInserting) {
      context.missing(_readingMeta);
    }
    if (data.containsKey('meaning')) {
      context.handle(
        _meaningMeta,
        meaning.isAcceptableOrUnknown(data['meaning']!, _meaningMeta),
      );
    } else if (isInserting) {
      context.missing(_meaningMeta);
    }
    if (data.containsKey('jlpt_level')) {
      context.handle(
        _jlptLevelMeta,
        jlptLevel.isAcceptableOrUnknown(data['jlpt_level']!, _jlptLevelMeta),
      );
    } else if (isInserting) {
      context.missing(_jlptLevelMeta);
    }
    if (data.containsKey('frequency_rank')) {
      context.handle(
        _frequencyRankMeta,
        frequencyRank.isAcceptableOrUnknown(
          data['frequency_rank']!,
          _frequencyRankMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  VocabData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return VocabData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      kanjiForm: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kanji_form'],
      ),
      reading: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reading'],
      )!,
      meaning: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}meaning'],
      )!,
      jlptLevel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}jlpt_level'],
      )!,
      frequencyRank: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}frequency_rank'],
      ),
    );
  }

  @override
  $VocabTable createAlias(String alias) {
    return $VocabTable(attachedDatabase, alias);
  }
}

class VocabData extends DataClass implements Insertable<VocabData> {
  final int id;
  final String? kanjiForm;
  final String reading;
  final String meaning;
  final String jlptLevel;

  /// JMdict's nfNN band (1 = the 500 most common words ... 48), or 49/50 for
  /// words that are tagged common but have no band. New words are introduced
  /// in ascending order of this; see tool/seed_db's frequency_rank().
  final int? frequencyRank;
  const VocabData({
    required this.id,
    this.kanjiForm,
    required this.reading,
    required this.meaning,
    required this.jlptLevel,
    this.frequencyRank,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || kanjiForm != null) {
      map['kanji_form'] = Variable<String>(kanjiForm);
    }
    map['reading'] = Variable<String>(reading);
    map['meaning'] = Variable<String>(meaning);
    map['jlpt_level'] = Variable<String>(jlptLevel);
    if (!nullToAbsent || frequencyRank != null) {
      map['frequency_rank'] = Variable<int>(frequencyRank);
    }
    return map;
  }

  VocabCompanion toCompanion(bool nullToAbsent) {
    return VocabCompanion(
      id: Value(id),
      kanjiForm: kanjiForm == null && nullToAbsent
          ? const Value.absent()
          : Value(kanjiForm),
      reading: Value(reading),
      meaning: Value(meaning),
      jlptLevel: Value(jlptLevel),
      frequencyRank: frequencyRank == null && nullToAbsent
          ? const Value.absent()
          : Value(frequencyRank),
    );
  }

  factory VocabData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return VocabData(
      id: serializer.fromJson<int>(json['id']),
      kanjiForm: serializer.fromJson<String?>(json['kanjiForm']),
      reading: serializer.fromJson<String>(json['reading']),
      meaning: serializer.fromJson<String>(json['meaning']),
      jlptLevel: serializer.fromJson<String>(json['jlptLevel']),
      frequencyRank: serializer.fromJson<int?>(json['frequencyRank']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'kanjiForm': serializer.toJson<String?>(kanjiForm),
      'reading': serializer.toJson<String>(reading),
      'meaning': serializer.toJson<String>(meaning),
      'jlptLevel': serializer.toJson<String>(jlptLevel),
      'frequencyRank': serializer.toJson<int?>(frequencyRank),
    };
  }

  VocabData copyWith({
    int? id,
    Value<String?> kanjiForm = const Value.absent(),
    String? reading,
    String? meaning,
    String? jlptLevel,
    Value<int?> frequencyRank = const Value.absent(),
  }) => VocabData(
    id: id ?? this.id,
    kanjiForm: kanjiForm.present ? kanjiForm.value : this.kanjiForm,
    reading: reading ?? this.reading,
    meaning: meaning ?? this.meaning,
    jlptLevel: jlptLevel ?? this.jlptLevel,
    frequencyRank: frequencyRank.present
        ? frequencyRank.value
        : this.frequencyRank,
  );
  VocabData copyWithCompanion(VocabCompanion data) {
    return VocabData(
      id: data.id.present ? data.id.value : this.id,
      kanjiForm: data.kanjiForm.present ? data.kanjiForm.value : this.kanjiForm,
      reading: data.reading.present ? data.reading.value : this.reading,
      meaning: data.meaning.present ? data.meaning.value : this.meaning,
      jlptLevel: data.jlptLevel.present ? data.jlptLevel.value : this.jlptLevel,
      frequencyRank: data.frequencyRank.present
          ? data.frequencyRank.value
          : this.frequencyRank,
    );
  }

  @override
  String toString() {
    return (StringBuffer('VocabData(')
          ..write('id: $id, ')
          ..write('kanjiForm: $kanjiForm, ')
          ..write('reading: $reading, ')
          ..write('meaning: $meaning, ')
          ..write('jlptLevel: $jlptLevel, ')
          ..write('frequencyRank: $frequencyRank')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, kanjiForm, reading, meaning, jlptLevel, frequencyRank);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VocabData &&
          other.id == this.id &&
          other.kanjiForm == this.kanjiForm &&
          other.reading == this.reading &&
          other.meaning == this.meaning &&
          other.jlptLevel == this.jlptLevel &&
          other.frequencyRank == this.frequencyRank);
}

class VocabCompanion extends UpdateCompanion<VocabData> {
  final Value<int> id;
  final Value<String?> kanjiForm;
  final Value<String> reading;
  final Value<String> meaning;
  final Value<String> jlptLevel;
  final Value<int?> frequencyRank;
  const VocabCompanion({
    this.id = const Value.absent(),
    this.kanjiForm = const Value.absent(),
    this.reading = const Value.absent(),
    this.meaning = const Value.absent(),
    this.jlptLevel = const Value.absent(),
    this.frequencyRank = const Value.absent(),
  });
  VocabCompanion.insert({
    this.id = const Value.absent(),
    this.kanjiForm = const Value.absent(),
    required String reading,
    required String meaning,
    required String jlptLevel,
    this.frequencyRank = const Value.absent(),
  }) : reading = Value(reading),
       meaning = Value(meaning),
       jlptLevel = Value(jlptLevel);
  static Insertable<VocabData> custom({
    Expression<int>? id,
    Expression<String>? kanjiForm,
    Expression<String>? reading,
    Expression<String>? meaning,
    Expression<String>? jlptLevel,
    Expression<int>? frequencyRank,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (kanjiForm != null) 'kanji_form': kanjiForm,
      if (reading != null) 'reading': reading,
      if (meaning != null) 'meaning': meaning,
      if (jlptLevel != null) 'jlpt_level': jlptLevel,
      if (frequencyRank != null) 'frequency_rank': frequencyRank,
    });
  }

  VocabCompanion copyWith({
    Value<int>? id,
    Value<String?>? kanjiForm,
    Value<String>? reading,
    Value<String>? meaning,
    Value<String>? jlptLevel,
    Value<int?>? frequencyRank,
  }) {
    return VocabCompanion(
      id: id ?? this.id,
      kanjiForm: kanjiForm ?? this.kanjiForm,
      reading: reading ?? this.reading,
      meaning: meaning ?? this.meaning,
      jlptLevel: jlptLevel ?? this.jlptLevel,
      frequencyRank: frequencyRank ?? this.frequencyRank,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (kanjiForm.present) {
      map['kanji_form'] = Variable<String>(kanjiForm.value);
    }
    if (reading.present) {
      map['reading'] = Variable<String>(reading.value);
    }
    if (meaning.present) {
      map['meaning'] = Variable<String>(meaning.value);
    }
    if (jlptLevel.present) {
      map['jlpt_level'] = Variable<String>(jlptLevel.value);
    }
    if (frequencyRank.present) {
      map['frequency_rank'] = Variable<int>(frequencyRank.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('VocabCompanion(')
          ..write('id: $id, ')
          ..write('kanjiForm: $kanjiForm, ')
          ..write('reading: $reading, ')
          ..write('meaning: $meaning, ')
          ..write('jlptLevel: $jlptLevel, ')
          ..write('frequencyRank: $frequencyRank')
          ..write(')'))
        .toString();
  }
}

class $KanjiTable extends Kanji with TableInfo<$KanjiTable, KanjiData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $KanjiTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _characterMeta = const VerificationMeta(
    'character',
  );
  @override
  late final GeneratedColumn<String> character = GeneratedColumn<String>(
    'character',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _meaningsMeta = const VerificationMeta(
    'meanings',
  );
  @override
  late final GeneratedColumn<String> meanings = GeneratedColumn<String>(
    'meanings',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _onyomiMeta = const VerificationMeta('onyomi');
  @override
  late final GeneratedColumn<String> onyomi = GeneratedColumn<String>(
    'onyomi',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kunyomiMeta = const VerificationMeta(
    'kunyomi',
  );
  @override
  late final GeneratedColumn<String> kunyomi = GeneratedColumn<String>(
    'kunyomi',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _jlptLevelMeta = const VerificationMeta(
    'jlptLevel',
  );
  @override
  late final GeneratedColumn<String> jlptLevel = GeneratedColumn<String>(
    'jlpt_level',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _componentsMeta = const VerificationMeta(
    'components',
  );
  @override
  late final GeneratedColumn<String> components = GeneratedColumn<String>(
    'components',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _frequencyRankMeta = const VerificationMeta(
    'frequencyRank',
  );
  @override
  late final GeneratedColumn<int> frequencyRank = GeneratedColumn<int>(
    'frequency_rank',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    character,
    meanings,
    onyomi,
    kunyomi,
    jlptLevel,
    components,
    frequencyRank,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'kanji';
  @override
  VerificationContext validateIntegrity(
    Insertable<KanjiData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('character')) {
      context.handle(
        _characterMeta,
        character.isAcceptableOrUnknown(data['character']!, _characterMeta),
      );
    } else if (isInserting) {
      context.missing(_characterMeta);
    }
    if (data.containsKey('meanings')) {
      context.handle(
        _meaningsMeta,
        meanings.isAcceptableOrUnknown(data['meanings']!, _meaningsMeta),
      );
    } else if (isInserting) {
      context.missing(_meaningsMeta);
    }
    if (data.containsKey('onyomi')) {
      context.handle(
        _onyomiMeta,
        onyomi.isAcceptableOrUnknown(data['onyomi']!, _onyomiMeta),
      );
    } else if (isInserting) {
      context.missing(_onyomiMeta);
    }
    if (data.containsKey('kunyomi')) {
      context.handle(
        _kunyomiMeta,
        kunyomi.isAcceptableOrUnknown(data['kunyomi']!, _kunyomiMeta),
      );
    } else if (isInserting) {
      context.missing(_kunyomiMeta);
    }
    if (data.containsKey('jlpt_level')) {
      context.handle(
        _jlptLevelMeta,
        jlptLevel.isAcceptableOrUnknown(data['jlpt_level']!, _jlptLevelMeta),
      );
    } else if (isInserting) {
      context.missing(_jlptLevelMeta);
    }
    if (data.containsKey('components')) {
      context.handle(
        _componentsMeta,
        components.isAcceptableOrUnknown(data['components']!, _componentsMeta),
      );
    } else if (isInserting) {
      context.missing(_componentsMeta);
    }
    if (data.containsKey('frequency_rank')) {
      context.handle(
        _frequencyRankMeta,
        frequencyRank.isAcceptableOrUnknown(
          data['frequency_rank']!,
          _frequencyRankMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  KanjiData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return KanjiData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      character: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}character'],
      )!,
      meanings: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}meanings'],
      )!,
      onyomi: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}onyomi'],
      )!,
      kunyomi: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kunyomi'],
      )!,
      jlptLevel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}jlpt_level'],
      )!,
      components: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}components'],
      )!,
      frequencyRank: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}frequency_rank'],
      ),
    );
  }

  @override
  $KanjiTable createAlias(String alias) {
    return $KanjiTable(attachedDatabase, alias);
  }
}

class KanjiData extends DataClass implements Insertable<KanjiData> {
  final int id;
  final String character;
  final String meanings;
  final String onyomi;
  final String kunyomi;
  final String jlptLevel;

  /// Component breakdown for the "learn" flow, e.g. "日:sun, 月:moon" for
  /// 明 — sourced from KRADFILE, not asserted etymology. See
  /// tool/seed_db/README.md for how this is built and why it's phrased as
  /// components, not a causal "why" story.
  final String components;

  /// KANJIDIC2's newspaper-frequency rank, 1 = most common. New kanji are
  /// introduced N5-before-N4, then by this.
  final int? frequencyRank;
  const KanjiData({
    required this.id,
    required this.character,
    required this.meanings,
    required this.onyomi,
    required this.kunyomi,
    required this.jlptLevel,
    required this.components,
    this.frequencyRank,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['character'] = Variable<String>(character);
    map['meanings'] = Variable<String>(meanings);
    map['onyomi'] = Variable<String>(onyomi);
    map['kunyomi'] = Variable<String>(kunyomi);
    map['jlpt_level'] = Variable<String>(jlptLevel);
    map['components'] = Variable<String>(components);
    if (!nullToAbsent || frequencyRank != null) {
      map['frequency_rank'] = Variable<int>(frequencyRank);
    }
    return map;
  }

  KanjiCompanion toCompanion(bool nullToAbsent) {
    return KanjiCompanion(
      id: Value(id),
      character: Value(character),
      meanings: Value(meanings),
      onyomi: Value(onyomi),
      kunyomi: Value(kunyomi),
      jlptLevel: Value(jlptLevel),
      components: Value(components),
      frequencyRank: frequencyRank == null && nullToAbsent
          ? const Value.absent()
          : Value(frequencyRank),
    );
  }

  factory KanjiData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return KanjiData(
      id: serializer.fromJson<int>(json['id']),
      character: serializer.fromJson<String>(json['character']),
      meanings: serializer.fromJson<String>(json['meanings']),
      onyomi: serializer.fromJson<String>(json['onyomi']),
      kunyomi: serializer.fromJson<String>(json['kunyomi']),
      jlptLevel: serializer.fromJson<String>(json['jlptLevel']),
      components: serializer.fromJson<String>(json['components']),
      frequencyRank: serializer.fromJson<int?>(json['frequencyRank']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'character': serializer.toJson<String>(character),
      'meanings': serializer.toJson<String>(meanings),
      'onyomi': serializer.toJson<String>(onyomi),
      'kunyomi': serializer.toJson<String>(kunyomi),
      'jlptLevel': serializer.toJson<String>(jlptLevel),
      'components': serializer.toJson<String>(components),
      'frequencyRank': serializer.toJson<int?>(frequencyRank),
    };
  }

  KanjiData copyWith({
    int? id,
    String? character,
    String? meanings,
    String? onyomi,
    String? kunyomi,
    String? jlptLevel,
    String? components,
    Value<int?> frequencyRank = const Value.absent(),
  }) => KanjiData(
    id: id ?? this.id,
    character: character ?? this.character,
    meanings: meanings ?? this.meanings,
    onyomi: onyomi ?? this.onyomi,
    kunyomi: kunyomi ?? this.kunyomi,
    jlptLevel: jlptLevel ?? this.jlptLevel,
    components: components ?? this.components,
    frequencyRank: frequencyRank.present
        ? frequencyRank.value
        : this.frequencyRank,
  );
  KanjiData copyWithCompanion(KanjiCompanion data) {
    return KanjiData(
      id: data.id.present ? data.id.value : this.id,
      character: data.character.present ? data.character.value : this.character,
      meanings: data.meanings.present ? data.meanings.value : this.meanings,
      onyomi: data.onyomi.present ? data.onyomi.value : this.onyomi,
      kunyomi: data.kunyomi.present ? data.kunyomi.value : this.kunyomi,
      jlptLevel: data.jlptLevel.present ? data.jlptLevel.value : this.jlptLevel,
      components: data.components.present
          ? data.components.value
          : this.components,
      frequencyRank: data.frequencyRank.present
          ? data.frequencyRank.value
          : this.frequencyRank,
    );
  }

  @override
  String toString() {
    return (StringBuffer('KanjiData(')
          ..write('id: $id, ')
          ..write('character: $character, ')
          ..write('meanings: $meanings, ')
          ..write('onyomi: $onyomi, ')
          ..write('kunyomi: $kunyomi, ')
          ..write('jlptLevel: $jlptLevel, ')
          ..write('components: $components, ')
          ..write('frequencyRank: $frequencyRank')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    character,
    meanings,
    onyomi,
    kunyomi,
    jlptLevel,
    components,
    frequencyRank,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is KanjiData &&
          other.id == this.id &&
          other.character == this.character &&
          other.meanings == this.meanings &&
          other.onyomi == this.onyomi &&
          other.kunyomi == this.kunyomi &&
          other.jlptLevel == this.jlptLevel &&
          other.components == this.components &&
          other.frequencyRank == this.frequencyRank);
}

class KanjiCompanion extends UpdateCompanion<KanjiData> {
  final Value<int> id;
  final Value<String> character;
  final Value<String> meanings;
  final Value<String> onyomi;
  final Value<String> kunyomi;
  final Value<String> jlptLevel;
  final Value<String> components;
  final Value<int?> frequencyRank;
  const KanjiCompanion({
    this.id = const Value.absent(),
    this.character = const Value.absent(),
    this.meanings = const Value.absent(),
    this.onyomi = const Value.absent(),
    this.kunyomi = const Value.absent(),
    this.jlptLevel = const Value.absent(),
    this.components = const Value.absent(),
    this.frequencyRank = const Value.absent(),
  });
  KanjiCompanion.insert({
    this.id = const Value.absent(),
    required String character,
    required String meanings,
    required String onyomi,
    required String kunyomi,
    required String jlptLevel,
    required String components,
    this.frequencyRank = const Value.absent(),
  }) : character = Value(character),
       meanings = Value(meanings),
       onyomi = Value(onyomi),
       kunyomi = Value(kunyomi),
       jlptLevel = Value(jlptLevel),
       components = Value(components);
  static Insertable<KanjiData> custom({
    Expression<int>? id,
    Expression<String>? character,
    Expression<String>? meanings,
    Expression<String>? onyomi,
    Expression<String>? kunyomi,
    Expression<String>? jlptLevel,
    Expression<String>? components,
    Expression<int>? frequencyRank,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (character != null) 'character': character,
      if (meanings != null) 'meanings': meanings,
      if (onyomi != null) 'onyomi': onyomi,
      if (kunyomi != null) 'kunyomi': kunyomi,
      if (jlptLevel != null) 'jlpt_level': jlptLevel,
      if (components != null) 'components': components,
      if (frequencyRank != null) 'frequency_rank': frequencyRank,
    });
  }

  KanjiCompanion copyWith({
    Value<int>? id,
    Value<String>? character,
    Value<String>? meanings,
    Value<String>? onyomi,
    Value<String>? kunyomi,
    Value<String>? jlptLevel,
    Value<String>? components,
    Value<int?>? frequencyRank,
  }) {
    return KanjiCompanion(
      id: id ?? this.id,
      character: character ?? this.character,
      meanings: meanings ?? this.meanings,
      onyomi: onyomi ?? this.onyomi,
      kunyomi: kunyomi ?? this.kunyomi,
      jlptLevel: jlptLevel ?? this.jlptLevel,
      components: components ?? this.components,
      frequencyRank: frequencyRank ?? this.frequencyRank,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (character.present) {
      map['character'] = Variable<String>(character.value);
    }
    if (meanings.present) {
      map['meanings'] = Variable<String>(meanings.value);
    }
    if (onyomi.present) {
      map['onyomi'] = Variable<String>(onyomi.value);
    }
    if (kunyomi.present) {
      map['kunyomi'] = Variable<String>(kunyomi.value);
    }
    if (jlptLevel.present) {
      map['jlpt_level'] = Variable<String>(jlptLevel.value);
    }
    if (components.present) {
      map['components'] = Variable<String>(components.value);
    }
    if (frequencyRank.present) {
      map['frequency_rank'] = Variable<int>(frequencyRank.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('KanjiCompanion(')
          ..write('id: $id, ')
          ..write('character: $character, ')
          ..write('meanings: $meanings, ')
          ..write('onyomi: $onyomi, ')
          ..write('kunyomi: $kunyomi, ')
          ..write('jlptLevel: $jlptLevel, ')
          ..write('components: $components, ')
          ..write('frequencyRank: $frequencyRank')
          ..write(')'))
        .toString();
  }
}

abstract class _$ContentDatabase extends GeneratedDatabase {
  _$ContentDatabase(QueryExecutor e) : super(e);
  $ContentDatabaseManager get managers => $ContentDatabaseManager(this);
  late final $VocabTable vocab = $VocabTable(this);
  late final $KanjiTable kanji = $KanjiTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [vocab, kanji];
}

typedef $$VocabTableCreateCompanionBuilder =
    VocabCompanion Function({
      Value<int> id,
      Value<String?> kanjiForm,
      required String reading,
      required String meaning,
      required String jlptLevel,
      Value<int?> frequencyRank,
    });
typedef $$VocabTableUpdateCompanionBuilder =
    VocabCompanion Function({
      Value<int> id,
      Value<String?> kanjiForm,
      Value<String> reading,
      Value<String> meaning,
      Value<String> jlptLevel,
      Value<int?> frequencyRank,
    });

class $$VocabTableFilterComposer
    extends Composer<_$ContentDatabase, $VocabTable> {
  $$VocabTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kanjiForm => $composableBuilder(
    column: $table.kanjiForm,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reading => $composableBuilder(
    column: $table.reading,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get meaning => $composableBuilder(
    column: $table.meaning,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get jlptLevel => $composableBuilder(
    column: $table.jlptLevel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get frequencyRank => $composableBuilder(
    column: $table.frequencyRank,
    builder: (column) => ColumnFilters(column),
  );
}

class $$VocabTableOrderingComposer
    extends Composer<_$ContentDatabase, $VocabTable> {
  $$VocabTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kanjiForm => $composableBuilder(
    column: $table.kanjiForm,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reading => $composableBuilder(
    column: $table.reading,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get meaning => $composableBuilder(
    column: $table.meaning,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get jlptLevel => $composableBuilder(
    column: $table.jlptLevel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get frequencyRank => $composableBuilder(
    column: $table.frequencyRank,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$VocabTableAnnotationComposer
    extends Composer<_$ContentDatabase, $VocabTable> {
  $$VocabTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get kanjiForm =>
      $composableBuilder(column: $table.kanjiForm, builder: (column) => column);

  GeneratedColumn<String> get reading =>
      $composableBuilder(column: $table.reading, builder: (column) => column);

  GeneratedColumn<String> get meaning =>
      $composableBuilder(column: $table.meaning, builder: (column) => column);

  GeneratedColumn<String> get jlptLevel =>
      $composableBuilder(column: $table.jlptLevel, builder: (column) => column);

  GeneratedColumn<int> get frequencyRank => $composableBuilder(
    column: $table.frequencyRank,
    builder: (column) => column,
  );
}

class $$VocabTableTableManager
    extends
        RootTableManager<
          _$ContentDatabase,
          $VocabTable,
          VocabData,
          $$VocabTableFilterComposer,
          $$VocabTableOrderingComposer,
          $$VocabTableAnnotationComposer,
          $$VocabTableCreateCompanionBuilder,
          $$VocabTableUpdateCompanionBuilder,
          (
            VocabData,
            BaseReferences<_$ContentDatabase, $VocabTable, VocabData>,
          ),
          VocabData,
          PrefetchHooks Function()
        > {
  $$VocabTableTableManager(_$ContentDatabase db, $VocabTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$VocabTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$VocabTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$VocabTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String?> kanjiForm = const Value.absent(),
                Value<String> reading = const Value.absent(),
                Value<String> meaning = const Value.absent(),
                Value<String> jlptLevel = const Value.absent(),
                Value<int?> frequencyRank = const Value.absent(),
              }) => VocabCompanion(
                id: id,
                kanjiForm: kanjiForm,
                reading: reading,
                meaning: meaning,
                jlptLevel: jlptLevel,
                frequencyRank: frequencyRank,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String?> kanjiForm = const Value.absent(),
                required String reading,
                required String meaning,
                required String jlptLevel,
                Value<int?> frequencyRank = const Value.absent(),
              }) => VocabCompanion.insert(
                id: id,
                kanjiForm: kanjiForm,
                reading: reading,
                meaning: meaning,
                jlptLevel: jlptLevel,
                frequencyRank: frequencyRank,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$VocabTableProcessedTableManager =
    ProcessedTableManager<
      _$ContentDatabase,
      $VocabTable,
      VocabData,
      $$VocabTableFilterComposer,
      $$VocabTableOrderingComposer,
      $$VocabTableAnnotationComposer,
      $$VocabTableCreateCompanionBuilder,
      $$VocabTableUpdateCompanionBuilder,
      (VocabData, BaseReferences<_$ContentDatabase, $VocabTable, VocabData>),
      VocabData,
      PrefetchHooks Function()
    >;
typedef $$KanjiTableCreateCompanionBuilder =
    KanjiCompanion Function({
      Value<int> id,
      required String character,
      required String meanings,
      required String onyomi,
      required String kunyomi,
      required String jlptLevel,
      required String components,
      Value<int?> frequencyRank,
    });
typedef $$KanjiTableUpdateCompanionBuilder =
    KanjiCompanion Function({
      Value<int> id,
      Value<String> character,
      Value<String> meanings,
      Value<String> onyomi,
      Value<String> kunyomi,
      Value<String> jlptLevel,
      Value<String> components,
      Value<int?> frequencyRank,
    });

class $$KanjiTableFilterComposer
    extends Composer<_$ContentDatabase, $KanjiTable> {
  $$KanjiTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get character => $composableBuilder(
    column: $table.character,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get meanings => $composableBuilder(
    column: $table.meanings,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get onyomi => $composableBuilder(
    column: $table.onyomi,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kunyomi => $composableBuilder(
    column: $table.kunyomi,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get jlptLevel => $composableBuilder(
    column: $table.jlptLevel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get components => $composableBuilder(
    column: $table.components,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get frequencyRank => $composableBuilder(
    column: $table.frequencyRank,
    builder: (column) => ColumnFilters(column),
  );
}

class $$KanjiTableOrderingComposer
    extends Composer<_$ContentDatabase, $KanjiTable> {
  $$KanjiTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get character => $composableBuilder(
    column: $table.character,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get meanings => $composableBuilder(
    column: $table.meanings,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get onyomi => $composableBuilder(
    column: $table.onyomi,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kunyomi => $composableBuilder(
    column: $table.kunyomi,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get jlptLevel => $composableBuilder(
    column: $table.jlptLevel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get components => $composableBuilder(
    column: $table.components,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get frequencyRank => $composableBuilder(
    column: $table.frequencyRank,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$KanjiTableAnnotationComposer
    extends Composer<_$ContentDatabase, $KanjiTable> {
  $$KanjiTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get character =>
      $composableBuilder(column: $table.character, builder: (column) => column);

  GeneratedColumn<String> get meanings =>
      $composableBuilder(column: $table.meanings, builder: (column) => column);

  GeneratedColumn<String> get onyomi =>
      $composableBuilder(column: $table.onyomi, builder: (column) => column);

  GeneratedColumn<String> get kunyomi =>
      $composableBuilder(column: $table.kunyomi, builder: (column) => column);

  GeneratedColumn<String> get jlptLevel =>
      $composableBuilder(column: $table.jlptLevel, builder: (column) => column);

  GeneratedColumn<String> get components => $composableBuilder(
    column: $table.components,
    builder: (column) => column,
  );

  GeneratedColumn<int> get frequencyRank => $composableBuilder(
    column: $table.frequencyRank,
    builder: (column) => column,
  );
}

class $$KanjiTableTableManager
    extends
        RootTableManager<
          _$ContentDatabase,
          $KanjiTable,
          KanjiData,
          $$KanjiTableFilterComposer,
          $$KanjiTableOrderingComposer,
          $$KanjiTableAnnotationComposer,
          $$KanjiTableCreateCompanionBuilder,
          $$KanjiTableUpdateCompanionBuilder,
          (
            KanjiData,
            BaseReferences<_$ContentDatabase, $KanjiTable, KanjiData>,
          ),
          KanjiData,
          PrefetchHooks Function()
        > {
  $$KanjiTableTableManager(_$ContentDatabase db, $KanjiTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$KanjiTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$KanjiTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$KanjiTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> character = const Value.absent(),
                Value<String> meanings = const Value.absent(),
                Value<String> onyomi = const Value.absent(),
                Value<String> kunyomi = const Value.absent(),
                Value<String> jlptLevel = const Value.absent(),
                Value<String> components = const Value.absent(),
                Value<int?> frequencyRank = const Value.absent(),
              }) => KanjiCompanion(
                id: id,
                character: character,
                meanings: meanings,
                onyomi: onyomi,
                kunyomi: kunyomi,
                jlptLevel: jlptLevel,
                components: components,
                frequencyRank: frequencyRank,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String character,
                required String meanings,
                required String onyomi,
                required String kunyomi,
                required String jlptLevel,
                required String components,
                Value<int?> frequencyRank = const Value.absent(),
              }) => KanjiCompanion.insert(
                id: id,
                character: character,
                meanings: meanings,
                onyomi: onyomi,
                kunyomi: kunyomi,
                jlptLevel: jlptLevel,
                components: components,
                frequencyRank: frequencyRank,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$KanjiTableProcessedTableManager =
    ProcessedTableManager<
      _$ContentDatabase,
      $KanjiTable,
      KanjiData,
      $$KanjiTableFilterComposer,
      $$KanjiTableOrderingComposer,
      $$KanjiTableAnnotationComposer,
      $$KanjiTableCreateCompanionBuilder,
      $$KanjiTableUpdateCompanionBuilder,
      (KanjiData, BaseReferences<_$ContentDatabase, $KanjiTable, KanjiData>),
      KanjiData,
      PrefetchHooks Function()
    >;

class $ContentDatabaseManager {
  final _$ContentDatabase _db;
  $ContentDatabaseManager(this._db);
  $$VocabTableTableManager get vocab =>
      $$VocabTableTableManager(_db, _db.vocab);
  $$KanjiTableTableManager get kanji =>
      $$KanjiTableTableManager(_db, _db.kanji);
}
