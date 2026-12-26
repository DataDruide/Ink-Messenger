typedef PanicWipeOperation = Future<void> Function();

Future<void> runPanicWipeSequence({
  required PanicWipeOperation invalidateSessions,
  required PanicWipeOperation cryptoShred,
  required PanicWipeOperation removeVaultFile,
  required PanicWipeOperation deleteIdentitySeed,
  required PanicWipeOperation deleteScreenSaverVerifier,
  required PanicWipeOperation deleteBackendSecureStorage,
  required PanicWipeOperation deleteProfileAlias,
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

  final sessionsInvalidated = await attempt(invalidateSessions);

  if (sessionsInvalidated) {
    final shredSucceeded = await attempt(cryptoShred);
    if (shredSucceeded) {
      await attempt(removeVaultFile);
    }
  }

  await attempt(deleteIdentitySeed);
  await attempt(deleteScreenSaverVerifier);
  await attempt(deleteBackendSecureStorage);
  await attempt(deleteProfileAlias);

  if (firstError != null) {
    throw StateError('Panic-Wipe unvollständig: $firstError');
  }
}
