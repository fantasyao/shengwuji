class RecognitionActivity {
  RecognitionActivity._();

  static int _count = 0;

  static void begin() => _count++;

  static void end() {
    if (_count > 0) _count--;
  }

  static bool get inFlight => _count > 0;
}
