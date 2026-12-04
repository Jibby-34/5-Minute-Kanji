enum KanjiProgressStatus { notEncountered, learning, mastered, tricky }

extension KanjiProgressStatusX on KanjiProgressStatus {
  String get label => switch (this) {
    KanjiProgressStatus.notEncountered => 'Not encountered',
    KanjiProgressStatus.learning => 'Learning',
    KanjiProgressStatus.mastered => 'Mastered',
    KanjiProgressStatus.tricky => 'Tricky',
  };
}
