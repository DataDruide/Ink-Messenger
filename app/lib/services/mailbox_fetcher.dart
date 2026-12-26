import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';

enum FetchMode {
  /// APNs/FCM liefert nur ein inhaltsloses Wake-Signal; der Client holt mit Jitter.
  wakeOnly,

  /// Periodischer Onion-/Cover-Fetch ohne OS-Push.
  erebosPoll,
}

class MailboxPadding {
  static const int version = 1;
  static const int flagDummy = 0x01;
  static const int headerBytes =
      6; // version (1B) + flags (1B) + payload_len (4B BE)

  static const int bucketSmall = 1024;
  static const int bucketMedium = 4096;
  static const int bucketLarge = 16384;

  static int selectBucketSize(int payloadLength) {
    final total = headerBytes + payloadLength;
    if (total <= bucketSmall) return bucketSmall;
    if (total <= bucketMedium) return bucketMedium;
    if (total <= bucketLarge) return bucketLarge;
    throw ArgumentError.value(
      payloadLength,
      'payloadLength',
      'Payload überschreitet maximale Bucket-Größe ($bucketLarge Bytes inkl. Header).',
    );
  }

  /// Verpackt `payload` in eine fest gepaddete Hülle.
  static Uint8List pad(
    Uint8List payload, {
    int? targetBucketBytes,
    bool isDummy = false,
    Random? random,
  }) {
    final rng = random ?? Random.secure();
    final bucket = targetBucketBytes ?? selectBucketSize(payload.length);
    if (headerBytes + payload.length > bucket) {
      throw ArgumentError(
        'Payload (${payload.length} B) + Header ($headerBytes B) passt nicht in Bucket ($bucket B).',
      );
    }

    final out = Uint8List(bucket);
    final bd = ByteData.sublistView(out);
    out[0] = version;
    out[1] = isDummy ? flagDummy : 0x00;
    bd.setUint32(2, payload.length, Endian.big);

    out.setRange(headerBytes, headerBytes + payload.length, payload);
    for (var i = headerBytes + payload.length; i < bucket; i++) {
      out[i] = rng.nextInt(256);
    }
    return out;
  }

  /// Entfernt Padding. Gibt `null` zurück, wenn es sich um ein Dummy-Frame handelt.
  static Uint8List? unpad(Uint8List frame) {
    if (frame.length < headerBytes) {
      throw FormatException('Frame zu kurz (${frame.length} B).');
    }
    final v = frame[0];
    if (v != version) {
      throw FormatException('Unbekannte Frame-Version: $v');
    }
    final flags = frame[1];
    if ((flags & flagDummy) != 0) {
      return null;
    }
    final bd = ByteData.sublistView(frame);
    final payloadLen = bd.getUint32(2, Endian.big);
    if (headerBytes + payloadLen > frame.length) {
      throw FormatException(
        'Ungültige payload_len ($payloadLen) für Frame-Größe (${frame.length}).',
      );
    }
    return Uint8List.fromList(
        frame.sublist(headerBytes, headerBytes + payloadLen));
  }
}

class NonceDedupeCache {
  NonceDedupeCache({this.capacity = 512}) : assert(capacity > 0);

  final int capacity;
  final LinkedHashSet<String> _seen = LinkedHashSet<String>();

  /// Gibt `true` zurück, wenn die Nonce neu war und gespeichert wurde.
  bool markIfNew(String nonceHex) {
    if (_seen.contains(nonceHex)) {
      return false;
    }
    if (_seen.length >= capacity) {
      _seen.remove(_seen.first);
    }
    _seen.add(nonceHex);
    return true;
  }

  int get length => _seen.length;
  void clear() => _seen.clear();
}

class MailboxBucketQuery {
  const MailboxBucketQuery({
    required this.bucketTags,
    required this.paddedBlockBytes,
    required this.dummyCount,
  });

  /// Rotierte, blinde Mailbox-Tags (kein Kontakt- oder Account-Graph).
  final List<String> bucketTags;
  final int paddedBlockBytes;
  final int dummyCount;
}

class MailboxFetchBatch {
  const MailboxFetchBatch({
    required this.paddedFrames,
    required this.suggestedNextPoll,
  });

  final List<Uint8List> paddedFrames;
  final Duration suggestedNextPoll;
}

typedef MailboxTransportFetch = Future<MailboxFetchBatch> Function(
  MailboxBucketQuery query,
);

abstract class MailboxFetcher {
  FetchMode get mode;

  Future<MailboxFetchBatch> fetchBatch(MailboxBucketQuery query);

  /// Signalisiert einen externen Wake-Event (ohne Payload/Absender-Bezug).
  Future<void> onWakeSignal({Duration? maxJitter});

  Future<void> dispose();
}

class WakeOnlyFetchStrategy implements MailboxFetcher {
  WakeOnlyFetchStrategy({
    required MailboxTransportFetch transportFetch,
    required List<String> Function() activeBucketTags,
    this.defaultMaxJitter = const Duration(milliseconds: 1800),
    this.defaultBlockBytes = MailboxPadding.bucketMedium,
    this.defaultDummyCount = 2,
    Random? random,
  })  : _transportFetch = transportFetch,
        _activeBucketTags = activeBucketTags,
        _random = random ?? Random.secure();

  final MailboxTransportFetch _transportFetch;
  final List<String> Function() _activeBucketTags;
  final Duration defaultMaxJitter;
  final int defaultBlockBytes;
  final int defaultDummyCount;
  final Random _random;

  bool _disposed = false;

  @override
  FetchMode get mode => FetchMode.wakeOnly;

  @override
  Future<MailboxFetchBatch> fetchBatch(MailboxBucketQuery query) async {
    if (_disposed) {
      throw StateError('WakeOnlyFetchStrategy wurde bereits beendet.');
    }
    return _transportFetch(query);
  }

  @override
  Future<void> onWakeSignal({Duration? maxJitter}) async {
    if (_disposed) return;
    final capMs = (maxJitter ?? defaultMaxJitter).inMilliseconds;
    if (capMs > 0) {
      await Future<void>.delayed(
          Duration(milliseconds: _random.nextInt(capMs + 1)));
    }
    if (_disposed) return;
    final query = MailboxBucketQuery(
      bucketTags: _activeBucketTags(),
      paddedBlockBytes: defaultBlockBytes,
      dummyCount: defaultDummyCount < 1 ? 1 : defaultDummyCount,
    );
    await _transportFetch(query);
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
  }
}

class ErebosPollFetchStrategy implements MailboxFetcher {
  ErebosPollFetchStrategy({
    required MailboxTransportFetch transportFetch,
    required List<String> Function() activeBucketTags,
    this.baseInterval = const Duration(seconds: 20),
    this.jitterWindow = const Duration(seconds: 5),
    this.defaultBlockBytes = MailboxPadding.bucketMedium,
    this.defaultDummyCount = 2,
    Random? random,
  })  : _transportFetch = transportFetch,
        _activeBucketTags = activeBucketTags,
        _random = random ?? Random.secure();

  final MailboxTransportFetch _transportFetch;
  final List<String> Function() _activeBucketTags;
  final Duration baseInterval;
  final Duration jitterWindow;
  final int defaultBlockBytes;
  final int defaultDummyCount;
  final Random _random;

  Timer? _timer;
  bool _disposed = false;

  @override
  FetchMode get mode => FetchMode.erebosPoll;

  void start() {
    if (_disposed || _timer != null) return;
    _scheduleNext(baseInterval);
  }

  void _scheduleNext(Duration base) {
    if (_disposed) return;
    final jitterMs = jitterWindow.inMilliseconds > 0
        ? _random.nextInt(jitterWindow.inMilliseconds + 1)
        : 0;
    _timer = Timer(base + Duration(milliseconds: jitterMs), () async {
      _timer = null;
      if (_disposed) return;
      final batch = await fetchBatch(
        MailboxBucketQuery(
          bucketTags: _activeBucketTags(),
          paddedBlockBytes: defaultBlockBytes,
          dummyCount: defaultDummyCount < 1 ? 1 : defaultDummyCount,
        ),
      );
      _scheduleNext(batch.suggestedNextPoll);
    });
  }

  @override
  Future<MailboxFetchBatch> fetchBatch(MailboxBucketQuery query) async {
    if (_disposed) {
      throw StateError('ErebosPollFetchStrategy wurde bereits beendet.');
    }
    return _transportFetch(query);
  }

  @override
  Future<void> onWakeSignal({Duration? maxJitter}) async {
    // Im reinen Poll-/Onion-Modus werden externe OS-Wake-Signale bewusst ignoriert.
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}
