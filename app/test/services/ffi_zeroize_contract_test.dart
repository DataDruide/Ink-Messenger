import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ffi_zeroize.dart exposes all five zero-before-free helpers', () {
    final file = File('lib/services/ffi_zeroize.dart');
    expect(file.existsSync(), isTrue);
    final content = file.readAsStringSync();

    for (final fn in [
      'zeroAndFreeNativeBytes',
      'zeroAndFreeNativeUtf8',
      'zeroAndFreeNativeUint32',
      'zeroAndFreeNativeIntPtr',
      'zeroAndFreeNativePointerPtr',
    ]) {
      expect(content.contains(fn), isTrue, reason: 'Missing helper $fn');
    }
  });

  test('check_ffi_memory_hygiene.sh passes on repository state', () {
    final cwd = Directory.current;
    final repoRoot = cwd.path.endsWith('/app') ? cwd.parent : cwd;
    final script = File('${repoRoot.path}/scripts/check_ffi_memory_hygiene.sh');
    expect(script.existsSync(), isTrue);

    final result = Process.runSync(
      script.path,
      const [],
      workingDirectory: repoRoot.path,
    );
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  });
}
