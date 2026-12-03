import 'package:better_oqb/src/controllers/catalog_controller.dart';
import 'package:better_oqb/src/models/oqb_api_data.dart';
import 'package:better_oqb/src/screens/paper_composer_view.dart';
import 'package:better_oqb/src/services/oqb_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  OqbApiDataEvent packageEvent() => OqbApiDataEvent.fromJson({
        'path': '/api/get_usable_packages',
        'method': 'POST',
        'requestBody': '',
        'response': envelope([
          {
            'id': 16,
            'subject_code': 'econ',
            'publisher_code': 'HKEAA',
            'title_zh': '考評局經濟歷屆公開試試題',
            'access_type': ['school'],
            'stat': {
              'count_topic': {'econ_1': 76, 'econ_5': 60},
              'count_topic_difficulty': {
                'econ_1': {'1': 30, '2': 46},
                'econ_5': {'1': 16, '2': 35, '3': 9},
              },
            },
          },
        ]),
      });

  testWidgets('composer searches, previews and creates a paper natively', (tester) async {
    tester.view.physicalSize = const Size(1180, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    late FakeTransport transport;
    transport = FakeTransport((request) {
      switch (request.command) {
        case 'searchQuestions':
          return envelope([
            for (var i = 0; i < 5; i++)
              {
                'id': 500 + i,
                'qcode': 'Q$i',
                'description': 'Market question $i',
                'subject_code': 'econ',
                'publisher_code': 'HKEAA',
                'difficulty_code': 1,
                'year': '2020',
                'topic_code': ['econ_1'],
              },
          ]);
        case 'savePaper':
          return envelope({
            'id': 2734531,
            'subject_code': 'econ',
            'title': 'econ practice',
            'mode_review': 'test',
            'num_of_questions': 5,
            'time_allowed': 540,
          });
      }
      return envelope(null);
    });
    final catalog = CatalogController(OqbRepository(transport));
    addTearDown(catalog.dispose);
    catalog.observe(packageEvent());

    await tester.pumpWidget(MaterialApp(
      home: PaperComposerScreen(
        catalog: catalog,
        repository: OqbRepository(transport),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Create assessment'), findsOneWidget);
    await tester.tap(find.text('econ_1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find questions'));
    await tester.pumpAndSettle();

    final search = transport.commands('searchQuestions')
        .where((request) =>
          request.fields['opts[rand]'] == '1' &&
          request.fields['opts[count]'] != '1')
        .single;
    expect(search.fields['criteria[subject_code][0]'], 'econ');
    expect(search.fields['criteria[topic_code][0]'], 'econ_1');
    expect(search.fields['criteria[lang][0]'], 'zh');
    expect(search.fields['opts[rand]'], '1');
    expect(search.fields['opts[limit]'], '40');
    expect(find.text('Market question 0'), findsOneWidget);

    await tester.tap(find.text('Create paper'));
    await tester.pumpAndSettle();

    final save = transport.commands('savePaper').single;
    expect(save.fields['subject_code'], 'econ');
    expect(save.fields['mode_review'], 'test');
    expect(save.fields['time_allowed'], '540');
    expect(save.fields['paper_question[0][question_id]'], '500');
    expect(save.fields['paper_question[4][question_id]'], '504');
    expect(tester.takeException(), isNull);
  });
  testWidgets('composer lays out on phone and iPad portrait', (tester) async {
    for (final size in [const Size(360, 740), const Size(820, 1180)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final transport = FakeTransport((request) => envelope(null));
      final catalog = CatalogController(OqbRepository(transport));
      catalog.observe(packageEvent());
      await tester.pumpWidget(MaterialApp(
        home: PaperComposerScreen(
          catalog: catalog,
          repository: OqbRepository(transport),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Create assessment'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '$size');
      catalog.dispose();
    }
  });

}
