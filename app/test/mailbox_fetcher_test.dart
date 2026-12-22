import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/mailbox_fetcher.dart';

void main() {
  group('MailboxPadding', () {
    test('pad und unpad runden auf feste Bucket-Größe', () {
      final payload = Uint8List.fromList([1, 2, 3, 4, 5]);
      final padded = MailboxPadding.pad(payload, random: Random(42));

      expect(padded.length, MailboxPadding.bucketSmall);
      expect(MailboxPadding.unpad(padded), payload);
    });

    test('Dummy-Frame liefert null bei unpad', () {
      final dummy = MailboxPadding.pad(
        Uint8List(0),
        targetBucketBytes: MailboxPadding.bucketMedium,
        isDummy: true,
        random: Random(7),
      );

      expect(dummy.length, MailboxPadding.bucketMedium);
      expect(MailboxPadding.unpad(dummy), isNull);
    });
  });

  group('NonceDedupeCache', () {
    test('entfernt ältesten Eintrag bei Kapazitätsüberschreitung', () {
      final cache = NonceDedupeCache(capacity: 2);
      expect(cache.markIfNew('aa'), isTrue);
      expect(cache.markIfNew('aa'), isFalse);
      expect(cache.markIfNew('bb'), isTrue);
      expect(cache.markIfNew('cc'), isTrue);
      expect(cache.length, 2);
      expect(cache.markIfNew('aa'), isTrue);
    });
  });

  group('Fetch-Strategien', () {
    test('WakeOnlyFetchStrategy erzwingt mindestens 1 Dummy-Read', () async {
      MailboxBucketQuery? captured;
      final strategy = WakeOnlyFetchStrategy(
        transportFetch: (query) async {
          captured = query;
          return const MailboxFetchBatch(
            paddedFrames: [],
            suggestedNextPoll: Duration(seconds: 20),
          );
        },
        activeBucketTags: () => const ['tag-epoch-1'],
        defaultDummyCount: 0,
        random: Random(1),
      );

      await strategy.onWakeSignal(maxJitter: Duration.zero);
      expect(captured, isNotNull);
      expect(captured!.dummyCount, 1);
      expect(captured!.bucketTags, ['tag-epoch-1']);
      await strategy.dispose();
    });
  });
}
