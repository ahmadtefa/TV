import 'package:flutter/foundation.dart';

/// What the screen knows about the last manager call: when it arrived, whether
/// the overlay was asked for, and how the pause and the bell went. Without it a
/// call that never showed leaves no trace anywhere.
class CallLog {
  CallLog({required this.id, required this.from, DateTime? arrivedAt})
      : arrivedAt = arrivedAt ?? DateTime.now();

  final String id;
  final String from;
  final DateTime arrivedAt;

  /// The overlay was put on the screen (before the pause and the bell).
  bool overlayRequested = false;

  /// A frame with the overlay was painted.
  bool overlayDrawn = false;

  /// `ok`, or `error: <text>` for each step that failed.
  String pauseResult = '';
  String ringResult = '';

  Map<String, Object?> toJson() => {
        'id': id,
        'from': from,
        'arrivedAt': arrivedAt.toUtc().toIso8601String(),
        'overlayRequested': overlayRequested,
        'overlayDrawn': overlayDrawn,
        'pause': pauseResult,
        'ring': ringResult,
      };

  /// One line for the diagnostics window.
  String get line {
    final time = arrivedAt.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return 'آخر نداء: ${from.isEmpty ? '—' : from} · '
        '${two(time.hour)}:${two(time.minute)}:${two(time.second)} · '
        'الشاشة: ${overlayDrawn ? 'اترسمت' : (overlayRequested ? 'اتطلبت' : 'لا')} · '
        'إيقاف العرض: $pauseResult · الجرس: $ringResult';
  }
}

/// Runs one call in the order that keeps the overlay safe: the overlay goes
/// first, then the pause, then the bell, each one alone in its own try, so a
/// player that cannot pause or a bell that cannot start never stops the
/// overlay from showing.
Future<void> runCallSteps({
  required CallLog log,
  required VoidCallback showOverlay,
  required Future<void> Function() pause,
  required Future<void> Function() ring,
}) async {
  try {
    showOverlay();
    log.overlayRequested = true;
  } on Object catch (error) {
    log.overlayRequested = false;
    debugPrint('call overlay failed: $error');
  }
  try {
    await pause();
    log.pauseResult = 'ok';
  } on Object catch (error) {
    log.pauseResult = 'error: $error';
    debugPrint('call pause failed: $error');
  }
  try {
    await ring();
    log.ringResult = 'ok';
  } on Object catch (error) {
    log.ringResult = 'error: $error';
    debugPrint('call bell failed: $error');
  }
}
