import 'dart:typed_data';
import 'mailbox_transport_adapter.dart';

typedef FetchRawBucketsFn = Future<List<Uint8List>> Function({
  required List<String> bucketTags,
  required int paddedBlockBytes,
  required int dummyCount,
});

class ShadowspeakRelayMailboxClient implements RelayMailboxClient {
  ShadowspeakRelayMailboxClient({required FetchRawBucketsFn fetchRawBuckets})
      : _fetchRawBuckets = fetchRawBuckets;

  final FetchRawBucketsFn _fetchRawBuckets;

  @override
  Future<List<Uint8List>> fetchBuckets({
    required List<String> bucketTags,
    required int paddedBlockBytes,
    required int dummyCount,
  }) async {
    if (bucketTags.isEmpty) {
      return const <Uint8List>[];
    }
    return _fetchRawBuckets(
      bucketTags: bucketTags,
      paddedBlockBytes: paddedBlockBytes,
      dummyCount: dummyCount,
    );
  }
}
