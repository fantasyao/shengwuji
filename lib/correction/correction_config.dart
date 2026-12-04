class CorrectionConfig {
  CorrectionConfig._();

  static const int contextWindowChars = 12;

  static const double relatedHitScore = 10;

  static const double conflictPenaltyScore = 12;

  static const int cooccurrenceCountCap = 5;

  static const double cooccurrenceScorePerCount = 2;

  static const double userFrequencyWeight = 0.2;

  static const double minScore = 7;

  static const double minMargin = 15;

  static const int contextStatsCap = 3000;

  static const String enabledPrefKey = 'context_correction_enabled';
}
