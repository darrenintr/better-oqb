import '../models/oqb_api_data.dart';
import '../models/oqb_composer.dart';
import '../models/oqb_json.dart';
import '../models/oqb_meta.dart';
import '../models/oqb_review.dart';
import '../models/oqb_trial.dart';
import 'oqb_api_client.dart';
import 'oqb_api_requests.dart';
import 'performance_metrics.dart';

/// Result of a save_trial call that OQB accepted.
class OqbSaveResult {
  const OqbSaveResult({
    this.statuses = const <int, String>{},
    this.answerKey = const <int, OqbUserInput>{},
  });

  /// trial_question.id → status, when OQB echoed the updated questions.
  final Map<int, String> statuses;

  /// trial_question.id → suggested answer. Exercise papers echo the answer
  /// key for the trial's questions; test papers are not known to.
  final Map<int, OqbUserInput> answerKey;
}

/// Typed access to the OQB API through the authenticated WebView. This is
/// the only place that knows which request produces which model.
class OqbRepository {
  OqbRepository(this.transport);

  final OqbApiTransport transport;

  Future<OqbMeta> getMeta() async {
    final response = await transport.send(OqbRequests.getMeta);
    return OqbMeta.fromJson(response.data);
  }

  Future<List<OqbPackageSummary>> getUsablePackages() async {
    final response = await transport.send(OqbRequests.getUsablePackages);
    return OqbObservedApiState.parsePackages(response.result);
  }

  Future<List<OqbPaperSummary>> loadPapersToSubmit() async {
    final response = await transport.send(OqbRequests.loadPapersToSubmit);
    return OqbObservedApiState.parsePapers(response.result);
  }

  Future<List<OqbPaperSummary>> loadPresetPapers(String subject) async {
    final response = await transport.send(
      OqbRequests.loadPresetPapers(subject),
    );
    return OqbObservedApiState.parsePapers(response.result);
  }

  Future<List<OqbPaperSummary>> loadSubmittedPapers(String subject) async {
    final response = await transport.send(
      OqbRequests.loadSubmittedPapers(subject),
    );
    return OqbObservedApiState.parsePapers(response.result);
  }

  /// The layout of get_user_question_stat has not been captured precisely;
  /// return the sanitized result map for best-effort display.
  Future<Map<String, dynamic>> getUserQuestionStat(String subject) async {
    final response = await transport.send(
      OqbRequests.getUserQuestionStat(subject),
    );
    return asMap(response.result);
  }

  /// Searches question-bank rows for the paper composer.
  Future<List<OqbComposerQuestion>> searchQuestions(
    Map<String, List<String>> criteria, {
    int? limit,
    bool random = false,
    bool countOnly = false,
    bool withContent = false,
  }) async {
    final response = await transport.send(
      OqbRequests.searchQuestions(
        criteria,
        limit: limit,
        random: random,
        countOnly: countOnly,
        withContent: withContent,
      ),
    );
    return OqbComposerQuestion.parseList(response.result);
  }

  /// countOnly search_questions responses are the integer count rather than
  /// rows; this matches OQB's first composer pass.
  Future<int> countQuestions(Map<String, List<String>> criteria) async {
    final response = await transport.send(
      OqbRequests.searchQuestions(criteria, random: true, countOnly: true),
    );
    return asInt(response.result);
  }

  /// Loads the user's question tags as qcode/tag rows.
  Future<List<Map<String, dynamic>>> getQuestionTags() async {
    final response = await transport.send(OqbRequests.getQuestionTags());
    return asMapList(response.result);
  }

  /// Creates a self-study paper. Must only follow explicit confirmation in
  /// the composer; OQB treats the created paper as published immediately.
  Future<OqbPaperSummary> savePaper({
    required String subjectCode,
    required String title,
    required String modeReview,
    required int timeAllowedSeconds,
    required List<int> questionIds,
  }) async {
    final response = await transport.send(
      OqbRequests.savePaper(
        subjectCode: subjectCode,
        title: title,
        modeReview: modeReview,
        timeAllowedSeconds: timeAllowedSeconds,
        questionIds: questionIds,
      ),
    );
    return OqbPaperSummary.fromJson(asMap(response.result));
  }

  /// Loads the ordered question-bank ids in a paper. Preset papers use this
  /// before save_paper creates the student's own copy.
  Future<List<int>> loadPaperQuestionIds(int paperId) async {
    final response = await transport.send(OqbRequests.loadPaper(paperId));
    final result = asMap(response.result);
    final paper = result['paper'] is Map ? asMap(result['paper']) : result;
    final rows = asMapList(paper['paper_question'] ?? result['paper_question']);
    return [
      for (final row in rows)
        if (asInt(row['question_id'] ?? row['id']) > 0)
          asInt(row['question_id'] ?? row['id']),
    ];
  }

  /// Creates the student's copy of a preset paper, matching OQB's
  /// searchPresetPaperQuestions → createPaper flow.
  Future<OqbPaperSummary> copyPresetPaper(OqbPaperSummary preset) async {
    final questionIds = await loadPaperQuestionIds(preset.id);
    if (questionIds.isEmpty) {
      throw StateError('Preset paper has no usable questions.');
    }
    return savePaper(
      subjectCode: preset.subjectCode,
      title: preset.title,
      modeReview: preset.modeReview.isEmpty ? 'test' : preset.modeReview,
      timeAllowedSeconds: preset.timeAllowed,
      questionIds: questionIds,
    );
  }

  /// Replaces the tags on one or more questions.
  Future<void> tagQuestions({
    required List<String> qcodes,
    required List<String> tags,
  }) =>
      transport.send(OqbRequests.tagQuestions(qcodes: qcodes, tags: tags));

  /// Activated question-bank packages visible to the student.
  Future<List<Map<String, dynamic>>> getSubscriptions() async {
    final response = await transport.send(OqbRequests.getSubscriptions);
    return asMapList(response.result);
  }

  /// Activates a personal package key. Must only follow explicit submission.
  Future<Map<String, dynamic>> activateSubscription(String key) async {
    final response = await transport.send(
      OqbRequests.activateSubscription(key: key),
    );
    return asMap(response.result);
  }

  /// Student progress rows for selected submitted trials.
  Future<List<Map<String, dynamic>>> getMyProgress(List<int> trialIds) async {
    final response = await transport.send(
      OqbRequests.getMyProgress(trialIds),
    );
    return asMapList(response.result);
  }

  /// Ends the OQB API session. Must only follow explicit sign-out.
  Future<void> logout() => transport.send(OqbRequests.logout);

  /// Fetches the authenticated /media/ page and extracts the server JWT.
  Future<String> mediaServerJwt() async {
    final response = await transport.send(OqbRequests.mediaBootstrap);
    final html = asString(asMap(response.data)['html']);
    final match = RegExp('jwt_server_token="([^"]*)"').firstMatch(html) ??
        RegExp('jwt_server_token:\s*"([^"]*)"').firstMatch(html);
    return match?.group(1) ?? '';
  }

  Future<Map<String, dynamic>> mediaGraphql(
    String query,
    Map<String, Object?> variables,
  ) async {
    final response = await transport.send(
      OqbRequests.mediaGraphql(query: query, variables: variables),
    );
    return asMap(asMap(response.data)['data']);
  }

  static const mediaLoginQuery = 'query (\$jwt: String!) {'
      ' userInfo(jwt: \$jwt) { user_id roles school_code expire_at is_admin },'
      ' playlist(jwt: \$jwt) { code { code, media { id, name { en, zh }, url } } }'
      ' }';

  static const mediaRedeemMutation = 'mutation (\$code: String!, \$jwt: String, \$user_cookies: String) {'
      ' redeem(code: \$code, jwt: \$jwt, user_cookies: \$user_cookies) {'
      ' log_id code { code, media { id, name { en, zh }, description { en, zh }, url } }'
      ' playlist { code { code, media { id, name { en, zh }, url } } }'
      ' } }';

  /// Recalls and deletes a self-study paper and its trials.
  Future<void> deletePaper(int paperId) =>
      transport.send(OqbRequests.deletePaper(paperId));

  /// Starts or resumes an attempt. Must follow an explicit user action.
  Future<OqbTrialSession> startTrial(int paperId) async {
    final response = await PerformanceMetrics.instance.measure(
      'Open paper API',
      () => transport.send(OqbRequests.startTrial(paperId)),
    );
    return OqbTrialSession.fromResult(response.result);
  }

  Future<OqbSaveResult> saveAnswers({
    required int trialId,
    required List<OqbAnswerUpdate> answers,
    required int trialTimeSpent,
    required int latestAccessQuestionNo,
  }) async {
    final response = await transport.send(
      OqbRequests.saveTrial(
        trialId: trialId,
        answers: answers,
        trialTimeSpent: trialTimeSpent,
        latestAccessQuestionNo: latestAccessQuestionNo,
      ),
    );
    final rows = _trialQuestionRows(response.result);
    return OqbSaveResult(
      statuses: _statuses(rows),
      answerKey: _answerKey(rows),
    );
  }

  /// Submits the attempt. Only call from a confirmed user action.
  Future<void> submitTrial({
    required int trialId,
    required List<OqbAnswerUpdate> answers,
    required int trialTimeSpent,
    required int latestAccessQuestionNo,
  }) async {
    await transport.send(
      OqbRequests.submitTrial(
        trialId: trialId,
        answers: answers,
        trialTimeSpent: trialTimeSpent,
        latestAccessQuestionNo: latestAccessQuestionNo,
      ),
    );
  }

  /// Observed review flow: start_trial(review) then detailed load_paper.
  /// The detailed paper is optional; review still works without it.
  Future<OqbReview> loadReview(int paperId, {OqbPaperSummary? summary}) async {
    final response = await transport.send(
      OqbRequests.startTrial(paperId, review: true),
    );
    final session = OqbTrialSession.fromResult(response.result, isReview: true);

    OqbPaperDetail? detail;
    try {
      final paper = await transport.send(
        OqbRequests.loadPaper(paperId, detailed: true),
      );
      detail = OqbPaperDetail.fromResult(paper.result);
    } on OqbApiException {
      detail = null;
    }
    return OqbReview(session: session, detail: detail, summary: summary);
  }

  static List<Map<String, dynamic>> _trialQuestionRows(dynamic result) {
    final map = asMap(result);
    return map.containsKey('trial_question')
        ? asMapList(map['trial_question'])
        : asMapList(result);
  }

  /// save_trial's response shape is only known to update statuses to
  /// `attempted`; read them if present and ignore anything else.
  static Map<int, String> _statuses(List<Map<String, dynamic>> rows) {
    final statuses = <int, String>{};
    for (final row in rows) {
      final id = asInt(row['id']);
      final status = asString(row['status']);
      if (id > 0 && status.isNotEmpty && status != 'null') {
        statuses[id] = status;
      }
    }
    return statuses;
  }

  static Map<int, OqbUserInput> _answerKey(List<Map<String, dynamic>> rows) {
    final key = <int, OqbUserInput>{};
    for (final row in rows) {
      final id = asInt(row['id']);
      final answer = OqbUserInput.parse(row['suggested_answer']);
      if (id > 0 && answer.choices.isNotEmpty) key[id] = answer;
    }
    return key;
  }
}
