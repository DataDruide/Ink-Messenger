import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/mailbox/mailbox_fetch_layer.dart';
import 'package:shadowspeak_app/mailbox/mailbox_relay_client.dart';
import 'package:shadowspeak_app/mailbox/mailbox_transport_adapter.dart';

void main() {
  test('skips transport call when bucketTags are empty', () async {
    var called = 0;
    final client = ShadowspeakRelayMailboxClient(
      fetchRawBuckets: ({
        required List<String> bucketTags,
        required int paddedBlockBytes,
        required int dummyCount,
      }) async {
        called++;
        return <Uint8List>[];
      },
    );

    final adapter = MailboxTransportAdapter(client);
    final batch = await adapter.fetchBatch(
      const MailboxBucketQuery(
        bucketTags: <String>[],
        paddedBlockBytes: MailboxPadding.bucketMedium,
        dummyCount: 2,
      ),
    );

    expect(called, 0);
    expect(batch.paddedFrames, isEmpty);
  });

  test('forwards bucketTags, bucket size and dummyCount to transport', () async {
    List<String>? seenTags;
    int? seenBlockBytes;
    int? seenDummies;
    final frame = MailboxPadding.pad(
      Uint8List.fromList(<int>[1, 2, 3]),
      targetBucketBytes: MailboxPadding.bucketSmall,
    );

    final client = ShadowspeakRelayMailboxClient(
      fetchRawBuckets: ({
        required List<String> bucketTags,
        required int paddedBlockBytes,
        required int dummyCount,
      }) async {
        seenTags = bucketTags;
        seenBlockBytes = paddedBlockBytes;
        seenDummies = dummyCount;
        return <Uint8List>[frame];
      },
    );

    final adapter = MailboxTransportAdapter(client);
    final batch = await adapter.fetchBatch(
      const MailboxBucketQuery(
        bucketTags: <String>['slot-real'],
        paddedBlockBytes: MailboxPadding.bucketSmall,
        dummyCount: 3,
      ),
    );

    expect(seenTags, <String>['slot-real']);
    expect(seenBlockBytes, MailboxPadding.bucketSmall);
    expect(seenDummies, 3);
    expect(batch.paddedFrames.length, 1);
  });
}
