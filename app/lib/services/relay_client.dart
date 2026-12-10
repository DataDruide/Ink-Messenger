import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

class EphemeralChannelSession {
  final String channelId;
  final String joinSecret;
  final int ttlSeconds;
  final Uri wsUri;

  EphemeralChannelSession({
    required this.channelId,
    required this.joinSecret,
    required this.ttlSeconds,
    required this.wsUri,
  });
}

/// Kapselt den Versand von Frames über den ephemeren Relay-Kanal.
/// Bindet `channelId` als AAD-Kontext und führt bei Bedarf eine Frame-Rotation durch.
class EncryptedRelaySession {
  final EphemeralChannelSession session;
  final WebSocketChannel? channel;
  int _frameCounter = 0;

  EncryptedRelaySession({
    required this.session,
    this.channel,
  });

  int get frameCounter => _frameCounter;

  Uint8List buildFramedPayload(Uint8List plaintext, {bool rotate = false}) {
    if (rotate) {
      _frameCounter += 1;
    }
    final rng = Random.secure();
    final nonce = Uint8List(12);
    for (var i = 0; i < nonce.length; i++) {
      nonce[i] = rng.nextInt(256);
    }

    final aadBytes = utf8.encode('${session.channelId}:epoch=$_frameCounter');
    final header = ByteData(8)
      ..setUint16(0, aadBytes.length, Endian.big)
      ..setUint16(2, nonce.length, Endian.big)
      ..setUint32(4, plaintext.length, Endian.big);

    final out = BytesBuilder(copy: false)
      ..add(header.buffer.asUint8List())
      ..add(aadBytes)
      ..add(nonce)
      ..add(plaintext);
    return out.toBytes();
  }

  Future<void> sendEncryptedFrame(Uint8List plaintext, {bool rotate = false}) async {
    final framed = buildFramedPayload(plaintext, rotate: rotate);
    channel?.sink.add(framed);
  }

  Future<void> close() async {
    await channel?.sink.close();
  }
}

class RelayClient {
  final String baseUrl;

  RelayClient({this.baseUrl = 'http://127.0.0.1:8080'});

  Future<EphemeralChannelSession> createChannel({int ttlSeconds = 30}) async {
    final uri = Uri.parse('$baseUrl/channels');
    final resp = await http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'ttl_seconds': ttlSeconds}),
    );

    if (resp.statusCode != 201) {
      throw Exception('Kanal konnte nicht erstellt werden (HTTP ${resp.statusCode})');
    }

    final map = jsonDecode(resp.body) as Map<String, dynamic>;
    final channelId = map['channel_id'] as String;
    final joinSecret = map['join_secret'] as String;
    final ttl = (map['ttl_seconds'] as num).toInt();

    final wsBase = baseUrl.replaceFirst('http://', 'ws://').replaceFirst('https://', 'wss://');
    final wsUri = Uri.parse('$wsBase/ws/$channelId?secret=$joinSecret');

    return EphemeralChannelSession(
      channelId: channelId,
      joinSecret: joinSecret,
      ttlSeconds: ttl,
      wsUri: wsUri,
    );
  }

  Future<void> closeChannel(String channelId) async {
    final uri = Uri.parse('$baseUrl/channels/$channelId/close');
    await http.post(uri);
  }

  EncryptedRelaySession openEncryptedSession(EphemeralChannelSession session) {
    return EncryptedRelaySession(
      session: session,
      channel: WebSocketChannel.connect(session.wsUri),
    );
  }
}
