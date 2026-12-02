import '../models/oqb_json.dart';

/// One question returned by `/api/search_questions` for the paper composer.
class OqbComposerQuestion {
  const OqbComposerQuestion({
    required this.id,
    this.qcode = '',
    this.description = '',
    this.subjectCode = '',
    this.publisherCode = '',
    this.difficultyCode = 0,
    this.year = '',
    this.questionNo = '',
    this.nss,
    this.isDse,
    this.topicCodes = const <String>[],
    this.subtopicCodes = const <String>[],
    this.suggestedTimeSeconds = 0,
  });

  final int id;
  final String qcode;
  final String description;
  final String subjectCode;
  final String publisherCode;
  final int difficultyCode;
  final String year;
  final String questionNo;
  final bool? nss;
  final bool? isDse;
  final List<String> topicCodes;
  final List<String> subtopicCodes;
  final int suggestedTimeSeconds;

  String get displayTitle {
    if (description.isNotEmpty) return description;
    if (qcode.isNotEmpty) return qcode;
    return 'Question $id';
  }

  factory OqbComposerQuestion.fromJson(Map<String, dynamic> json) {
    return OqbComposerQuestion(
      id: asInt(json['id']),
      qcode: asString(json['qcode']),
      description: asString(json['description']),
      subjectCode: asString(json['subject_code']),
      publisherCode: asString(json['publisher_code']),
      difficultyCode: asInt(json['difficulty_code']),
      year: asString(json['year']),
      questionNo: asString(json['question_no']),
      nss: asBool(json['nss']),
      isDse: asBool(json['is_dse']),
      topicCodes: asStringList(json['topic_code']),
      subtopicCodes: asStringList(json['subtopic_code']),
      suggestedTimeSeconds: asInt(json['suggested_time']),
    );
  }

  static List<OqbComposerQuestion> parseList(dynamic raw) {
    if (raw is Map && raw['question'] != null) raw = raw['question'];
    if (raw is Map && raw['questions'] != null) raw = raw['questions'];
    return asMapList(raw)
        .map(OqbComposerQuestion.fromJson)
        .where((question) => question.id > 0)
        .toList(growable: false);
  }
}
