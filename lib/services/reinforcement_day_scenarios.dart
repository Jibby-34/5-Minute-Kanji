/// Sample queues for the Reinforcement Day debugger.
///
/// Each list is a set of recall probabilities on the FSRS retrievability
/// scale (0.90 when a card is exactly due). The debugger evaluates them with
/// the production diagnosis and does not read or write cards.
enum ReinforcementDiagnosticSource {
  liveQueue,
  healthy,
  lowAverage,
  fragileTail,
  borderline,
  smallQueue,
  empty;

  String get label => switch (this) {
    ReinforcementDiagnosticSource.liveQueue => 'Live queue',
    ReinforcementDiagnosticSource.healthy => 'Healthy queue',
    ReinforcementDiagnosticSource.lowAverage => 'Low average',
    ReinforcementDiagnosticSource.fragileTail => 'Fragile tail',
    ReinforcementDiagnosticSource.borderline => 'Borderline queue',
    ReinforcementDiagnosticSource.smallQueue => 'Small queue',
    ReinforcementDiagnosticSource.empty => 'Empty queue',
  };

  String get detail => switch (this) {
    ReinforcementDiagnosticSource.liveQueue =>
      'Cards due today, read from this device.',
    ReinforcementDiagnosticSource.healthy => '20 cards at 0.970.',
    ReinforcementDiagnosticSource.lowAverage => '20 cards at 0.931.',
    ReinforcementDiagnosticSource.fragileTail =>
      '6 cards at 0.854 and 14 cards at 0.970.',
    ReinforcementDiagnosticSource.borderline =>
      '5 cards at 0.876 and 15 cards at 0.961.',
    ReinforcementDiagnosticSource.smallQueue => '5 cards at 0.825.',
    ReinforcementDiagnosticSource.empty => 'No cards.',
  };

  bool get simulation => this != ReinforcementDiagnosticSource.liveQueue;

  /// Deterministic probabilities for a simulation.
  ///
  /// The live queue has none of its own; the debugger supplies those from
  /// the device.
  List<double> get probabilities => switch (this) {
    ReinforcementDiagnosticSource.liveQueue => const [],
    ReinforcementDiagnosticSource.healthy => _filled(20, 0.970),
    ReinforcementDiagnosticSource.lowAverage => _filled(20, 0.931),
    ReinforcementDiagnosticSource.fragileTail => [
      ..._filled(6, 0.854),
      ..._filled(14, 0.970),
    ],
    ReinforcementDiagnosticSource.borderline => [
      ..._filled(5, 0.876),
      ..._filled(15, 0.961),
    ],
    ReinforcementDiagnosticSource.smallQueue => _filled(5, 0.825),
    ReinforcementDiagnosticSource.empty => const [],
  };
}

List<double> _filled(int count, double probability) {
  return List<double>.filled(count, probability);
}
