import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';

import 'experiments.dart';

/// Experiment values from Firebase Remote Config, which is also what Firebase
/// A/B Testing sets.
class RemoteConfigSource implements ExperimentSource {
  RemoteConfigSource({FirebaseRemoteConfig? config})
    : _config = config ?? FirebaseRemoteConfig.instance;

  final FirebaseRemoteConfig _config;

  @override
  Future<void> load() async {
    await _config.setConfigSettings(
      RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 10),
        minimumFetchInterval: kDebugMode
            ? Duration.zero
            : const Duration(hours: 12),
      ),
    );
    await _config.ensureInitialized();
    try {
      await _config.fetchAndActivate();
    } catch (_) {
      // Offline. Values from an earlier launch still count.
    }
  }

  @override
  String? read(String key) {
    final value = _config.getValue(key);
    return value.source == ValueSource.valueRemote ? value.asString() : null;
  }
}
