import 'oqb_json.dart';

/// Human-readable labels from `/public/meta.json`.
///
/// The file is known to contain subjects, topics, subtopics, difficulties,
/// publishers and school levels, but its exact layout has not been captured.
/// This parser therefore only builds a code → label index from any list/map
/// entry that carries a code-like and a name-like field, and every lookup
/// falls back to the raw code. Nothing in the app depends on a label existing.
class OqbMeta {
  const OqbMeta({
    this.labels = const <String, OqbLabel>{},
    this.subjectDetails = const <String, OqbSubjectMeta>{},
  });

  static const empty = OqbMeta();

  final Map<String, OqbLabel> labels;
  final Map<String, OqbSubjectMeta> subjectDetails;

  OqbSubjectMeta? subject(String code) =>
      subjectDetails[code] ?? subjectDetails[code.toLowerCase()];

  List<int> yearsFor(String code) {
    final subject = this.subject(code);
    if (subject == null || subject.yearStart <= 0 || subject.yearEnd < subject.yearStart) {
      return const [];
    }
    return [
      for (var year = subject.yearEnd; year >= subject.yearStart; year--) year,
    ];
  }

  bool get isEmpty => labels.isEmpty;

  /// Label for any code (subject, topic, publisher...). Falls back to [code].
  String label(String code, {bool preferEnglish = false}) {
    final entry = labels[code] ?? labels[code.toLowerCase()];
    if (entry == null) return code;
    return entry.pick(preferEnglish: preferEnglish) ?? code;
  }

  /// Difficulty codes are small integers; meta may index them under any key.
  String difficulty(int code) {
    for (final key in ['difficulty_$code', 'difficulty:$code']) {
      final entry = labels[key];
      if (entry != null) return entry.pick() ?? 'Level $code';
    }
    return 'Level $code';
  }

  factory OqbMeta.fromJson(dynamic json) {
    final labels = <String, OqbLabel>{};
    final subjectDetails = <String, OqbSubjectMeta>{};
    final root = asMap(json);
    for (final item in asMapList(root['subjects'])) {
      final subject = OqbSubjectMeta.fromJson(item);
      if (subject.code.isNotEmpty) subjectDetails[subject.code] = subject;
    }

    void visit(dynamic node, String section, int depth) {
      if (depth > 6) return;
      if (node is Map) {
        final map = asMap(node);
        final code = _codeOf(map);
        final label = OqbLabel.fromMap(map);
        if (code != null && label != null) {
          labels.putIfAbsent(code, () => label);
          if (section.contains('difficult')) {
            labels.putIfAbsent('difficulty_$code', () => label);
          }
        }
        for (final entry in map.entries) {
          final value = entry.value;
          if (value is String && depth > 0 && _looksLikeCode(entry.key)) {
            // e.g. {"econ": "Economics"} style dictionaries.
            labels.putIfAbsent(entry.key, () => OqbLabel(zh: value, en: ''));
          } else if (value is Map || value is List) {
            if (value is Map && depth > 0 && _looksLikeCode(entry.key)) {
              // e.g. {"econ_5": {"name_en": "..."}} keyed by code.
              final nested = asMap(value);
              final label = OqbLabel.fromMap(nested);
              if (_codeOf(nested) == null && label != null) {
                labels.putIfAbsent(entry.key, () => label);
              }
            }
            visit(value, depth == 0 ? entry.key.toLowerCase() : section, depth + 1);
          }
        }
      } else if (node is List) {
        for (final item in node) {
          visit(item, section, depth + 1);
        }
      }
    }

    visit(json, '', 0);
    return OqbMeta(labels: labels, subjectDetails: subjectDetails);
  }

  static String? _codeOf(Map<String, dynamic> map) {
    for (final key in const ['code', 'topic_code', 'subtopic_code', 'subject_code', 'publisher_code', 'difficulty_code']) {
      final value = asString(map[key]);
      if (value.isNotEmpty) return value;
    }
    return null;
  }

  static bool _looksLikeCode(String key) =>
      RegExp(r'^[A-Za-z0-9_\-]{1,40}$').hasMatch(key);
}

class OqbLabel {
  const OqbLabel({required this.zh, required this.en});

  final String zh;
  final String en;

  String? pick({bool preferEnglish = false}) {
    final first = preferEnglish ? en : zh;
    final second = preferEnglish ? zh : en;
    if (first.isNotEmpty) return first;
    if (second.isNotEmpty) return second;
    return null;
  }

  static OqbLabel? fromMap(Map<String, dynamic> map) {
    String first(List<String> keys) {
      for (final key in keys) {
        final value = asString(map[key]);
        if (value.isNotEmpty) return value;
      }
      return '';
    }

    final zh = first(const ['title_zh', 'name_zh', 'label_zh', 'desc_zh', 'zh', 'title_tc', 'name_tc']);
    final en = first(const ['title_en', 'name_en', 'label_en', 'desc_en', 'en']);
    final generic = first(const ['title', 'name', 'label', 'description']);
    if (zh.isEmpty && en.isEmpty && generic.isEmpty) return null;
    return OqbLabel(zh: zh.isNotEmpty ? zh : generic, en: en);
  }
}

class OqbSubjectMeta {
  const OqbSubjectMeta({
    required this.code,
    this.yearStart = 0,
    this.yearEnd = 0,
    this.createDisabled = false,
    this.reportDisabled = false,
    this.langDefault = '',
    this.topics = const <OqbTopicMeta>[],
    this.subtopics = const <OqbTopicMeta>[],
  });

  final String code;
  final int yearStart;
  final int yearEnd;
  final bool createDisabled;
  final bool reportDisabled;
  final String langDefault;
  final List<OqbTopicMeta> topics;
  final List<OqbTopicMeta> subtopics;

  factory OqbSubjectMeta.fromJson(Map<String, dynamic> json) => OqbSubjectMeta(
        code: asString(json['code']),
        yearStart: asInt(json['year_start']),
        yearEnd: asInt(json['year_end']),
        createDisabled: asInt(json['create_disabled']) == 1,
        reportDisabled: asInt(json['report_disabled']) == 1,
        langDefault: asString(json['lang_default']),
        topics: [for (final item in asMapList(json['topics'])) OqbTopicMeta.fromJson(item)],
        subtopics: [for (final item in asMapList(json['subtopics'])) OqbTopicMeta.fromJson(item)],
      );
}

class OqbTopicMeta {
  const OqbTopicMeta({required this.code, this.topicCode = '', this.zh = '', this.en = ''});

  final String code;
  final String topicCode;
  final String zh;
  final String en;

  String label({bool preferEnglish = false}) {
    final first = preferEnglish ? en : zh;
    final second = preferEnglish ? zh : en;
    return first.isNotEmpty ? first : (second.isNotEmpty ? second : code);
  }

  factory OqbTopicMeta.fromJson(Map<String, dynamic> json) => OqbTopicMeta(
        code: asString(json['code']),
        topicCode: asString(json['topic_code']),
        zh: asString(json['desc_zh']).isNotEmpty ? asString(json['desc_zh']) : asString(json['title_zh']),
        en: asString(json['desc_en']).isNotEmpty ? asString(json['desc_en']) : asString(json['title_en']),
      );
}
