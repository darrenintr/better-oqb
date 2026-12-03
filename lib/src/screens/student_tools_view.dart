import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../controllers/catalog_controller.dart';
import '../models/oqb_json.dart';
import '../services/oqb_repository.dart';

/// Native replacement for the student account/report pages that OQB exposes
/// through its Options menu and report routes.
class StudentToolsScreen extends StatefulWidget {
  const StudentToolsScreen({
    super.key,
    required this.repository,
    required this.catalog,
    this.initialIndex = 0,
  });

  final OqbRepository repository;
  final CatalogController catalog;
  final int initialIndex;

  @override
  State<StudentToolsScreen> createState() => _StudentToolsScreenState();
}

class _StudentToolsScreenState extends State<StudentToolsScreen> {
  late int _index = widget.initialIndex;

  @override
  Widget build(BuildContext context) {
    const tabs = [
      ('Reports', Icons.query_stats_outlined),
      ('Packages', Icons.inventory_2_outlined),
      ('Tags', Icons.bookmark_outline),
      ('Media', Icons.play_circle_outline),
    ];
    final views = [
      ProgressReportView(repository: widget.repository, catalog: widget.catalog),
      PackageActivationView(repository: widget.repository),
      QuestionTagsView(repository: widget.repository),
      MediaLibraryView(repository: widget.repository),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(tabs[_index].$1)),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 800;
          final content = SafeArea(child: views[_index]);
          if (!wide) {
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: SegmentedButton<int>(
                    segments: [
                      for (var i = 0; i < tabs.length; i++)
                        ButtonSegment(value: i, icon: Icon(tabs[i].$2), label: Text(tabs[i].$1)),
                    ],
                    selected: {_index},
                    onSelectionChanged: (values) => setState(() => _index = values.first),
                  ),
                ),
                Expanded(child: content),
              ],
            );
          }
          return Row(
            children: [
              NavigationRail(
                selectedIndex: _index,
                onDestinationSelected: (value) => setState(() => _index = value),
                labelType: NavigationRailLabelType.all,
                destinations: [
                  for (final tab in tabs)
                    NavigationRailDestination(icon: Icon(tab.$2), label: Text(tab.$1)),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: content),
            ],
          );
        },
      ),
    );
  }
}

class ProgressReportView extends StatefulWidget {
  const ProgressReportView({super.key, required this.repository, required this.catalog});

  final OqbRepository repository;
  final CatalogController catalog;

  @override
  State<ProgressReportView> createState() => _ProgressReportViewState();
}

class _ProgressReportViewState extends State<ProgressReportView> {
  final Set<int> _selectedTrialIds = {};
  bool _loading = false;
  Object? _error;
  List<Map<String, dynamic>> _rows = const [];

  List<int> get _trialIds {
    final result = <int>[];
    for (final papers in widget.catalog.data.submittedPapersBySubject.values) {
      for (final paper in papers) {
        final id = paper.trialId;
        if (id != null && id > 0 && !result.contains(id)) result.add(id);
      }
    }
    return result;
  }

  Future<void> _load() async {
    final ids = _selectedTrialIds.isEmpty ? _trialIds : _selectedTrialIds.toList();
    if (ids.isEmpty) {
      setState(() => _error = 'No submitted assessments are available yet.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.repository.getMyProgress(ids);
      if (mounted) setState(() => _rows = rows);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final papers = [
      for (final entry in widget.catalog.data.submittedPapersBySubject.entries)
        for (final paper in entry.value)
          if (paper.trialId != null) paper,
    ];
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text('Student progress report', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(
          'Select submitted assessments, then generate the same progress report OQB builds with get_my_progress.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        for (final paper in papers)
          CheckboxListTile(
            value: _selectedTrialIds.contains(paper.trialId),
            onChanged: _loading
                ? null
                : (checked) => setState(() {
                      if (checked == true) {
                        _selectedTrialIds.add(paper.trialId!);
                      } else {
                        _selectedTrialIds.remove(paper.trialId);
                      }
                    }),
            title: Text(paper.title),
            subtitle: Text('${paper.numQuestions} questions · trial ${paper.trialId}'),
          ),
        if (papers.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('No submitted assessments found. Submit a paper first.'),
            ),
          ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _loading ? null : _load,
          icon: _loading
              ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.query_stats),
          label: Text(_selectedTrialIds.isEmpty ? 'Generate for all' : 'Generate selected'),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('Could not load report: $_error', style: TextStyle(color: theme.colorScheme.error)),
          ),
        const SizedBox(height: 20),
        for (final row in _rows) ...[
          Card(
            child: ListTile(
              title: Text(asString(row['title'])),
              subtitle: Text(
                'Submitted ${asString(row['time_submitted'])} · rank ${asInt(row['ranking'])} · time ${asInt(row['time_spent'])}s',
              ),
              trailing: Text(
                '${asInt(row['score'])}/${asInt(row['score_full'])}',
                style: theme.textTheme.titleLarge,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class PackageActivationView extends StatefulWidget {
  const PackageActivationView({super.key, required this.repository});

  final OqbRepository repository;

  @override
  State<PackageActivationView> createState() => _PackageActivationViewState();
}

class _PackageActivationViewState extends State<PackageActivationView> {
  final _keyController = TextEditingController();
  bool _loading = true;
  bool _activating = false;
  Object? _error;
  List<Map<String, dynamic>> _rows = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.repository.getSubscriptions();
      if (mounted) setState(() => _rows = rows);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _activate() async {
    final key = _keyController.text.trim();
    if (key.isEmpty || _activating) return;
    setState(() {
      _activating = true;
      _error = null;
    });
    try {
      await widget.repository.activateSubscription(key);
      _keyController.clear();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Package activated')));
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _activating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('My question packages', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 16),
          TextField(
            controller: _keyController,
            decoration: const InputDecoration(
              labelText: 'Activation key',
              hintText: 'Enter package key',
            ),
            onSubmitted: (_) => _activate(),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _activating ? null : _activate,
            icon: _activating
                ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.key),
            label: const Text('Activate'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('$_error', style: TextStyle(color: theme.colorScheme.error)),
            ),
          const SizedBox(height: 24),
          if (_loading) const Center(child: CircularProgressIndicator()),
          for (final row in _rows)
            Card(
              child: ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: Text(asString(asMap(row['package'])['title_zh']).isNotEmpty
                    ? asString(asMap(row['package'])['title_zh'])
                    : asString(asMap(row['package'])['title_en'])),
                subtitle: Text(
                  '${asString(asMap(row['package'])['subject_code'])} · ${asString(row['key_type'])}\n'
                  '${asString(row['time_effective']).isEmpty ? 'Effective immediately' : 'From ${asString(row['time_effective'])}'}'
                  '${asString(row['time_expire']).isEmpty ? '' : ' · until ${asString(row['time_expire'])}'}',
                ),
                isThreeLine: true,
              ),
            ),
          if (!_loading && _rows.isEmpty) const Text('No packages found.'),
        ],
      ),
    );
  }
}

class QuestionTagsView extends StatefulWidget {
  const QuestionTagsView({super.key, required this.repository});

  final OqbRepository repository;

  @override
  State<QuestionTagsView> createState() => _QuestionTagsViewState();
}

class _QuestionTagsViewState extends State<QuestionTagsView> {
  final _qcodeController = TextEditingController();
  final _tagsController = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  Object? _error;
  List<Map<String, dynamic>> _rows = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _qcodeController.dispose();
    _tagsController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.repository.getQuestionTags();
      if (mounted) setState(() => _rows = rows);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final qcode = _qcodeController.text.trim();
    final tags = _tagsController.text
        .split(RegExp(r'[,，\n]'))
        .map((tag) => tag.trim())
        .where((tag) => tag.isNotEmpty)
        .toList(growable: false);
    if (qcode.isEmpty || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.tagQuestions(qcodes: [qcode], tags: tags);
      _qcodeController.clear();
      _tagsController.clear();
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Question tags', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            'Tags are shared with OQB. Enter a question code and comma-separated tags; leaving tags empty removes existing tags.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _qcodeController,
            decoration: const InputDecoration(labelText: 'Question code', hintText: 'e.g. DSE2023M1Q01'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _tagsController,
            decoration: const InputDecoration(labelText: 'Tags', hintText: 'bookmark, revise'),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.bookmark_add_outlined),
            label: const Text('Save tags'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('$_error', style: TextStyle(color: theme.colorScheme.error)),
            ),
          const SizedBox(height: 24),
          if (_loading) const Center(child: CircularProgressIndicator()),
          for (final row in _rows)
            Card(
              child: ListTile(
                leading: const Icon(Icons.bookmark_outline),
                title: Text(asString(row['qcode'])),
                subtitle: Text(asString(row['tag'])),
              ),
            ),
          if (!_loading && _rows.isEmpty) const Text('No tagged questions yet.'),
        ],
      ),
    );
  }
}


class MediaLibraryView extends StatefulWidget {
  const MediaLibraryView({super.key, required this.repository});

  final OqbRepository repository;

  @override
  State<MediaLibraryView> createState() => _MediaLibraryViewState();
}

class _MediaLibraryViewState extends State<MediaLibraryView> {
  final _codeController = TextEditingController();
  bool _loading = true;
  bool _redeeming = false;
  Object? _error;
  String _jwt = '';
  List<Map<String, dynamic>> _playlist = const [];
  Map<String, dynamic> _userInfo = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _items(dynamic value) {
    if (value is List) {
      return [
        for (final row in value)
          if (row is Map) Map<String, dynamic>.from(row),
      ];
    }
    return const [];
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final jwt = await widget.repository.mediaServerJwt();
      if (jwt.isEmpty) throw StateError('OQB did not issue a media session token.');
      final data = await widget.repository.mediaGraphql(
        OqbRepository.mediaLoginQuery,
        {'jwt': jwt},
      );
      if (!mounted) return;
      setState(() {
        _jwt = jwt;
        _userInfo = asMap(data['userInfo']);
        _playlist = _items(data['playlist']);
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _redeem() async {
    final code = _codeController.text.trim();
    if (code.isEmpty || _redeeming) return;
    setState(() {
      _redeeming = true;
      _error = null;
    });
    try {
      final data = await widget.repository.mediaGraphql(
        OqbRepository.mediaRedeemMutation,
        {'code': code, 'jwt': _jwt, 'user_cookies': ''},
      );
      final redeem = asMap(data['redeem']);
      if (redeem.isEmpty) throw StateError('Invalid media activation code.');
      _codeController.clear();
      setState(() => _playlist = _items(redeem['playlist']));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Recording package activated')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _redeeming = false);
    }
  }

  String _mediaTitle(Map<String, dynamic> item) {
    final media = asMap(asMap(item['code'])['media']);
    final name = asMap(media['name']);
    return asString(name['zh']).isNotEmpty ? asString(name['zh']) : asString(name['en']);
  }

  String _mediaUrl(Map<String, dynamic> item) =>
      asString(asMap(asMap(item['code'])['media'])['url']);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Recording library', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            'Uses OQB’s authenticated media GraphQL session. Activate recording codes and open the linked recording without visiting /media/.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _codeController,
            decoration: const InputDecoration(labelText: 'Recording activation code'),
            onSubmitted: (_) => _redeem(),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _redeeming || _jwt.isEmpty ? null : _redeem,
            icon: const Icon(Icons.library_add_outlined),
            label: const Text('Activate recording'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('$_error', style: TextStyle(color: theme.colorScheme.error)),
            ),
          const SizedBox(height: 24),
          if (_loading) const Center(child: CircularProgressIndicator()),
          if (!_loading && _userInfo.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('Signed in · school ${asString(_userInfo['school_code'])}'),
            ),
          for (final item in _playlist)
            Card(
              child: ListTile(
                leading: const Icon(Icons.play_circle_outline),
                title: Text(_mediaTitle(item)),
                subtitle: Text(asString(asMap(item['code'])['code'])),
                trailing: const Icon(Icons.open_in_new),
                onTap: () {
                  final url = Uri.tryParse(_mediaUrl(item));
                  if (url != null) launchUrl(url, mode: LaunchMode.externalApplication);
                },
              ),
            ),
          if (!_loading && _playlist.isEmpty) const Text('No recording packages activated yet.'),
        ],
      ),
    );
  }
}
