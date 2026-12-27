import 'dart:async';
import 'dart:typed_data';
import 'mailbox_fetch_layer.dart';

typedef DecryptedPayloadHandler = FutureOr<void> Function(Uint8List payload);
typedef NonceExtractor = String Function(Uint8List unpaddedFrame);

class MailboxIngestService {
  MailboxIngestService({
    required NonceDedupeCache dedupeCache,
    required NonceExtractor extractNonceHex,
    required DecryptedPayloadHandler onPayload,
    this.onDummyDropped,
    this.onDuplicateDropped,
    this.onFrameError,
  })  : _dedupeCache = dedupeCache,
        _extractNonceHex = extractNonceHex,
        _onPayload = onPayload;

  final NonceDedupeCache _dedupeCache;
  final NonceExtractor _extractNonceHex;
  final DecryptedPayloadHandler _onPayload;
  final void Function()? onDummyDropped;
  final void Function(String nonceHex)? onDuplicateDropped;
  final void Function(Object error, StackTrace stackTrace)? onFrameError;

  Future<void> handleBatch(MailboxFetchBatch batch) async {
    for (final frame in batch.paddedFrames) {
      final copy = Uint8List.fromList(frame);
      try {
        final payload = MailboxPadding.unpad(copy, zeroizeInput: true);
        if (payload == null) {
          onDummyDropped?.call();
          continue;
        }
        final nonceHex = _extractNonceHex(payload);
        if (!_dedupeCache.markIfNew(nonceHex)) {
          onDuplicateDropped?.call(nonceHex);
          continue;
        }
        await _onPayload(payload);
      } catch (err, st) {
        onFrameError?.call(err, st);
      }
    }
  }
}
