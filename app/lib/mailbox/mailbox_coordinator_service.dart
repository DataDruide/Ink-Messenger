import 'dart:async';
import 'package:flutter/foundation.dart';
import 'mailbox_fetch_layer.dart';
import 'mailbox_ingest_service.dart';
import 'mailbox_transport_adapter.dart';

class MailboxTelemetry {
  const MailboxTelemetry({
    this.mode = FetchMode.wakeOnly,
    this.running = false,
    this.fetches = 0,
    this.errors = 0,
    this.dummiesDropped = 0,
    this.duplicatesDropped = 0,
    this.dedupeCacheSize = 0,
    this.lastError,
  });

  final FetchMode mode;
  final bool running;
  final int fetches;
  final int errors;
  final int dummiesDropped;
  final int duplicatesDropped;
  final int dedupeCacheSize;
  final String? lastError;

  MailboxTelemetry copyWith({
    FetchMode? mode,
    bool? running,
    int? fetches,
    int? errors,
    int? dummiesDropped,
    int? duplicatesDropped,
    int? dedupeCacheSize,
    String? lastError,
    bool clearError = false,
  }) =>
      MailboxTelemetry(
        mode: mode ?? this.mode,
        running: running ?? this.running,
        fetches: fetches ?? this.fetches,
        errors: errors ?? this.errors,
        dummiesDropped: dummiesDropped ?? this.dummiesDropped,
        duplicatesDropped: duplicatesDropped ?? this.duplicatesDropped,
        dedupeCacheSize: dedupeCacheSize ?? this.dedupeCacheSize,
        lastError: clearError ? null : (lastError ?? this.lastError),
      );
}

class MailboxCoordinatorService {
  MailboxCoordinatorService({
    required MailboxTransportAdapter adapter,
    required List<String> Function() activeBucketTags,
    required NonceExtractor extractNonceHex,
    required DecryptedPayloadHandler onPayload,
    int dedupeCapacity = 512,
    Duration dedupeTtl = const Duration(minutes: 10),
  })  : _adapter = adapter,
        _activeBucketTags = activeBucketTags,
        _dedupeCache =
            NonceDedupeCache(capacity: dedupeCapacity, ttl: dedupeTtl) {
    _ingest = MailboxIngestService(
      dedupeCache: _dedupeCache,
      extractNonceHex: extractNonceHex,
      onPayload: onPayload,
      onDummyDropped: () =>
          _update((t) => t.copyWith(dummiesDropped: t.dummiesDropped + 1)),
      onDuplicateDropped: (_) => _update(
          (t) => t.copyWith(duplicatesDropped: t.duplicatesDropped + 1)),
      onFrameError: (e, _) => _recordError(e),
    );
  }

  final MailboxTransportAdapter _adapter;
  final List<String> Function() _activeBucketTags;
  final NonceDedupeCache _dedupeCache;
  late final MailboxIngestService _ingest;
  final ValueNotifier<MailboxTelemetry> telemetry =
      ValueNotifier(const MailboxTelemetry());
  MailboxFetcher? _fetcher;
  bool _disposed = false;

  void _update(MailboxTelemetry Function(MailboxTelemetry current) fn) {
    if (_disposed) return;
    telemetry.value =
        fn(telemetry.value).copyWith(dedupeCacheSize: _dedupeCache.length);
  }

  void _recordError(Object error) => _update(
      (t) => t.copyWith(errors: t.errors + 1, lastError: error.toString()));

  Future<void> setMode(
    FetchMode mode, {
    Duration baseInterval = const Duration(seconds: 20),
    Duration jitterWindow = const Duration(seconds: 5),
    int blockBytes = MailboxPadding.bucketMedium,
    int dummyCount = 2,
  }) async {
    if (_disposed) return;
    await _fetcher?.dispose();
    _fetcher = null;

    Future<MailboxFetchBatch> wrappedFetch(MailboxBucketQuery query) async {
      final batch = await _adapter.fetchBatch(query);
      await _ingest.handleBatch(batch);
      _update((t) => t.copyWith(fetches: t.fetches + 1, clearError: true));
      return batch;
    }

    if (mode == FetchMode.wakeOnly) {
      _fetcher = WakeOnlyFetchStrategy(
        transportFetch: wrappedFetch,
        activeBucketTags: _activeBucketTags,
        defaultBlockBytes: blockBytes,
        defaultDummyCount: dummyCount,
        onError: (e, _) => _recordError(e),
      );
      telemetry.value = telemetry.value.copyWith(mode: mode, running: true);
    } else {
      final poll = ErebosPollFetchStrategy(
        transportFetch: wrappedFetch,
        activeBucketTags: _activeBucketTags,
        baseInterval: baseInterval,
        jitterWindow: jitterWindow,
        defaultBlockBytes: blockBytes,
        defaultDummyCount: dummyCount,
        onError: (e, _) => _recordError(e),
      );
      _fetcher = poll;
      telemetry.value = telemetry.value.copyWith(mode: mode, running: true);
      poll.start();
    }
  }

  Future<void> triggerWakeSignal({Duration? maxJitter}) async =>
      _disposed ? null : _fetcher?.onWakeSignal(maxJitter: maxJitter);

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _fetcher?.dispose();
    _fetcher = null;
    telemetry.dispose();
  }
}
