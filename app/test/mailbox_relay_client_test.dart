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

  test('skips transport call when bucketTags contain only blank entries',
      () async {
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
        bucketTags: <String>['   ', '', '\t\n'],
        paddedBlockBytes: MailboxPadding.bucketSmall,
        dummyCount: 1,
      ),
    );

    expect(called, 0);
    expect(batch.paddedFrames, isEmpty);
  });

  test('forwards bucketTags, bucket size and dummyCount to transport',
      () async {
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

  test('trims and deduplicates bucketTags when deduplicateTags is true',
      () async {
    List<String>? seenTags;
    final client = ShadowspeakRelayMailboxClient(
      deduplicateTags: true,
      fetchRawBuckets: ({
        required List<String> bucketTags,
        required int paddedBlockBytes,
        required int dummyCount,
      }) async {
        seenTags = bucketTags;
        return <Uint8List>[];
      },
    );

    await client.fetchBuckets(
      bucketTags: const <String>[
        ' slot-a ',
        'slot-a',
        '  ',
        'slot-b',
        'slot-a\n'
      ],
      paddedBlockBytes: MailboxPadding.bucketSmall,
      dummyCount: 0,
    );

    expect(seenTags, <String>['slot-a', 'slot-b']);
  });

  test('trims but preserves duplicates when deduplicateTags is false',
      () async {
    List<String>? seenTags;
    final client = ShadowspeakRelayMailboxClient(
      deduplicateTags: false,
      fetchRawBuckets: ({
        required List<String> bucketTags,
        required int paddedBlockBytes,
        required int dummyCount,
      }) async {
        seenTags = bucketTags;
        return <Uint8List>[];
      },
    );

    await client.fetchBuckets(
      bucketTags: const <String>[' slot-a ', '', 'slot-a', ' slot-b '],
      paddedBlockBytes: MailboxPadding.bucketSmall,
      dummyCount: 1,
    );

    expect(seenTags, <String>['slot-a', 'slot-a', 'slot-b']);
  });

  test(
      'throws ArgumentError for invalid paddedBlockBytes without calling transport',
      () async {
    for (final invalidSize in <int>[0, -1, -4096]) {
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

      await expectLater(
        () => client.fetchBuckets(
          bucketTags: const <String>['slot-real'],
          paddedBlockBytes: invalidSize,
          dummyCount: 0,
        ),
        throwsArgumentError,
      );
      expect(called, 0);
    }
  });

  test('throws ArgumentError for negative dummyCount without calling transport',
      () async {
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

    await expectLater(
      () => client.fetchBuckets(
        bucketTags: const <String>['slot-real'],
        paddedBlockBytes: MailboxPadding.bucketSmall,
        dummyCount: -1,
      ),
      throwsArgumentError,
    );
    expect(called, 0);
  });

  test('rethrows exceptions from fetchRawBuckets unchanged', () async {
    final failure = StateError('relay timeout');
    final client = ShadowspeakRelayMailboxClient(
      fetchRawBuckets: ({
        required List<String> bucketTags,
        required int paddedBlockBytes,
        required int dummyCount,
      }) async {
        throw failure;
      },
    );

    final adapter = MailboxTransportAdapter(client);
    await expectLater(
      () => adapter.fetchBatch(
        const MailboxBucketQuery(
          bucketTags: <String>['slot-real'],
          paddedBlockBytes: MailboxPadding.bucketSmall,
          dummyCount: 1,
        ),
      ),
      throwsA(same(failure)),
    );
  });
}
