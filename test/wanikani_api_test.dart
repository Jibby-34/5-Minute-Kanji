import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:fiveminutekanji/features/import/importers/wanikani/wanikani_api.dart';
import 'package:fiveminutekanji/features/import/importers/wanikani/wanikani_importer.dart';
import 'package:fiveminutekanji/features/import/models/import_result.dart';

void main() {
  const token = 'secret-token-value';

  test(
    'kanji assignments are downloaded and other hosts are refused',
    () async {
      final calls = <Uri>[];
      final transport = _Script((uri, sentToken) async {
        calls.add(uri);
        expect(sentToken, token);
        expect(uri.query, isNot(contains(token)));
        if (uri.path == '/v2/assignments' &&
            !uri.query.contains('page_after_id')) {
          return _ok(
            _collection([
              _assignment(440, stage: 5),
              _assignment(441, stage: 2),
            ], next: 'https://api.wanikani.com/v2/assignments?page_after_id=9'),
          );
        }
        if (uri.path == '/v2/assignments') {
          return _ok(_collection([_assignment(442, stage: 9, burned: true)]));
        }
        if (uri.path == '/v2/subjects') {
          expect(uri.queryParameters['ids'], '440,441,442');
          expect(uri.queryParameters['types'], 'kanji');
          return _ok(
            _collection([
              _subject(440, '日'),
              _subject(441, '月'),
              _subject(442, '語'),
            ]),
          );
        }
        if (uri.path == '/v2/review_statistics') {
          return _ok(
            _collection([
              {
                'object': 'review_statistic',
                'data': {
                  'subject_id': 440,
                  'subject_type': 'kanji',
                  'meaning_correct': 4,
                  'meaning_incorrect': 1,
                },
              },
            ]),
          );
        }
        return _ok(_collection(const []));
      });

      final batch = await WaniKaniImporter(
        api: WaniKaniApi(transport: transport),
      ).fetchApi('  $token  ');

      expect(batch.kanji.map((item) => item.character), ['日', '月', '語']);
      expect(batch.kanji.first.srsStage, 5);
      expect(batch.kanji.first.reviewCount, 5);
      expect(batch.kanji.first.dueAt, DateTime.utc(2026, 12, 20));
      expect(batch.kanji.last.isBurned, isTrue);
      expect(calls.every((uri) => uri.host == 'api.wanikani.com'), isTrue);
    },
  );

  test('a next page on another host is not requested', () async {
    final calls = <Uri>[];
    final transport = _Script((uri, _) async {
      calls.add(uri);
      return _ok(
        _collection([
          _assignment(440, stage: 1),
        ], next: 'https://evil.example/v2/assignments'),
      );
    });

    await expectLater(
      WaniKaniApi(transport: transport).download(token),
      throwsA(
        isA<ImportException>().having(
          (error) => error.message,
          'message',
          "WaniKani returned a page this app won't open.",
        ),
      ),
    );
    expect(calls, hasLength(1));
    expect(calls.single.host, 'api.wanikani.com');
  });

  test(
    'a rejected token is reported without the token or response body',
    () async {
      final transport = _Script((uri, _) async {
        return WaniKaniHttpResult(
          statusCode: 401,
          body: '{"error":"bad $token"}',
        );
      });

      late ImportException error;
      try {
        await WaniKaniApi(transport: transport).download(token);
      } on ImportException catch (caught) {
        error = caught;
      }
      expect(error.message, contains("didn't accept that token"));
      expect(error.message, isNot(contains(token)));
      expect(error.message, isNot(contains('bad ')));
    },
  );

  test(
    'an account with no kanji assignments does not fetch subjects',
    () async {
      final calls = <String>[];
      final transport = _Script((uri, _) async {
        calls.add(uri.path);
        return _ok(_collection(const []));
      });

      final payload = await WaniKaniApi(transport: transport).download(token);

      expect(calls, ['/v2/assignments']);
      expect(payload['subjects'], isEmpty);
      expect(payload['assignments'], isEmpty);
      expect(payload['review_statistics'], isEmpty);
    },
  );

  test('subject ids are requested in batches', () async {
    final subjectCalls = <String>[];
    final transport = _Script((uri, _) async {
      if (uri.path == '/v2/assignments') {
        return _ok(
          _collection([
            _assignment(1, stage: 1),
            _assignment(2, stage: 1),
            _assignment(3, stage: 1),
          ]),
        );
      }
      if (uri.path == '/v2/subjects') {
        subjectCalls.add(uri.queryParameters['ids']!);
        final ids = uri.queryParameters['ids']!.split(',');
        return _ok(
          _collection([for (final id in ids) _subject(int.parse(id), '日')]),
        );
      }
      return _ok(_collection(const []));
    });

    await WaniKaniApi(transport: transport, idBatchSize: 2).download(token);

    expect(subjectCalls, ['1,2', '3']);
  });

  test('a repeating next page stops the download', () async {
    final transport = _Script((uri, _) async {
      return _ok(_collection(const [], next: uri.toString()));
    });

    expect(
      () => WaniKaniApi(transport: transport).download(token),
      throwsA(
        isA<ImportException>().having(
          (error) => error.message,
          'message',
          "WaniKani returned a page this app won't open.",
        ),
      ),
    );
  });

  test('too many pages stop the download', () async {
    var page = 0;
    final transport = _Script((uri, _) async {
      page++;
      return _ok(
        _collection(
          const [],
          next: 'https://api.wanikani.com/v2/assignments?page_after_id=$page',
        ),
      );
    });

    expect(
      () => WaniKaniApi(transport: transport, maxPages: 2).download(token),
      throwsA(
        isA<ImportException>().having(
          (error) => error.message,
          'message',
          'WaniKani returned more pages than this app will read.',
        ),
      ),
    );
  });

  test('a token with a line break is refused before any request', () async {
    var calls = 0;
    final transport = _Script((uri, _) async {
      calls++;
      return _ok(_collection(const []));
    });

    expect(
      () => WaniKaniImporter(
        api: WaniKaniApi(transport: transport),
      ).fetchApi('abc\n$token'),
      throwsA(
        isA<ImportException>().having(
          (error) => error.message,
          'message',
          isNot(contains(token)),
        ),
      ),
    );
    expect(calls, 0);
  });

  test(
    'the HTTP client sends the token as a header and does not follow redirects',
    () async {
      final client = MockClient((request) async {
        expect(request.followRedirects, isFalse);
        expect(request.headers['Authorization'], 'Bearer $token');
        expect(request.url.host, 'api.wanikani.com');
        expect(request.url.query, isNot(contains(token)));
        expect(request.headers['Wanikani-Revision'], WaniKaniApi.revision);
        return http.Response(jsonEncode(_collection(const [])), 200);
      });

      final payload = await WaniKaniApi(
        transport: HttpWaniKaniTransport(client),
      ).download(token);

      expect(payload['assignments'], isEmpty);
    },
  );
}

class _Script extends WaniKaniTransport {
  _Script(this._onGet);

  final Future<WaniKaniHttpResult> Function(Uri uri, String token) _onGet;

  @override
  Future<WaniKaniHttpResult> get(Uri uri, {required String token}) {
    return _onGet(uri, token);
  }
}

WaniKaniHttpResult _ok(Object body) {
  return WaniKaniHttpResult(statusCode: 200, body: jsonEncode(body));
}

Map<String, Object?> _collection(List<Object?> data, {String? next}) {
  return {
    'object': 'collection',
    'pages': {'per_page': 1000, 'next_url': next, 'previous_url': null},
    'total_count': data.length,
    'data': data,
  };
}

Map<String, Object?> _assignment(
  int subjectId, {
  required int stage,
  bool burned = false,
}) {
  return {
    'id': subjectId + 1000,
    'object': 'assignment',
    'data': {
      'subject_id': subjectId,
      'subject_type': 'kanji',
      'srs_stage': stage,
      'started_at': '2020-01-01T00:00:00.000Z',
      'passed_at': stage >= 5 ? '2020-06-01T00:00:00.000Z' : null,
      'burned_at': burned ? '2024-01-01T00:00:00.000Z' : null,
      'available_at': burned ? null : '2026-12-20T00:00:00.000Z',
    },
  };
}

Map<String, Object?> _subject(int id, String character) {
  return {
    'id': id,
    'object': 'kanji',
    'data': {'characters': character},
  };
}
