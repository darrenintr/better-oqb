import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/catalog_controller.dart';
import '../models/oqb_api_data.dart';
import '../models/oqb_composer.dart';
import '../models/oqb_json.dart';
import '../services/oqb_repository.dart';
import '../theme/kiln_theme.dart';

/// Native replacement for OQB's /student/create paper composer.
///
/// The backend flow is: search_questions(criteria, rand, limit) followed by
/// save_paper(id=0, paper_question[i][question_id]). Filtering choices come
/// from get_usable_packages statistics, so no WebView page is needed.
class PaperComposerScreen extends StatefulWidget {
  const PaperComposerScreen({
    super.key,
    required this.catalog,
    required this.repository,
  });

  final CatalogController catalog;
  final OqbRepository repository;

  @override
  State<PaperComposerScreen> createState() => _PaperComposerScreenState();
}

class _PaperComposerScreenState extends State<PaperComposerScreen> {
  final _titleController = TextEditingController();
  final _countController = TextEditingController(text: '40');
  final _minutesController = TextEditingController(text: '9');

  String? _subject;
  final Set<String> _topics = <String>{};
  final Set<String> _publishers = <String>{};
  final Set<int> _difficulties = <int>{};
  final Set<int> _years = <int>{};
  String _language = 'zh';
  String _mode = 'test';
  String _source = 'new';
  bool _includeNss = true;
  bool _includeNonNss = true;
  bool _excludeAttempted = false;

  bool _searching = false;
  bool _saving = false;
  Object? _error;
  List<OqbComposerQuestion> _questions = const [];

  @override
  void initState() {
    super.initState();
    final subjects = widget.catalog.data.subjects;
    if (subjects.isNotEmpty) _selectSubject(subjects.first);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _countController.dispose();
    _minutesController.dispose();
    super.dispose();
  }

  List<OqbPackageSummary> get _packages {
    final subject = _subject;
    if (subject == null) return const [];
    return widget.catalog.data.packagesFor(subject);
  }

  Map<String, int> get _topicCounts {
    final counts = <String, int>{};
    for (final package in _packages) {
      for (final entry in package.topicCounts.entries) {
        counts[entry.key] = (counts[entry.key] ?? 0) + entry.value;
      }
    }
    return counts;
  }

  List<String> get _publisherOptions => _packages
      .map((package) => package.publisherCode)
      .where((code) => code.isNotEmpty)
      .toSet()
      .toList(growable: false);

  List<int> get _difficultyOptions {
    final values = <int>{};
    for (final package in _packages) {
      for (final topic in package.topicDifficultyCounts.values) {
        values.addAll(topic.keys);
      }
    }
    return values.toList(growable: false)..sort();
  }

  int get _questionCount => int.tryParse(_countController.text.trim()) ?? 0;
  int get _timeMinutes => int.tryParse(_minutesController.text.trim()) ?? 0;

  bool get _canSearch =>
      !_searching &&
      !_saving &&
      _subject != null &&
      _topics.isNotEmpty &&
      _publishers.isNotEmpty &&
      _difficulties.isNotEmpty &&
      (_years.isNotEmpty || widget.catalog.meta.yearsFor(_subject ?? '').isEmpty) &&
      _questionCount > 0 &&
      _timeMinutes > 0 &&
      (_includeNss || _includeNonNss);

  void _selectSubject(String subject) {
    setState(() {
      _subject = subject;
      _topics.clear();
      _publishers
        ..clear()
        ..addAll(_publisherOptionsFor(subject));
      _difficulties
        ..clear()
        ..addAll(_difficultyOptionsFor(subject));
      _years
        ..clear()
        ..addAll(widget.catalog.meta.yearsFor(subject));
      _questions = const [];
      _error = null;
      if (_titleController.text.trim().isEmpty) {
        _titleController.text = '${widget.catalog.meta.label(subject)} practice';
      }
    });
  }

  List<String> _publisherOptionsFor(String subject) => widget.catalog.data
      .packagesFor(subject)
      .map((package) => package.publisherCode)
      .where((code) => code.isNotEmpty)
      .toSet()
      .toList(growable: false);

  List<int> _difficultyOptionsFor(String subject) {
    final values = <int>{};
    for (final package in widget.catalog.data.packagesFor(subject)) {
      for (final topic in package.topicDifficultyCounts.values) {
        values.addAll(topic.keys);
      }
    }
    return values.toList(growable: false)..sort();
  }

  Map<String, List<String>> _criteria() {
    final subject = _subject!;
    // OQB always serializes the selected publishers, even when that means
    // every available publisher. It also serializes nss=[1,0] when both are
    // enabled; difficulty/year are omitted only when every option is selected.
    final criteria = <String, List<String>>{
      'publisher_code': _publishers.toList(growable: false)..sort(),
      'subject_code': [subject],
      'topic_code': _topics.toList(growable: false)..sort(),
      'lang': [_language],
    };
    if (_difficulties.length != _difficultyOptions.length) {
      criteria['difficulty_code'] = [
        for (final value in _difficulties.toList(growable: false)..sort()) '$value',
      ];
    }
    criteria['nss'] = [
      if (_includeNss) '1',
      if (_includeNonNss) '0',
    ];
    if (_excludeAttempted) {
      criteria['attempted not'] = ['1'];
    }
    final allYears = widget.catalog.meta.yearsFor(subject);
    if (_years.length != allYears.length) {
      criteria['year'] = [
        for (final year in _years.toList(growable: false)..sort()) '$year',
      ];
    }
    return criteria;
  }

  Future<void> _search() async {
    if (!_canSearch) return;
    setState(() {
      _searching = true;
      _error = null;
      _questions = const [];
    });
    try {
      final criteria = _criteria();
      if (_source == 'incorrect') {
        // Observed OQB first loads every incorrect qcode with with_content,
        // then applies the composer filters plus criteria[qcode][].
        final incorrect = await widget.repository.searchQuestions(
          {
            'subject_code': [_subject!],
            'is_correct not': ['1'],
          },
          withContent: true,
        );
        final qcodes = [
          for (final question in incorrect)
            if (question.qcode.isNotEmpty) question.qcode,
        ].toSet().toList(growable: false);
        if (qcodes.isEmpty) {
          throw StateError('No incorrect questions found.');
        }
        criteria['qcode'] = qcodes;
      } else if (_source == 'tagged') {
        final rows = await widget.repository.getQuestionTags();
        final qcodes = [
          for (final row in rows)
            if (asString(row['qcode']).isNotEmpty) asString(row['qcode']),
        ];
        if (qcodes.isEmpty) {
          throw StateError('No tagged questions found.');
        }
        criteria['qcode'] = qcodes;
      }
      // OQB first performs a count-only search, then repeats the same criteria
      // with opts[limit]. The count is validation/UI feedback; the rows are
      // what save_paper consumes.
      await widget.repository.countQuestions(criteria);
      final questions = await widget.repository.searchQuestions(
        criteria,
        limit: _questionCount,
        random: true,
      );
      if (!mounted) return;
      final suggestedSeconds = questions.fold<int>(
        0,
        (sum, question) => sum + question.suggestedTimeSeconds,
      );
      if (suggestedSeconds > 0) {
        _minutesController.text = '${(suggestedSeconds / 60).ceil()}';
      }
      setState(() {
        _questions = questions;
        if (questions.isEmpty) {
          _error = 'No questions match these filters.';
        } else if (questions.length < _questionCount) {
          _error = 'Only ${questions.length} question(s) match these filters.';
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _save() async {
    if (_questions.isEmpty || _saving) return;
    final title = _titleController.text.trim().isEmpty
        ? '${widget.catalog.meta.label(_subject ?? '')} practice'
        : _titleController.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final paper = await widget.repository.savePaper(
        subjectCode: _subject!,
        title: title,
        modeReview: _mode,
        timeAllowedSeconds: _timeMinutes * 60,
        questionIds: [for (final question in _questions) question.id],
      );
      if (!mounted) return;
      Navigator.of(context).pop(paper);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subjects = widget.catalog.data.subjects;
    return Scaffold(
      appBar: AppBar(
        title: const Text('New paper'),
        actions: [
          if (_saving)
            const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final content = [
              Expanded(flex: wide ? 5 : 0, child: _buildFilters(context)),
              if (wide) const VerticalDivider(width: 1),
              Expanded(flex: wide ? 4 : 0, child: _buildPreview(context)),
            ];
            if (wide) return Row(children: content);
            return ListView(
              children: [
                SizedBox(height: 620, child: _buildFilters(context)),
                const Divider(height: 1),
                SizedBox(height: 520, child: _buildPreview(context)),
              ],
            );
          },
        ),
      ),
      bottomNavigationBar: subjects.isEmpty
          ? const SizedBox(height: 56, child: Center(child: Text('No question banks loaded')))
          : null,
    );
  }

  Widget _buildFilters(BuildContext context) {
    final text = context.kilnText;
    final topicCounts = _topicCounts;
    final topics = topicCounts.keys.toList(growable: false)..sort();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      children: [
        Text('Create assessment', style: text.headline),
        const SizedBox(height: 6),
        Text(
          'Choose the same filters as OQB, preview the randomly selected questions, then publish the paper without opening the website.',
          style: text.caption,
        ),
        const SizedBox(height: 20),
        DropdownButtonFormField<String>(
          initialValue: _subject,
          decoration: const InputDecoration(labelText: 'Subject'),
          items: [
            for (final subject in widget.catalog.data.subjects)
              DropdownMenuItem(
                value: subject,
                child: Text(widget.catalog.meta.label(subject)),
              ),
          ],
          onChanged: _saving ? null : (value) => value == null ? null : _selectSubject(value),
        ),
        const SizedBox(height: 16),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'new', label: Text('New')),
            ButtonSegment(value: 'incorrect', label: Text('Incorrect')),
            ButtonSegment(value: 'tagged', label: Text('Tagged')),
          ],
          selected: {_source},
          onSelectionChanged: _saving
              ? null
              : (values) => setState(() {
                    _source = values.first;
                    _questions = const [];
                  }),
        ),
        const SizedBox(height: 16),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'test', icon: Icon(Icons.fact_check_outlined), label: Text('Test')),
            ButtonSegment(value: 'exercise', icon: Icon(Icons.edit_note), label: Text('Exercise')),
            ButtonSegment(value: 'study', icon: Icon(Icons.menu_book_outlined), label: Text('Study')),
          ],
          selected: {_mode},
          onSelectionChanged: _saving
              ? null
              : (values) => setState(() {
                    _mode = values.first;
                    _questions = const [];
                  }),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _titleController,
          decoration: const InputDecoration(labelText: 'Paper title'),
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _countController,
                decoration: const InputDecoration(labelText: 'Questions'),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() => _questions = const []),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _minutesController,
                decoration: const InputDecoration(labelText: 'Minutes'),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text('Topics', style: text.title),
        const SizedBox(height: 4),
        Text('${_topics.length} of ${topics.length} selected', style: text.caption),
        const SizedBox(height: 8),
        for (final topic in topics)
          CheckboxListTile(
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            value: _topics.contains(topic),
            onChanged: _saving
                ? null
                : (selected) => setState(() {
                      if (selected == true) {
                        _topics.add(topic);
                      } else {
                        _topics.remove(topic);
                      }
                      _questions = const [];
                    }),
            title: Text(widget.catalog.meta.label(topic), maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text('${topicCounts[topic] ?? 0} questions'),
          ),
        const SizedBox(height: 16),
        _FilterSection(
          title: 'Publishers',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final publisher in _publisherOptions)
                FilterChip(
                  selected: _publishers.contains(publisher),
                  label: Text(widget.catalog.meta.label(publisher)),
                  onSelected: _saving
                      ? null
                      : (selected) => setState(() {
                            if (selected) {
                              _publishers.add(publisher);
                            } else {
                              _publishers.remove(publisher);
                            }
                            _questions = const [];
                          }),
                ),
            ],
          ),
        ),
        _FilterSection(
          title: 'Difficulty',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final difficulty in _difficultyOptions)
                FilterChip(
                  selected: _difficulties.contains(difficulty),
                  label: Text(widget.catalog.meta.difficulty(difficulty)),
                  onSelected: _saving
                      ? null
                      : (selected) => setState(() {
                            if (selected) {
                              _difficulties.add(difficulty);
                            } else {
                              _difficulties.remove(difficulty);
                            }
                            _questions = const [];
                          }),
                ),
            ],
          ),
        ),
        _FilterSection(
          title: 'Years',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final year in widget.catalog.meta.yearsFor(_subject ?? ''))
                FilterChip(
                  selected: _years.contains(year),
                  label: Text('$year'),
                  onSelected: _saving
                      ? null
                      : (selected) => setState(() {
                            if (selected) {
                              _years.add(year);
                            } else {
                              _years.remove(year);
                            }
                            _questions = const [];
                          }),
                ),
            ],
          ),
        ),
        _FilterSection(
          title: 'Language',
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'zh', label: Text('中文')),
              ButtonSegment(value: 'en', label: Text('English')),
            ],
            selected: {_language},
            onSelectionChanged: _saving
                ? null
                : (values) => setState(() {
                      _language = values.first;
                      _questions = const [];
                    }),
          ),
        ),
        _FilterSection(
          title: 'More choices',
          child: Column(
            children: [
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('New senior secondary'),
                value: _includeNss,
                onChanged: _saving ? null : (value) => setState(() { _includeNss = value; _questions = const []; }),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Non-new senior secondary'),
                value: _includeNonNss,
                onChanged: _saving ? null : (value) => setState(() { _includeNonNss = value; _questions = const []; }),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Exclude attempted questions'),
                subtitle: const Text('Uses OQB correctness exclusion once available'),
                value: _excludeAttempted,
                onChanged: _saving ? null : (value) => setState(() { _excludeAttempted = value; _questions = const []; }),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPreview(BuildContext context) {
    final k = context.kiln;
    final text = context.kilnText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Text('Selected questions', style: text.title),
              FilledButton.icon(
                onPressed: _canSearch ? _search : null,
                style: kilnAccentButtonStyle(k),
                icon: _searching
                    ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.shuffle, size: 18),
                label: Text(_questions.isEmpty ? 'Find questions' : 'Shuffle again'),
              ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: KilnBanner(
              danger: true,
              icon: Icons.error_outline,
              title: 'Composer needs attention',
              message: '$_error',
            ),
          ),
        Expanded(
          child: _questions.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      _canSearch
                          ? 'Find questions to preview this paper.'
                          : 'Select at least one topic and enter the paper length.',
                      textAlign: TextAlign.center,
                      style: text.caption,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  itemCount: _questions.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final question = _questions[index];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(radius: 15, child: Text('${index + 1}', style: text.caption)),
                      title: Text(question.displayTitle, maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text([
                        if (question.qcode.isNotEmpty) question.qcode,
                        if (question.year.isNotEmpty) question.year,
                        if (question.difficultyCode > 0) widget.catalog.meta.difficulty(question.difficultyCode),
                        if (question.publisherCode.isNotEmpty) widget.catalog.meta.label(question.publisherCode),
                      ].join(' · ')),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: FilledButton.icon(
              onPressed: _questions.isEmpty || _saving ? null : _save,
              icon: _saving
                  ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.publish),
              label: Text(_saving ? 'Creating…' : 'Create paper'),
            ),
          ),
        ),
      ],
    );
  }
}

class _FilterSection extends StatelessWidget {
  const _FilterSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: context.kilnText.label),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}
