import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shadowspeak_app/services/backend_auth_client.dart';

const _baseUrl = 'https://backend.example.test/api/v1';
const _challengeId = '12345678-1234-5678-9abc-def012345678';

final _nonce = Uint8List.fromList(List<int>.generate(32, (i) => i));
final _publicKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 32));
final _signature = Uint8List.fromList(List<int>.generate(64, (i) => i + 64));

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

http.Response _json(int status, Map<String, dynamic> body) =>
    http.Response(jsonEncode(body), status,
        headers: {'content-type': 'application/json'});

Map<String, dynamic> _challenge() => {
      'challenge_id': _challengeId,
      'nonce': _b64(_nonce),
    };

Map<String, dynamic> _tokens() => {
      'access_token': 'access-test',
      'refresh_token': 'refresh-test',
      'account_id': 'account-test',
      'device_id': 'device-test',
      'status': 'recovered',
    };

class _MemoryTokenStore implements BackendTokenStore {
  Map<String, String>? tokens;
  int stores = 0;
  int loads = 0;
  int deletes = 0;
  bool failStore = false;
  bool refreshPending = false;
  bool failMarkRefreshPending = false;
  bool failClearRefreshPending = false;

  @override
  Future<void> markRefreshPending() async {
    if (failMarkRefreshPending) {
      throw StateError('simulated marker persistence failure');
    }
    refreshPending = true;
  }

  @override
  Future<bool> hasPendingRefresh() async => refreshPending;

  @override
  Future<void> clearRefreshPending() async {
    if (failClearRefreshPending) {
      throw StateError('simulated marker clear failure');
    }
    refreshPending = false;
  }

  @override
  Future<void> store({
    required String accessToken,
    required String refreshToken,
  }) async {
    stores++;
    if (failStore) throw StateError('simulated secure-store failure');
    tokens = {
      'access_token': accessToken,
      'refresh_token': refreshToken,
    };
  }

  @override
  Future<Map<String, String>?> load() async {
    loads++;
    return tokens == null ? null : Map<String, String>.from(tokens!);
  }

  @override
  Future<void> delete() async {
    deletes++;
    tokens = null;
  }
}

class _FakeSigner implements BackendDeviceSigner {
  final List<Uint8List> signedMessages = [];

  @override
  Uint8List publicKey(String identitySeed) => Uint8List.fromList(_publicKey);

  @override
  Uint8List sign(String identitySeed, Uint8List message) {
    signedMessages.add(Uint8List.fromList(message));
    return Uint8List.fromList(_signature);
  }
}

BackendAuthClient _client({
  required http.Client httpClient,
  required _MemoryTokenStore store,
  required _FakeSigner signer,
}) {
  return BackendAuthClient(
    client: httpClient,
    tokenStore: store,
    deviceSigner: signer,
    baseUrl: _baseUrl,
  );
}

void main() {
  group('BackendAuthClient device recovery', () {
    test(
        'recovers session, signs the exact domain-separated message and stores both tokens',
        () async {
      final store = _MemoryTokenStore();
      final signer = _FakeSigner();
      final requests = <http.Request>[];

      final httpClient = MockClient((request) async {
        requests.add(request);

        if (request.url.path.endsWith('/auth/device-challenges')) {
          return _json(200, _challenge());
        }

        if (request.url.path.endsWith('/auth/device-login')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['challenge_id'], _challengeId);
          expect(body['nonce'], _b64(_nonce));
          expect(body['device_public_key'], _b64(_publicKey));
          expect(body['signature'], _b64(_signature));
          return _json(200, _tokens());
        }

        fail('Unexpected request: ${request.method} ${request.url}');
      });

      final client = _client(
        httpClient: httpClient,
        store: store,
        signer: signer,
      );

      final result = await client.recoverDeviceSession(
        identitySeed: 'test-seed',
      );

      final expectedMessage = <int>[
        ...utf8.encode('SHADOWSPEAK_DEVICE_LOGIN_V1'),
        ...[
          0x12,
          0x34,
          0x56,
          0x78,
          0x12,
          0x34,
          0x56,
          0x78,
          0x9a,
          0xbc,
          0xde,
          0xf0,
          0x12,
          0x34,
          0x56,
          0x78,
        ],
        ..._nonce,
        ..._publicKey,
      ];

      expect(signer.signedMessages, hasLength(1));
      expect(signer.signedMessages.single, orderedEquals(expectedMessage));
      expect(result['account_id'], 'account-test');
      expect(result['device_id'], 'device-test');
      expect(result['status'], 'recovered');
      expect(store.tokens, {
        'access_token': 'access-test',
        'refresh_token': 'refresh-test',
      });
      expect(store.stores, 1);
      expect(requests, hasLength(2));
      expect(requests.first.url.path, endsWith('/auth/device-challenges'));
      expect(requests.last.url.path, endsWith('/auth/device-login'));

      client.dispose();
    });

    test('maps only challenge endpoint HTTP 404 to device-not-found', () async {
      final store = _MemoryTokenStore();
      final signer = _FakeSigner();
      var requestCount = 0;

      final client = _client(
        httpClient: MockClient((request) async {
          requestCount++;
          return _json(404, {'error': 'not found'});
        }),
        store: store,
        signer: signer,
      );

      await expectLater(
        client.recoverDeviceSession(identitySeed: 'test-seed'),
        throwsA(isA<BackendDeviceNotFoundException>()),
      );

      expect(requestCount, 1);
      expect(store.stores, 0);
      expect(signer.signedMessages, isEmpty);
      client.dispose();
    });

    for (final status in [400, 401, 403, 429, 500, 503]) {
      test('does not classify challenge HTTP $status as device-not-found',
          () async {
        final store = _MemoryTokenStore();
        final signer = _FakeSigner();

        final client = _client(
          httpClient: MockClient((request) async => _json(status, {})),
          store: store,
          signer: signer,
        );

        await expectLater(
          client.recoverDeviceSession(identitySeed: 'test-seed'),
          throwsA(
            isA<BackendHttpException>().having(
              (error) => error.statusCode,
              'statusCode',
              status,
            ),
          ),
        );

        expect(store.stores, 0);
        expect(signer.signedMessages, isEmpty);
        client.dispose();
      });
    }

    test('device-login HTTP 401 is not converted into device-not-found',
        () async {
      final store = _MemoryTokenStore();
      final signer = _FakeSigner();
      var registrationRequests = 0;

      final client = _client(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/device-challenges')) {
            return _json(200, _challenge());
          }
          if (request.url.path.endsWith('/auth/device-login')) {
            return _json(401, {'error': 'unauthorized'});
          }
          if (request.url.path.endsWith('/auth/register')) {
            registrationRequests++;
          }
          return _json(500, {});
        }),
        store: store,
        signer: signer,
      );

      await expectLater(
        client.recoverDeviceSession(identitySeed: 'test-seed'),
        throwsA(
          isA<BackendHttpException>().having(
            (error) => error.statusCode,
            'statusCode',
            401,
          ),
        ),
      );

      expect(registrationRequests, 0);
      expect(store.stores, 0);
      client.dispose();
    });

    test('does not store incomplete token responses', () async {
      final store = _MemoryTokenStore();
      final signer = _FakeSigner();

      final client = _client(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/device-challenges')) {
            return _json(200, _challenge());
          }
          return _json(200, {
            'access_token': 'access-only',
            'device_id': 'device-test',
          });
        }),
        store: store,
        signer: signer,
      );

      await expectLater(
        client.recoverDeviceSession(identitySeed: 'test-seed'),
        throwsA(isA<FormatException>()),
      );

      expect(store.stores, 0);
      expect(store.tokens, isNull);
      client.dispose();
    });

    test('reports secure-store failure instead of claiming recovery succeeded',
        () async {
      final store = _MemoryTokenStore()..failStore = true;
      final signer = _FakeSigner();

      final client = _client(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/device-challenges')) {
            return _json(200, _challenge());
          }
          return _json(200, _tokens());
        }),
        store: store,
        signer: signer,
      );

      await expectLater(
        client.recoverDeviceSession(identitySeed: 'test-seed'),
        throwsA(isA<StateError>()),
      );

      expect(store.stores, 1);
      expect(store.tokens, isNull);
      client.dispose();
    });

    test('rejects malformed challenge nonce before signing or login', () async {
      final store = _MemoryTokenStore();
      final signer = _FakeSigner();
      var loginRequests = 0;

      final client = _client(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/device-challenges')) {
            return _json(200, {
              'challenge_id': _challengeId,
              'nonce': _b64([1, 2, 3]),
            });
          }
          if (request.url.path.endsWith('/auth/device-login')) {
            loginRequests++;
          }
          return _json(500, {});
        }),
        store: store,
        signer: signer,
      );

      await expectLater(
        client.recoverDeviceSession(identitySeed: 'test-seed'),
        throwsA(isA<FormatException>()),
      );

      expect(loginRequests, 0);
      expect(signer.signedMessages, isEmpty);
      expect(store.stores, 0);
      client.dispose();
    });
  });

  group('BackendAuthClient durable refresh guard', () {
    test('persists pending state before sending refresh request', () async {
      final store = _MemoryTokenStore()
        ..tokens = {
          'access_token': 'expired-access',
          'refresh_token': 'old-refresh',
        };
      var refreshRequests = 0;

      final client = _client(
        store: store,
        signer: _FakeSigner(),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/me')) {
            return _json(401, {});
          }
          if (request.url.path.endsWith('/auth/refresh')) {
            refreshRequests++;
            expect(store.refreshPending, isTrue);
            throw Exception('simulated connection loss');
          }
          return _json(500, {});
        }),
      );

      await expectLater(
        client.getMe(),
        throwsA(isA<StateError>()),
      );

      expect(refreshRequests, 1);
      expect(store.refreshPending, isTrue);
      client.dispose();
    });

    test('a new client refuses refresh when previous process left marker',
        () async {
      final store = _MemoryTokenStore()
        ..tokens = {
          'access_token': 'expired-access',
          'refresh_token': 'old-refresh',
        }
        ..refreshPending = true;

      var requests = 0;
      final client = _client(
        store: store,
        signer: _FakeSigner(),
        httpClient: MockClient((request) async {
          requests++;
          return _json(200, {'id': 'unexpected'});
        }),
      );

      await expectLater(
        client.getMe(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message.toString(),
            'message',
            contains('Gerätesitzung wiederherstellen'),
          ),
        ),
      );

      expect(requests, 0);
      expect(store.refreshPending, isTrue);
      client.dispose();
    });

    test('does not send refresh if durable marker cannot be stored', () async {
      final store = _MemoryTokenStore()
        ..tokens = {
          'access_token': 'expired-access',
          'refresh_token': 'old-refresh',
        }
        ..failMarkRefreshPending = true;

      var refreshRequests = 0;
      final client = _client(
        store: store,
        signer: _FakeSigner(),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/me')) {
            return _json(401, {});
          }
          if (request.url.path.endsWith('/auth/refresh')) {
            refreshRequests++;
          }
          return _json(500, {});
        }),
      );

      await expectLater(client.getMe(), throwsA(isA<StateError>()));
      expect(refreshRequests, 0);
      expect(store.refreshPending, isFalse);
      client.dispose();
    });

    test('clears marker only after new token pair is stored', () async {
      final store = _MemoryTokenStore()
        ..tokens = {
          'access_token': 'expired-access',
          'refresh_token': 'old-refresh',
        };

      final client = _client(
        store: store,
        signer: _FakeSigner(),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/me')) {
            final authorization = request.headers['authorization'];
            if (authorization == 'Bearer new-access') {
              return _json(200, {'id': 'account-test'});
            }
            return _json(401, {});
          }
          if (request.url.path.endsWith('/auth/refresh')) {
            expect(store.refreshPending, isTrue);
            return _json(200, {
              'access_token': 'new-access',
              'refresh_token': 'new-refresh',
            });
          }
          return _json(500, {});
        }),
      );

      final result = await client.getMe();

      expect(result['id'], 'account-test');
      expect(store.tokens, {
        'access_token': 'new-access',
        'refresh_token': 'new-refresh',
      });
      expect(store.refreshPending, isFalse);
      client.dispose();
    });

    test('keeps marker if clearing it fails after new tokens are stored',
        () async {
      final store = _MemoryTokenStore()
        ..tokens = {
          'access_token': 'expired-access',
          'refresh_token': 'old-refresh',
        }
        ..failClearRefreshPending = true;

      final client = _client(
        store: store,
        signer: _FakeSigner(),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/me')) {
            return _json(401, {});
          }
          if (request.url.path.endsWith('/auth/refresh')) {
            return _json(200, {
              'access_token': 'new-access',
              'refresh_token': 'new-refresh',
            });
          }
          return _json(500, {});
        }),
      );

      await expectLater(client.getMe(), throwsA(isA<StateError>()));

      expect(store.tokens?['access_token'], 'new-access');
      expect(store.tokens?['refresh_token'], 'new-refresh');
      expect(store.refreshPending, isTrue);
      client.dispose();
    });

    test('keeps marker if new token pair cannot be stored', () async {
      final store = _MemoryTokenStore()
        ..tokens = {
          'access_token': 'expired-access',
          'refresh_token': 'old-refresh',
        }
        ..failStore = true;

      final client = _client(
        store: store,
        signer: _FakeSigner(),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/me')) {
            return _json(401, {});
          }
          if (request.url.path.endsWith('/auth/refresh')) {
            return _json(200, {
              'access_token': 'new-access',
              'refresh_token': 'new-refresh',
            });
          }
          return _json(500, {});
        }),
      );

      await expectLater(client.getMe(), throwsA(isA<StateError>()));
      expect(store.refreshPending, isTrue);
      expect(store.tokens?['refresh_token'], 'old-refresh');
      client.dispose();
    });
  });
}
