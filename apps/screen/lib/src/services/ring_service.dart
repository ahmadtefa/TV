import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

/// Calls into the Android side. Kept as a plain function so the ring can be
/// tested without a device.
typedef RingInvoker = Future<void> Function(String method, Map<String, Object?> args);

/// The bell behind a manager call.
///
/// The manager sets the switch, the level and the longest ring; this class
/// turns those into one start and one stop, and never starts the bell twice
/// for a call that is already ringing.
class RingService {
  RingService(this._invoke);

  final RingInvoker _invoke;
  bool _ringing = false;

  bool get ringing => _ringing;

  /// Starts the bell for a call. A call that ends sooner than the ring's own
  /// limit stops it earlier, and a muted or switched-off ring stays silent.
  Future<void> start(RingConfig config, {int callTimeoutSec = 0}) async {
    final ring = config.normalized;
    var seconds = ring.seconds;
    if (callTimeoutSec > 0 && callTimeoutSec < seconds) seconds = callTimeoutSec;
    if (!ring.enabled || ring.volume <= 0 || seconds <= 0) {
      await stop();
      return;
    }
    if (_ringing) return;
    _ringing = true;
    await _invoke('ringStart', {
      'volume': ring.volume,
      'seconds': seconds.clamp(RingConfig.minSeconds, RingConfig.maxSeconds),
    });
  }

  Future<void> stop() async {
    if (!_ringing) return;
    _ringing = false;
    await _invoke('ringStop', const {});
  }
}
