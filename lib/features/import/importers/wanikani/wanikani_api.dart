import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models/import_result.dart';

/// One HTTP response from WaniKani. The body is parsed and then dropped.
class WaniKaniHttpResult {
  const WaniKaniHttpResult({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

/// Reads WaniKani pages. The token belongs in the Authorization header only.
abstract class WaniKaniTransport {
  const WaniKaniTransport();

  Future<WaniKaniHttpResult> get(Uri uri, {required String token});
}

/// GET client for api.wanikani.com. Redirects are refused so the token
/// cannot be forwarded to another host. Nothing is logged.
class HttpWaniKaniTransport extends WaniKaniTransport {
  HttpWaniKaniTransport(this._client);

  final http.Client _client;

  @override
  Future<WaniKaniHttpResult> get(Uri uri, {required String token}) async {
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers.addAll({
        'Authorization': 'Bearer $token',
        'Wanikani-Revision': WaniKaniApi.revision,
        'Accept': 'application/json',
      });
    final streamed = await _client.send(request);
    final response = await http.Response.fromStream(streamed);
    return WaniKaniHttpResult(
      statusCode: response.statusCode,
      body: response.body,
    );
  }
}

/// Downloads the user's kanji assignments, the matching subjects, and
/// review statistics. Vocabulary and radicals are not requested.
///
/// The returned map is the shape [WaniKaniParser] already accepts. The token
/// is not part of that map.
class WaniKaniApi {
  const WaniKaniApi({
    this.transport,
    this.idBatchSize = 100,
    this.maxPages = 40,
  });

  static const host = 'api.wanikani.com';
  static const revision = '20170710';

  /// When set, this transport is used and left open. Otherwise a client is
  /// created for the download and closed before the method returns.
  final WaniKaniTransport? transport;

  /// How many subject ids go in one subjects request.
  final int idBatchSize;

  /// Pages read from one collection before the download stops.
  final int maxPages;

  Future<Map<String, Object?>> download(String token) async {
    final existing = transport;
    if (existing != null) return _collect(existing, token);
    final client = http.Client();
    try {
      return await _collect(HttpWaniKaniTransport(client), token);
    } finally {
      client.close();
    }
  }

  Future<Map<String, Object?>> _collect(
    WaniKaniTransport transport,
    String token,
  ) async {
    final assignments = await _pages(
      transport,
      token,
      _uri('/v2/assignments', {'subject_types': 'kanji', 'per_page': '1000'}),
    );
    final ids = _subjectIds(assignments);
    final subjects = <Object?>[];
    final batchSize = idBatchSize < 1 ? 1 : idBatchSize;
    for (var start = 0; start < ids.length; start += batchSize) {
      final end = start + batchSize > ids.length
          ? ids.length
          : start + batchSize;
      subjects.addAll(
        await _pages(
          transport,
          token,
          _uri('/v2/subjects', {
            'types': 'kanji',
            'ids': ids.sublist(start, end).join(','),
          }),
        ),
      );
    }
    final statistics = ids.isEmpty
        ? const <Object?>[]
        : await _pages(
            transport,
            token,
            _uri('/v2/review_statistics', {
              'subject_types': 'kanji',
              'per_page': '1000',
            }),
          );
    return {
      'subjects': subjects,
      'assignments': assignments,
      'review_statistics': statistics,
    };
  }

  Future<List<Object?>> _pages(
    WaniKaniTransport transport,
    String token,
    Uri first,
  ) async {
    final records = <Object?>[];
    final seen = <String>{};
    var uri = first;
    final pageLimit = maxPages < 1 ? 1 : maxPages;
    for (var page = 0; page < pageLimit; page++) {
      if (!seen.add(uri.toString())) {
        throw const ImportException(
          "WaniKani returned a page this app won't open.",
        );
      }
      _requireApi(uri);
      final decoded = _decode(await _send(transport, token, uri));
      records.addAll(_records(decoded));
      final next = _next(decoded);
      if (next == null) return records;
      uri = next;
    }
    throw const ImportException(
      'WaniKani returned more pages than this app will read.',
    );
  }

  Future<WaniKaniHttpResult> _send(
    WaniKaniTransport transport,
    String token,
    Uri uri,
  ) async {
    try {
      final result = await transport
          .get(uri, token: token)
          .timeout(const Duration(seconds: 20));
      if (result.statusCode == 200) return result;
      throw _status(result.statusCode);
    } on ImportException {
      rethrow;
    } on TimeoutException {
      throw const ImportException(
        "Couldn't reach WaniKani. Check your connection and try again.",
      );
    } catch (_) {
      throw const ImportException(
        "Couldn't reach WaniKani. Check your connection and try again.",
      );
    }
  }

  static Uri _uri(String path, Map<String, String> query) {
    return Uri.https(host, path, query);
  }
}

Map<String, dynamic> _decode(WaniKaniHttpResult result) {
  Object? decoded;
  try {
    decoded = jsonDecode(result.body);
  } on FormatException {
    throw const ImportException(
      "WaniKani returned something this app couldn't read.",
    );
  }
  if (decoded is! Map) {
    throw const ImportException(
      "WaniKani returned something this app couldn't read.",
    );
  }
  return decoded.map((key, value) => MapEntry(key.toString(), value));
}

List<Object?> _records(Map<String, dynamic> page) {
  final data = page['data'];
  final object = page['object']?.toString();
  if (data is List && (object == 'collection' || page.containsKey('pages'))) {
    return data;
  }
  throw const ImportException(
    "WaniKani returned something this app couldn't read.",
  );
}

Uri? _next(Map<String, dynamic> page) {
  final pages = page['pages'];
  if (pages is! Map) return null;
  final raw = pages['next_url'];
  if (raw == null) return null;
  final uri = Uri.tryParse(raw.toString());
  if (uri == null) {
    throw const ImportException(
      "WaniKani returned a page this app won't open.",
    );
  }
  _requireApi(uri);
  return uri;
}

void _requireApi(Uri uri) {
  final allowed =
      uri.scheme == 'https' &&
      uri.host == WaniKaniApi.host &&
      uri.userInfo.isEmpty &&
      uri.path.startsWith('/v2/');
  if (!allowed) {
    throw const ImportException(
      "WaniKani returned a page this app won't open.",
    );
  }
}

List<String> _subjectIds(List<Object?> assignments) {
  final ids = <String>[];
  final seen = <String>{};
  for (final item in assignments) {
    if (item is! Map) continue;
    final data = item['data'];
    final source = data is Map ? data : item;
    final raw = source['subject_id'];
    final id = raw is int
        ? raw.toString()
        : raw is String && RegExp(r'^\d+$').hasMatch(raw)
        ? raw
        : null;
    if (id == null || !seen.add(id)) continue;
    ids.add(id);
  }
  return ids;
}

ImportException _status(int code) {
  if (code == 401 || code == 403) {
    return const ImportException(
      "WaniKani didn't accept that token. Check it under Settings → API Tokens and paste it again.",
    );
  }
  if (code == 429) {
    return const ImportException(
      'WaniKani asked for a short wait. Try again in a minute.',
    );
  }
  if (code >= 300 && code < 400) {
    return const ImportException(
      "WaniKani returned a page this app won't open.",
    );
  }
  return const ImportException(
    "WaniKani couldn't return your progress. Try again.",
  );
}
