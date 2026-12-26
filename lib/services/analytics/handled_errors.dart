import 'package:flutter/foundation.dart';

/// Receives the kind of a failure the app recovered from.
typedef HandledErrorSink =
    void Function(String where, String errorType, StackTrace stack);

/// Failures the app caught and worked around, so they are not invisible.
///
/// Only the type of the error is passed on. Its message is not: a parse error
/// quotes the text it failed on, which here is the learner's study data.
class HandledErrors {
  HandledErrors._();

  /// Set once crash reporting has started. Null drops the report.
  static HandledErrorSink? sink;

  static void report(String where, Object error, StackTrace stack) {
    if (kDebugMode) debugPrint('$where failed: ${error.runtimeType}');
    try {
      sink?.call(where, '${error.runtimeType}', stack);
    } catch (_) {
      // Reporting must not turn a handled failure into a new one.
    }
  }
}
