class RelayEndpointPool {
  RelayEndpointPool({
    Iterable<String> origins = const [],
    this.baseCooldown = const Duration(seconds: 15),
    this.maxCooldown = const Duration(minutes: 5),
  }) {
    for (final raw in origins) {
      final normalized = normalizeOrigin(raw);
      if (normalized.isNotEmpty && !_states.containsKey(normalized)) {
        _order.add(normalized);
        _states[normalized] = _EndpointState();
      }
    }
  }

  final Duration baseCooldown;
  final Duration maxCooldown;

  final List<String> _order = [];
  final Map<String, _EndpointState> _states = {};

  static String normalizeOrigin(String value) {
    if (value.isEmpty) return '';
    final uri = Uri.tryParse(value);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw ArgumentError.value(
        value,
        'origin',
        'Relay URL must be an HTTP(S) origin without credentials or path.',
      );
    }
    return uri.origin;
  }

  List<String> get origins => List.unmodifiable(_order);

  List<String> orderedCandidates(DateTime now) {
    final ready = <String>[];
    final cooling = <String>[];

    for (final origin in _order) {
      final until = _states[origin]?.cooldownUntil;
      if (until == null || !until.isAfter(now)) {
        ready.add(origin);
      } else {
        cooling.add(origin);
      }
    }

    cooling.sort((a, b) {
      final ua = _states[a]!.cooldownUntil!;
      final ub = _states[b]!.cooldownUntil!;
      return ua.compareTo(ub);
    });

    return [...ready, ...cooling];
  }

  void recordSuccess(String origin) {
    final state = _states[origin];
    if (state == null) return;
    state.failures = 0;
    state.cooldownUntil = null;
  }

  void recordFailure(String origin, DateTime now) {
    final state = _states[origin];
    if (state == null) return;
    state.failures += 1;
    final exp = state.failures - 1;
    final factor = exp >= 10 ? 1024 : (1 << exp);
    final rawMs = baseCooldown.inMilliseconds * factor;
    final cappedMs = rawMs > maxCooldown.inMilliseconds
        ? maxCooldown.inMilliseconds
        : rawMs;
    state.cooldownUntil = now.add(Duration(milliseconds: cappedMs));
  }
}

class _EndpointState {
  int failures = 0;
  DateTime? cooldownUntil;
}
