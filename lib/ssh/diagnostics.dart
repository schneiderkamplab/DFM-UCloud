// Only fixed events cross this boundary. Never store raw SSH exceptions,
// fingerprints, user input, commands or terminal data.
enum SshEvent {
  key('Preparing private key'),
  password('Preparing password login'),
  retry('Reconnecting'),
  connecting('Connecting to SSH server'),
  tcp('Network connection established'),
  verify('Checking server fingerprint'),
  trusted('Host verified • authenticating'),
  authenticated('Authenticated • requesting terminal'),
  ready('Terminal opened'),
  connect('Server unreachable'),
  timeout('Connection timed out'),
  handshake('Handshake failed'),
  negotiation('No compatible SSH algorithms'),
  hostAlgorithm('No compatible server host key algorithm'),
  keyExchange('No compatible key exchange algorithm'),
  cipher('No compatible encryption cipher'),
  mac('No compatible packet authentication algorithm'),
  host('Host verification failed'),
  auth('Authentication rejected'),
  authClosed('Disconnected during authentication'),
  invalidKey('Key could not be loaded'),
  pty('Terminal allocation failed'),
  exec('Shell or command request failed'),
  closed('Connection closed'),
  protocol('SSH protocol error'),
  failed('Attempt ended');

  const SshEvent(this.label);
  final String label;

  static SshEvent failure(Object? code) => switch (code) {
    'key' => invalidKey,
    'ssh' => protocol,
    'host' => host,
    'connect' => connect,
    'timeout' => timeout,
    'handshake' => handshake,
    'negotiation' => negotiation,
    'hostAlgorithm' => hostAlgorithm,
    'keyExchange' => keyExchange,
    'cipher' => cipher,
    'mac' => mac,
    'auth' => auth,
    'authClosed' => authClosed,
    'closed' => closed,
    'pty' => pty,
    'exec' => exec,
    _ => failed,
  };
}

class SshLog {
  final _clock = Stopwatch();
  final _entries = <String>[];
  String get text => _entries.join('\n');
  bool get isEmpty => _entries.isEmpty;

  void begin({required bool useKey, required bool retry}) {
    if (!retry) {
      _entries.clear();
      _clock.reset();
    }
    _clock.start();
    add(
      retry
          ? SshEvent.retry
          : useKey
          ? SshEvent.key
          : SshEvent.password,
    );
  }

  void add(SshEvent event) {
    if (_entries.length == 48) _entries.removeAt(0);
    final seconds = (_clock.elapsedMilliseconds / 1000).toStringAsFixed(2);
    _entries.add('${seconds}s  ${event.label}');
  }
}
