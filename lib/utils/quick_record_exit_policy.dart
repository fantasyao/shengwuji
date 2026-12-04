library;

bool shouldAutoStopQuickRecording({
  required bool isLockedRecording,
  required bool isListening,
  required bool isProcessing,
  required bool appStillBackgrounded,
  required bool? screenOn,
}) {
  if (!isLockedRecording || !isListening || isProcessing) return false;
  if (!appStillBackgrounded) return false;
  return screenOn == true;
}
