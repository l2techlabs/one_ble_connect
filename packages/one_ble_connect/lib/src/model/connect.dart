/// Options of `BleCentral.connect` (api.md §3).
final class ConnectOptions {
  /// Creates connect options.
  const ConnectOptions({
    this.timeout = const Duration(seconds: 15),
    this.reconnect = const ReconnectPolicy.none(),
    this.requestMtu = true,
    this.discover = true,
    this.operationTimeout = const Duration(seconds: 10),
  });

  /// How long the initial attempt may take until the link is up, whatever [reconnect] says
  /// (B-CN-3; D-20 default 15 s). Must be positive.
  final Duration timeout;

  /// What the session does after an unexpected disconnect (D-10). Default `none`.
  final ReconnectPolicy reconnect;

  /// Request a larger MTU right after connecting (hint H-3; Android asks for 517, D-4). A failed
  /// request is logged, not fatal (B-CN-2).
  final bool requestMtu;

  /// Discover services before `connect` completes (D-23). A failed discovery fails `connect`.
  final bool discover;

  /// Default timeout of each GATT operation of the session (D-20 default 10 s); also bounds the
  /// MTU request and the discovery that `connect` runs. Must be positive.
  final Duration operationTimeout;
}

/// What a session does after an unexpected disconnect (D-10).
sealed class ReconnectPolicy {
  /// No reconnect: the session closes.
  const factory ReconnectPolicy.none() = NoReconnect;

  /// Dart-driven direct connects with exponential backoff and ±20 % jitter. [maxAttempts] null =
  /// until `disconnect()`.
  const factory ReconnectPolicy.backoff({
    int? maxAttempts,
    Duration initialDelay,
    Duration maxDelay,
    double factor,
  }) = BackoffReconnect;

  /// OS-driven: Android autoConnect=true, iOS pending connect. Waits without a timeout until the
  /// device returns or `disconnect()` is called.
  const factory ReconnectPolicy.system() = SystemReconnect;
}

/// [ReconnectPolicy.none].
final class NoReconnect implements ReconnectPolicy {
  /// Creates the policy.
  const NoReconnect();
}

/// [ReconnectPolicy.backoff].
final class BackoffReconnect implements ReconnectPolicy {
  /// Creates the policy.
  const BackoffReconnect({
    this.maxAttempts,
    this.initialDelay = const Duration(seconds: 1),
    this.maxDelay = const Duration(seconds: 30),
    this.factor = 2.0,
  });

  /// Attempts before giving up; null = until `disconnect()`.
  final int? maxAttempts;

  /// Delay before the first attempt.
  final Duration initialDelay;

  /// Upper bound of the delay.
  final Duration maxDelay;

  /// Growth of the delay per attempt.
  final double factor;
}

/// [ReconnectPolicy.system].
final class SystemReconnect implements ReconnectPolicy {
  /// Creates the policy.
  const SystemReconnect();
}
