import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/mailbox/mailbox_fetch_layer.dart';
import 'package:shadowspeak_app/mailbox/mailbox_ingest_service.dart';

void main() {
  test('pad, zeroize unpad, dummy rejection and dedupe work end-to-end',
      () async {
    final dummyFrame = MailboxPadding.pad(
      Uint8List(0),
      isDummy: true,
      targetBucketBytes: MailboxPadding.bucketSmall,
    );
    final payload = Uint8List.fromList([0xAA, 0xBB, 1, 2, 3]);
    final realFrame = MailboxPadding.pad(
      payload,
      targetBucketBytes: MailboxPadding.bucketSmall,
    );

    final received = <List<int>>[];
    var dummies = 0;
    var dupes = 0;

    final ingest = MailboxIngestService(
      dedupeCache:
          NonceDedupeCache(capacity: 16, ttl: const Duration(minutes: 5)),
      extractNonceHex: (p) =>
          '${p[0].toRadixString(16)}-${p[1].toRadixString(16)}',
      onPayload: (p) => received.add(p),
      onDummyDropped: () => dummies++,
      onDuplicateDropped: (_) => dupes++,
    );

    final batch = MailboxFetchBatch(
      paddedFrames: [dummyFrame, realFrame, realFrame],
      suggestedNextPoll: const Duration(seconds: 20),
    );
    await ingest.handleBatch(batch);

    expect(dummies, 1);
    expect(dupes, 1);
    expect(received.length, 1);
    expect(received.single, payload);

    final scratch = Uint8List.fromList(realFrame);
    expect(MailboxPadding.unpad(scratch, zeroizeInput: true), payload);
    expect(scratch.every((b) => b == 0), isTrue);
  });
}
