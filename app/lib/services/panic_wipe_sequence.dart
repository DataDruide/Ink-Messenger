typedef PanicWipeOperation = Future<void> Function();

Future<void> runPanicWipeSequence({
  required PanicWipeOperation wipeVault,
  required PanicWipeOperation deleteIdentitySeed,
  required PanicWipeOperation deleteScreenSaverVerifier,
  required PanicWipeOperation deleteBackendSecureStorage,
  required PanicWipeOperation deleteProfileAlias,
  PanicWipeOperation? activatePanicGuard,
}) async {
  Object? firstError;

  Future<bool> attempt(PanicWipeOperation operation) async {
    try {
      await operation();
      return true;
    } catch (error) {
      firstError ??= error;
      return false;
    }
  }

  // Ohne bestätigten persistenten nativen Schutz beginnt keine Löschung.
  if (activatePanicGuard != null) {
    final guardActive = await attempt(activatePanicGuard);
    if (!guardActive) {
      throw StateError(
        'Panic-Wipe abgebrochen: Der native Panic-Schutz konnte '
        'nicht dauerhaft aktiviert werden. $firstError',
      );
    }
  }

  // Die native Funktion invalidiert Sessions und versucht beide
  // V3-Dateibereinigungen unter einer gemeinsamen Registry-Sperre.
  await attempt(wipeVault);

  // Begleitdaten werden auch dann bereinigt, wenn der native Schritt
  // einen Fehler meldet. Der native Panic-Guard bleibt aktiv.
  await attempt(deleteIdentitySeed);
  await attempt(deleteScreenSaverVerifier);
  await attempt(deleteBackendSecureStorage);
  await attempt(deleteProfileAlias);

  if (firstError != null) {
    throw StateError('Panic-Wipe unvollständig: $firstError');
  }
}
