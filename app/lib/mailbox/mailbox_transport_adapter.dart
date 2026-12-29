import 'dart:typed_data';
import 'mailbox_fetch_layer.dart';

abstract class RelayMailboxClient {
  Future<List<Uint8List>> fetchBuckets({
    required List<String> bucketTags,
    required int paddedBlockBytes,
    required int dummyCount,
  });
}

class MailboxTransportAdapter {
  MailboxTransportAdapter(this._client,
      {this.defaultNextPoll = const Duration(seconds: 20)});
  final RelayMailboxClient _client;
  final Duration defaultNextPoll;

  Future<MailboxFetchBatch> fetchBatch(MailboxBucketQuery query) async {
    final frames = await _client.fetchBuckets(
      bucketTags: query.bucketTags,
      paddedBlockBytes: query.paddedBlockBytes,
      dummyCount: query.dummyCount,
    );
    return MailboxFetchBatch(
        paddedFrames: frames, suggestedNextPoll: defaultNextPoll);
  }
}
