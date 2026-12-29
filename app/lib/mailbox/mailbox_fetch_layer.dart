import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';

enum FetchMode { wakeOnly, erebosPoll }

class MailboxPadding {
  static const int version = 1;
  static const int flagDummy = 0x01;
  static const int headerBytes = 6;
  static const int bucketSmall = 1024;
  static const int bucketMedium = 4096;
  static const int bucketLarge = 16384;

  static int selectBucketSize(int payloadLength) {
    if (payloadLength < 0) {
      throw ArgumentError.value(
          payloadLength, 'payloadLength', 'Darf nicht negativ sein.');
    }
    final total = headerBytes + payloadLength;
    if (total <= bucketSmall) return bucketSmall;
    if (total <= bucketMedium) return bucketMedium;
    if (total <= bucketLarge) return bucketLarge;
    throw ArgumentError.value(payloadLength, 'payloadLength',
        'Payload überschreitet maximale Bucket-Größe.');
  }

  static Uint8List pad(
    Uint8List payload, {
    int? targetBucketBytes,
    bool isDummy = false,
    Random? random,
  }) {
    final rng = random ?? Random.secure();
    final effectivePayloadLen = isDummy ? 0 : payload.length;
    final bucket = targetBucketBytes ?? selectBucketSize(effectivePayloadLen);
    if (headerBytes + effectivePayloadLen > bucket) {
      throw ArgumentError('Payload passt nicht in Bucket ($bucket B).');
    }
    final out = Uint8List(bucket);
    final bd = ByteData.sublistView(out);
    out[0] = version;
    out[1] = isDummy ? flagDummy : 0x00;
    bd.setUint32(2, effectivePayloadLen, Endian.big);
    if (!isDummy && effectivePayloadLen > 0) {
      out.setRange(headerBytes, headerBytes + effectivePayloadLen, payload);
    }
    for (var i = headerBytes + effectivePayloadLen; i < bucket; i++) {
      out[i] = rng.nextInt(256);
    }
    return out;
  }

  static Uint8List? unpad(Uint8List frame, {bool zeroizeInput = false}) {
    try {
      if (frame.length < headerBytes) {
        throw FormatException('Frame zu kurz (${frame.length} B).');
      }
      final v = frame[0];
      if (v != version) throw FormatException('Unbekannte Frame-Version: $v');
      final flags = frame[1];
      final payloadLen = ByteData.sublistView(frame).getUint32(2, Endian.big);
      if ((flags & flagDummy) != 0) {
        if (payloadLen != 0) {
          throw const FormatException('Dummy-Frame mit payload_len != 0.');
        }
        return null;
      }
      if (payloadLen > frame.length - headerBytes) {
        throw FormatException('Ungültige payload_len ($payloadLen).');
      }
      return Uint8List.fromList(
          frame.sublist(headerBytes, headerBytes + payloadLen));
    } finally {
      if (zeroizeInput) frame.fillRange(0, frame.length, 0);
    }
  }
}

class NonceDedupeCache {
  NonceDedupeCache({
    this.capacity = 512,
    this.ttl = const Duration(minutes: 10),
    DateTime Function()? clock,
  })  : assert(capacity > 0),
        _clock = clock ?? DateTime.now;

  final int capacity;
  final Duration ttl;
  final DateTime Function() _clock;
  final LinkedHashMap<String, DateTime> _seen =
      LinkedHashMap<String, DateTime>();

  bool markIfNew(String nonceHex) {
    _evictExpired(_clock());
    if (_seen.containsKey(nonceHex)) return false;
    if (_seen.length >= capacity) _seen.remove(_seen.keys.first);
    _seen[nonceHex] = _clock().add(ttl);
    return true;
  }

  void _evictExpired(DateTime now) {
    while (_seen.isNotEmpty) {
      final oldest = _seen.keys.first;
      if (_seen[oldest]!.isAfter(now)) break;
      _seen.remove(oldest);
    }
  }

  int get length {
    _evictExpired(_clock());
    return _seen.length;
  }

  void clear() => _seen.clear();
}

class MailboxBucketQuery {
  const MailboxBucketQuery({
    required this.bucketTags,
    required this.paddedBlockBytes,
    required this.dummyCount,
  });
  final List<String> bucketTags;
  final int paddedBlockBytes;
  final int dummyCount;
}

class MailboxFetchBatch {
  const MailboxFetchBatch(
      {required this.paddedFrames, required this.suggestedNextPoll});
  final List<Uint8List> paddedFrames;
  final Duration suggestedNextPoll;
}

typedef MailboxTransportFetch = Future<MailboxFetchBatch> Function(
    MailboxBucketQuery query);
typedef MailboxBatchHandler = FutureOr<void> Function(MailboxFetchBatch batch);

abstract class MailboxFetcher {
  FetchMode get mode;
  Future<MailboxFetchBatch> fetchBatch(MailboxBucketQuery query);
  Future<void> onWakeSignal({Duration? maxJitter});
  Future<void> dispose();
}

class WakeOnlyFetchStrategy implements MailboxFetcher {
  WakeOnlyFetchStrategy({
    required MailboxTransportFetch transportFetch,
    required List<String> Function() activeBucketTags,
    this.onBatch,
    this.onError,
    this.defaultMaxJitter = const Duration(milliseconds: 1800),
    this.defaultBlockBytes = MailboxPadding.bucketMedium,
    this.defaultDummyCount = 2,
    Random? random,
  })  : _transportFetch = transportFetch,
        _activeBucketTags = activeBucketTags,
        _random = random ?? Random.secure();

  final MailboxTransportFetch _transportFetch;
  final List<String> Function() _activeBucketTags;
  final MailboxBatchHandler? onBatch;
  final void Function(Object error, StackTrace stackTrace)? onError;
  final Duration defaultMaxJitter;
  final int defaultBlockBytes;
  final int defaultDummyCount;
  final Random _random;
  bool _disposed = false;
  int _generation = 0;

  @override
  FetchMode get mode => FetchMode.wakeOnly;

  @override
  Future<MailboxFetchBatch> fetchBatch(MailboxBucketQuery query) async {
    if (_disposed) throw StateError('WakeOnlyFetchStrategy beendet.');
    return _transportFetch(query);
  }

  @override
  Future<void> onWakeSignal({Duration? maxJitter}) async {
    if (_disposed) return;
    final gen = ++_generation;
    final capMs = (maxJitter ?? defaultMaxJitter).inMilliseconds;
    if (capMs > 0) {
      await Future<void>.delayed(
        Duration(milliseconds: _random.nextInt(capMs + 1)),
      );
    }
    if (_disposed || gen != _generation) return;
    final query = MailboxBucketQuery(
      bucketTags: _activeBucketTags(),
      paddedBlockBytes: defaultBlockBytes,
      dummyCount: defaultDummyCount < 1 ? 1 : defaultDummyCount,
    );
    try {
      final batch = await _transportFetch(query);
      if (_disposed || gen != _generation) return;
      await onBatch?.call(batch);
    } catch (err, st) {
      if (_disposed || gen != _generation) return;
      onError?.call(err, st);
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _generation++;
  }
}

class ErebosPollFetchStrategy implements MailboxFetcher {
  ErebosPollFetchStrategy({
    required MailboxTransportFetch transportFetch,
    required List<String> Function() activeBucketTags,
    this.baseInterval = const Duration(seconds: 20),
    this.jitterWindow = const Duration(seconds: 5),
    this.minPollInterval = const Duration(seconds: 3),
    this.maxPollInterval = const Duration(minutes: 5),
    this.maxErrorBackoff = const Duration(minutes: 2),
    this.defaultBlockBytes = MailboxPadding.bucketMedium,
    this.defaultDummyCount = 2,
    this.onError,
    Random? random,
  })  : _transportFetch = transportFetch,
        _activeBucketTags = activeBucketTags,
        _random = random ?? Random.secure();

  final MailboxTransportFetch _transportFetch;
  final List<String> Function() _activeBucketTags;
  final Duration baseInterval;
  final Duration jitterWindow;
  final Duration minPollInterval;
  final Duration maxPollInterval;
  final Duration maxErrorBackoff;
  final int defaultBlockBytes;
  final int defaultDummyCount;
  final void Function(Object error, StackTrace stackTrace)? onError;
  final Random _random;
  Timer? _timer;
  bool _disposed = false;
  int _failures = 0;

  @override
  FetchMode get mode => FetchMode.erebosPoll;

  void start() {
    if (_disposed || _timer != null) return;
    _scheduleNext(_clamp(baseInterval));
  }

  Duration _clamp(Duration d) => d < minPollInterval
      ? minPollInterval
      : (d > maxPollInterval ? maxPollInterval : d);

  Duration _backoff() {
    final shift = _failures.clamp(0, 6);
    final expMs = minPollInterval.inMilliseconds * (1 << shift);
    final cappedMs = min(expMs, maxErrorBackoff.inMilliseconds);
    final jitterMs = cappedMs > 0 ? _random.nextInt((cappedMs ~/ 2) + 1) : 0;
    return Duration(milliseconds: cappedMs + jitterMs);
  }

  void _scheduleNext(Duration delay) {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(delay, () async {
      _timer = null;
      if (_disposed) return;
      try {
        final batch = await fetchBatch(MailboxBucketQuery(
          bucketTags: _activeBucketTags(),
          paddedBlockBytes: defaultBlockBytes,
          dummyCount: defaultDummyCount < 1 ? 1 : defaultDummyCount,
        ));
        if (_disposed) return;
        _failures = 0;
        final jitterMs = jitterWindow.inMilliseconds > 0
            ? _random.nextInt(jitterWindow.inMilliseconds + 1)
            : 0;
        _scheduleNext(
            _clamp(batch.suggestedNextPoll) + Duration(milliseconds: jitterMs));
      } catch (err, st) {
        if (_disposed) return;
        _failures++;
        onError?.call(err, st);
        _scheduleNext(_backoff());
      }
    });
  }

  @override
  Future<MailboxFetchBatch> fetchBatch(MailboxBucketQuery query) async {
    if (_disposed) throw StateError('ErebosPollFetchStrategy beendet.');
    return _transportFetch(query);
  }

  @override
  Future<void> onWakeSignal({Duration? maxJitter}) async {}

  @override
  Future<void> dispose() async {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}
