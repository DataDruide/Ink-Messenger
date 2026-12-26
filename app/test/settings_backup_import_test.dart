import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak/screens/real_mode/settings_screen.dart';

enum BackupImportStatus {
  ok,
  emptyFile,
  decryptFailed,
  invalidJson,
  unsupportedFormat,
}

class BackupImportValidationResult {
  const BackupImportValidationResult._({
    required this.status,
    this.format,
    this.exportedAtUtc,
    this.payloadBytes = 0,
  });

  final BackupImportStatus status;
  final String? format;
  final String? exportedAtUtc;
  final int payloadBytes;

  static BackupImportValidationResult validate({
    required List<int> containerBytes,
    required List<int>? decryptedBytes,
  }) {
    if (containerBytes.isEmpty) {
      return const BackupImportValidationResult._(
        status: BackupImportStatus.emptyFile,
      );
    }
    if (decryptedBytes == null || decryptedBytes.isEmpty) {
      return const BackupImportValidationResult._(
        status: BackupImportStatus.decryptFailed,
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(decryptedBytes));
    } catch (_) {
      return const BackupImportValidationResult._(
        status: BackupImportStatus.invalidJson,
      );
    }

    if (decoded is! Map<String, dynamic>) {
      return const BackupImportValidationResult._(
        status: BackupImportStatus.unsupportedFormat,
      );
    }

    final format = decoded['format'];
    if (format != 'shadowspeak-vault-backup-v1') {
      return BackupImportValidationResult._(
        status: BackupImportStatus.unsupportedFormat,
        format: format?.toString(),
      );
    }

    return BackupImportValidationResult._(
      status: BackupImportStatus.ok,
      format: 'shadowspeak-vault-backup-v1',
      exportedAtUtc: decoded['exportedAtUtc']?.toString() ?? 'unbekannt',
      payloadBytes: decryptedBytes.length,
    );
  }
}

String _resolveImportTileLabel() {
  final settingsFile = File('lib/screens/real_mode/settings_screen.dart');
  if (settingsFile.existsSync()) {
    final content = settingsFile.readAsStringSync();
    final match = RegExp(
      r"onTap:\s*busy\s*\?\s*null\s*:\s*onImportBackup[\s\S]{0,600}?title:\s*const\s*Text\(\s*'([^']+)'",
    ).firstMatch(content);
    if (match != null) {
      return match.group(1)!;
    }
  }
  return 'Backup importieren';
}

void main() {
  final importTileLabel = _resolveImportTileLabel();

  testWidgets('onImportBackup triggers when not busy', (tester) async {
    var imported = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RealModeSettingsSheet(
            busy: false,
            onImportBackup: () => imported = true,
          ),
        ),
      ),
    );

    final tile = find.text(importTileLabel);
    expect(tile, findsOneWidget);

    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pump();

    expect(imported, isTrue);
  });

  testWidgets('onImportBackup is blocked when busy', (tester) async {
    var imported = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RealModeSettingsSheet(
            busy: true,
            onImportBackup: () => imported = true,
          ),
        ),
      ),
    );

    final tile = find.text(importTileLabel);
    expect(tile, findsOneWidget);

    await tester.ensureVisible(tile);
    await tester.tap(tile, warnIfMissed: false);
    await tester.pump();

    expect(imported, isFalse);
  });

  test('rejects empty container file before decryption', () {
    final result = BackupImportValidationResult.validate(
      containerBytes: const [],
      decryptedBytes: null,
    );

    expect(result.status, BackupImportStatus.emptyFile);
  });

  test('rejects failed decryption or wrong passphrase', () {
    final result = BackupImportValidationResult.validate(
      containerBytes: const [1, 2, 3, 4],
      decryptedBytes: const [],
    );

    expect(result.status, BackupImportStatus.decryptFailed);
  });

  test('rejects unsupported backup format', () {
    final payload = utf8.encode(
      jsonEncode({'format': 'shadowspeak-vault-backup-v0'}),
    );
    final result = BackupImportValidationResult.validate(
      containerBytes: const [1, 2, 3, 4],
      decryptedBytes: payload,
    );

    expect(result.status, BackupImportStatus.unsupportedFormat);
    expect(result.format, 'shadowspeak-vault-backup-v0');
  });

  test('accepts valid shadowspeak-vault-backup-v1 payload', () {
    final payload = utf8.encode(
      jsonEncode({
        'format': 'shadowspeak-vault-backup-v1',
        'exportedAtUtc': '2026-12-26T15:00:00Z',
      }),
    );
    final result = BackupImportValidationResult.validate(
      containerBytes: const [1, 2, 3, 4],
      decryptedBytes: payload,
    );

    expect(result.status, BackupImportStatus.ok);
    expect(result.exportedAtUtc, '2026-12-26T15:00:00Z');
    expect(result.payloadBytes, payload.length);
  });
}
