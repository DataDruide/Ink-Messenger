import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'device_identity.dart';
import 'privacy_bridge.dart';

class BackendHttpException implements Exception {
  const BackendHttpException(this.statusCode);

  final int statusCode;

  @override
  String toString() => 'Backend-Anfrage fehlgeschlagen (HTTP $statusCode).';
}

class BackendDeviceNotFoundException implements Exception {
  const BackendDeviceNotFoundException();

  @override
  String toString() =>
      'Dieses Gerät ist beim Backend nicht registriert oder wurde widerrufen.';
}

/// Austauschbare Ablage für das atomare Backend-Tokenpaar.
abstract interface class BackendTokenStore {
  Future<void> store({
    required String accessToken,
    required String refreshToken,
  });

  Future<Map<String, String>?> load();

  Future<void> delete();

  Future<void> markRefreshPending();

  Future<bool> hasPendingRefresh();

  Future<void> clearRefreshPending();
}

/// Produktive Ablage: native sichere Speicherung über PrivacyBridge.
class PrivacyBridgeBackendTokenStore implements BackendTokenStore {
  const PrivacyBridgeBackendTokenStore();

  @override
  Future<void> store({
    required String accessToken,
    required String refreshToken,
  }) {
    return PrivacyBridge.storeBackendTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
  }

  @override
  Future<Map<String, String>?> load() {
    return PrivacyBridge.loadBackendTokens();
  }

  @override
  Future<void> delete() {
    return PrivacyBridge.deleteBackendTokens();
  }

  @override
  Future<void> markRefreshPending() {
    return PrivacyBridge.markBackendRefreshPending();
  }

  @override
  Future<bool> hasPendingRefresh() {
    return PrivacyBridge.hasPendingBackendRefresh();
  }

  @override
  Future<void> clearRefreshPending() {
    return PrivacyBridge.clearBackendRefreshPending();
  }
}

/// Austauschbare Geräte-Kryptografie für native App und isolierte Tests.
abstract interface class BackendDeviceSigner {
  Uint8List publicKey(String identitySeed);

  Uint8List sign(String identitySeed, Uint8List message);
}

class NativeBackendDeviceSigner implements BackendDeviceSigner {
  const NativeBackendDeviceSigner();

  @override
  Uint8List publicKey(String identitySeed) =>
      DeviceIdentity.publicKey(identitySeed);

  @override
  Uint8List sign(String identitySeed, Uint8List message) =>
      DeviceIdentity.sign(identitySeed, message);
}

class BackendAuthClient {
  BackendAuthClient({
    http.Client? client,
    BackendTokenStore? tokenStore,
    BackendDeviceSigner? deviceSigner,
    String? baseUrl,
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _tokenStore = tokenStore ?? const PrivacyBridgeBackendTokenStore(),
        _deviceSigner = deviceSigner ?? const NativeBackendDeviceSigner(),
        _baseUrl = baseUrl;

  final http.Client _client;
  final bool _ownsClient;
  final BackendTokenStore _tokenStore;
  final BackendDeviceSigner _deviceSigner;
  final String? _baseUrl;

  Future<void>? _refreshInFlight;
  bool _refreshOutcomeUnknown = false;

  static String get defaultBaseUrl {
    const configured = String.fromEnvironment('SHADOWSPEAK_BACKEND_URL');

    if (configured.isNotEmpty) return configured;

    if (kReleaseMode) return '';

    if (Platform.isAndroid) {
      return 'http://10.0.2.2:8090/api/v1';
    }

    return 'http://127.0.0.1:8090/api/v1';
  }

  Uri _uri(String path) {
    final configured = (_baseUrl ?? defaultBaseUrl).trim();

    if (configured.isEmpty) {
      throw StateError(
        'Backend-URL fehlt. SHADOWSPEAK_BACKEND_URL konfigurieren.',
      );
    }

    final normalized = configured.replaceFirst(RegExp(r'/+$'), '');
    final uri = Uri.parse('$normalized$path');

    if (!uri.hasScheme ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' && !(kDebugMode && uri.scheme == 'http'))) {
      throw StateError('Unsichere oder ungültige Backend-URL.');
    }

    return uri;
  }

  static String _b64(Uint8List bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static Uint8List _decodeB64(String value) {
    return Uint8List.fromList(base64Url.decode(
      base64Url.normalize(value),
    ));
  }

  static Uint8List _uuidBytes(String value) {
    final hex = value.replaceAll('-', '');

    if (!RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(hex)) {
      throw const FormatException('Ungültige Challenge-ID.');
    }

    return Uint8List.fromList([
      for (var i = 0; i < 32; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ]);
  }

  static Uint8List _registrationMessage(
    String challengeId,
    Uint8List nonce,
    Uint8List publicKey,
  ) {
    if (nonce.length != 32 || publicKey.length != 32) {
      throw const FormatException('Ungültige Challenge-Daten.');
    }

    final builder = BytesBuilder(copy: false)
      ..add(utf8.encode('SHADOWSPEAK_DEVICE_REGISTRATION_V1'))
      ..add(_uuidBytes(challengeId))
      ..add(nonce)
      ..add(publicKey);

    return builder.takeBytes();
  }

  static Uint8List _deviceLoginMessage(
    String challengeId,
    Uint8List nonce,
    Uint8List publicKey,
  ) {
    if (nonce.length != 32 || publicKey.length != 32) {
      throw const FormatException('Ungültige Geräte-Challenge-Daten.');
    }

    final builder = BytesBuilder(copy: false)
      ..add(utf8.encode('SHADOWSPEAK_DEVICE_LOGIN_V1'))
      ..add(_uuidBytes(challengeId))
      ..add(nonce)
      ..add(publicKey);

    return builder.takeBytes();
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final response = await _client
        .post(
          _uri(path),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw BackendHttpException(response.statusCode);
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Ungültige Backend-Antwort.');
    }

    return decoded;
  }

  Future<Map<String, dynamic>> registerDevice({
    required String identitySeed,
    String? displayName,
  }) async {
    final publicKey = _deviceSigner.publicKey(identitySeed);
    final publicKeyEncoded = _b64(publicKey);

    final challenge = await _post('/auth/challenges', {
      'device_public_key': publicKeyEncoded,
    });

    final challengeId = challenge['challenge_id'];
    final nonceEncoded = challenge['nonce'];

    if (challengeId is! String || nonceEncoded is! String) {
      throw const FormatException('Backend-Challenge unvollständig.');
    }

    final nonce = _decodeB64(nonceEncoded);
    final message = _registrationMessage(
      challengeId,
      nonce,
      publicKey,
    );

    final signature = _deviceSigner.sign(identitySeed, message);

    final name = displayName?.trim();

    final registration = await _post('/auth/register', {
      'challenge_id': challengeId,
      'nonce': nonceEncoded,
      'device_public_key': publicKeyEncoded,
      'signature': _b64(signature),
      if (name != null && name.isNotEmpty) 'display_name': name,
    });

    final accessToken = registration['access_token'];
    final refreshToken = registration['refresh_token'];

    if (accessToken is! String ||
        refreshToken is! String ||
        accessToken.isEmpty ||
        refreshToken.isEmpty) {
      throw const FormatException(
          'Backend lieferte keine gültigen Sitzungstoken.');
    }

    await _storeTokensAndClearRefreshMarker(
      accessToken: accessToken,
      refreshToken: refreshToken,
    );

    return {
      'account_id': registration['account_id'],
      'device_id': registration['device_id'],
      'status': registration['status'],
    };
  }

  Future<Map<String, dynamic>> recoverDeviceSession({
    required String identitySeed,
  }) async {
    final publicKey = _deviceSigner.publicKey(identitySeed);
    final publicKeyEncoded = _b64(publicKey);

    late final Map<String, dynamic> challenge;
    try {
      challenge = await _post('/auth/device-challenges', {
        'device_public_key': publicKeyEncoded,
      });
    } on BackendHttpException catch (error) {
      if (error.statusCode == 404) {
        throw const BackendDeviceNotFoundException();
      }
      rethrow;
    }

    final challengeId = challenge['challenge_id'];
    final nonceEncoded = challenge['nonce'];
    if (challengeId is! String || nonceEncoded is! String) {
      throw const FormatException('Backend-Geräte-Challenge unvollständig.');
    }

    final nonce = _decodeB64(nonceEncoded);
    if (nonce.length != 32) {
      throw const FormatException('Backend-Nonce hat eine ungültige Länge.');
    }

    final message = _deviceLoginMessage(challengeId, nonce, publicKey);
    final signature = _deviceSigner.sign(identitySeed, message);

    final recovery = await _post('/auth/device-login', {
      'challenge_id': challengeId,
      'nonce': nonceEncoded,
      'device_public_key': publicKeyEncoded,
      'signature': _b64(signature),
    });

    final accessToken = recovery['access_token'];
    final refreshToken = recovery['refresh_token'];
    if (accessToken is! String ||
        refreshToken is! String ||
        accessToken.isEmpty ||
        refreshToken.isEmpty) {
      throw const FormatException(
        'Backend lieferte keine gültigen Wiederherstellungs-Token.',
      );
    }

    await _storeTokensAndClearRefreshMarker(
      accessToken: accessToken,
      refreshToken: refreshToken,
    );

    return {
      'account_id': recovery['account_id'],
      'device_id': recovery['device_id'],
      'status': recovery['status'],
    };
  }

  Future<Map<String, dynamic>> getMe() async {
    if (await _tokenStore.hasPendingRefresh()) {
      _refreshOutcomeUnknown = true;
      throw StateError(
        'Ein vorheriger Refresh wurde möglicherweise verarbeitet. '
        'Bitte Gerätesitzung wiederherstellen.',
      );
    }

    var tokens = await _tokenStore.load();

    if (tokens == null) {
      throw StateError('Dieses Gerät ist noch nicht registriert.');
    }

    var response = await _getMe(tokens['access_token']!);

    if (response.statusCode == 401) {
      await _refresh();
      tokens = await _tokenStore.load();

      if (tokens == null) {
        throw StateError('Backend-Sitzung ist nicht mehr verfügbar.');
      }

      response = await _getMe(tokens['access_token']!);
    }

    if (response.statusCode == 401) {
      await _tokenStore.delete();
      throw StateError('Backend-Sitzung wurde abgelehnt.');
    }

    if (response.statusCode != 200) {
      throw StateError(
        'Sitzungsprüfung fehlgeschlagen (HTTP ${response.statusCode}).',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Ungültige Sitzungsantwort.');
    }

    return decoded;
  }

  Future<http.Response> _getMe(String accessToken) {
    return _client.get(
      _uri('/auth/me'),
      headers: {'authorization': 'Bearer $accessToken'},
    ).timeout(const Duration(seconds: 15));
  }

  Future<void> _storeTokensAndClearRefreshMarker({
    required String accessToken,
    required String refreshToken,
  }) async {
    await _tokenStore.store(
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
    await _tokenStore.clearRefreshPending();
    _refreshOutcomeUnknown = false;
  }

  Future<void> _refresh() {
    // Parallele Aufrufer teilen dieselbe laufende Refresh-Anfrage.
    final existing = _refreshInFlight;
    if (existing != null) return existing;

    if (_refreshOutcomeUnknown) {
      throw StateError(
        'Refresh-Ergebnis ist unklar. Keine automatische Wiederholung.',
      );
    }

    late final Future<void> tracked;

    tracked = _performRefresh().whenComplete(() {
      if (identical(_refreshInFlight, tracked)) {
        _refreshInFlight = null;
      }
    });

    _refreshInFlight = tracked;
    return tracked;
  }

  Future<void> _performRefresh() async {
    if (await _tokenStore.hasPendingRefresh()) {
      _refreshOutcomeUnknown = true;
      throw StateError(
        'Refresh-Ergebnis ist unklar. Keine automatische Wiederholung.',
      );
    }

    final tokens = await _tokenStore.load();

    if (tokens == null) {
      throw StateError('Kein gespeichertes Backend-Token vorhanden.');
    }

    // Vor dem Netzwerkzugriff dauerhaft markieren. Ein Absturz ab hier
    // darf niemals zu einer automatischen Wiederholung des alten Tokens führen.
    await _tokenStore.markRefreshPending();

    http.Response response;

    try {
      response = await _client
          .post(
            _uri('/auth/refresh'),
            headers: const {'content-type': 'application/json'},
            body: jsonEncode({
              'refresh_token': tokens['refresh_token'],
            }),
          )
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      // Der Server könnte den alten Refresh-Token bereits verbraucht haben.
      _refreshOutcomeUnknown = true;
      throw StateError(
        'Refresh-Verbindung unterbrochen. Keine Wiederholung mit altem Token.',
      );
    }

    if (response.statusCode == 401) {
      // Erst die ungültige Sitzung entfernen, dann den Marker löschen.
      // Bei einem Fehler bleibt die Refresh-Sperre dadurch erhalten.
      await _tokenStore.delete();
      await _tokenStore.clearRefreshPending();
      _refreshOutcomeUnknown = false;
      throw StateError('Backend-Sitzung ist abgelaufen oder widerrufen.');
    }

    if (response.statusCode != 200) {
      _refreshOutcomeUnknown = true;
      throw StateError(
        'Refresh fehlgeschlagen (HTTP ${response.statusCode}). Keine Wiederholung.',
      );
    }

    try {
      final decoded = jsonDecode(response.body);

      if (decoded is! Map<String, dynamic> ||
          decoded['access_token'] is! String ||
          decoded['refresh_token'] is! String ||
          (decoded['access_token'] as String).isEmpty ||
          (decoded['refresh_token'] as String).isEmpty) {
        throw const FormatException();
      }

      // Erst das neue Token-Paar atomisch speichern, danach den Marker löschen.
      await _storeTokensAndClearRefreshMarker(
        accessToken: decoded['access_token'] as String,
        refreshToken: decoded['refresh_token'] as String,
      );
    } catch (_) {
      _refreshOutcomeUnknown = true;
      throw StateError(
        'Neue Sitzungstoken konnten nicht sicher gespeichert werden.',
      );
    }
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
