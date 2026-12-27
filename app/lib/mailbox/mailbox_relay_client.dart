import 'dart:typed_data';
import 'mailbox_transport_adapter.dart';

typedef FetchRawBucketsFn = Future<List<Uint8List>> Function({
  required List<String> bucketTags,
  required int paddedBlockBytes,
  required int dummyCount,
});

class ShadowspeakRelayMailboxClient implements RelayMailboxClient {
  ShadowspeakRelayMailboxClient({
    required FetchRawBucketsFn fetchRawBuckets,
    this.deduplicateTags = true,
  }) : _fetchRawBuckets = fetchRawBuckets;

  final FetchRawBucketsFn _fetchRawBuckets;
  final bool deduplicateTags;

  @override
  Future<List<Uint8List>> fetchBuckets({
    required List<String> bucketTags,
    required int paddedBlockBytes,
    required int dummyCount,
  }) async {
    if (paddedBlockBytes <= 0) {
      throw ArgumentError.value(
        paddedBlockBytes,
        'paddedBlockBytes',
        'muss groesser als 0 sein',
      );
    }
    if (dummyCount < 0) {
      throw ArgumentError.value(
        dummyCount,
        'dummyCount',
        'darf nicht negativ sein',
      );
    }

    final trimmed = bucketTags
        .map((tag) => tag.trim())
        .where((tag) => tag.isNotEmpty);

    final normalizedTags = deduplicateTags
        ? trimmed.toSet().toList(growable: false)
        : trimmed.toList(growable: false);

    if (normalizedTags.isEmpty) {
      return const <Uint8List>[];
    }

    return _fetchRawBuckets(
      bucketTags: normalizedTags,
      paddedBlockBytes: paddedBlockBytes,
      dummyCount: dummyCount,
    );
  }
}
