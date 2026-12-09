import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';

/// The Arabic name of the request the manager sent, so the line on the screen
/// says what arrived instead of a URL path.
String commandName(String path) => switch (path) {
      '/api/v1/call' => 'نداء',
      '/api/v1/playlist' => 'قائمة العرض',
      '/api/v1/apply' => 'تطبيق العرض',
      '/api/v1/upload' => 'رفع ملف',
      '/api/v1/space/check' => 'فحص المساحة',
      '/api/v1/ticker' => 'الشريط',
      '/api/v1/mode' => 'الوضع',
      '/api/v1/brightness' => 'الإضاءة',
      '/api/v1/brand' => 'اسم المحل',
      '/api/v1/brand/logo' => 'اللوجو',
      '/api/v1/display' => 'إعدادات العرض',
      '/api/v1/live/start' => 'بث مباشر',
      '/api/v1/live/stop' => 'إيقاف البث',
      '/api/v1/kiosk/exit' => 'خروج من الكيوسك',
      '/api/v1/kiosk/password' => 'كلمة الكيوسك',
      '/api/v1/diagnostics/show' => 'فتح التشخيص',
      '/api/v1/pair' => 'ربط',
      '/api/v1/pair/reset' => 'إلغاء الربط',
      '/ws' => 'اتصال المدير',
      _ => path,
    };

/// `HH:mm:ss` on the screen's own clock.
String clockOf(DateTime at) => '${at.hour.toString().padLeft(2, '0')}:'
    '${at.minute.toString().padLeft(2, '0')}:'
    '${at.second.toString().padLeft(2, '0')}';

/// The always-on line: the build on the screen, whether the manager is linked
/// to it, and the last thing the manager asked for with its time and the
/// answer the screen gave. A screen that shows this cannot fail in silence:
/// no call arriving leaves «مفيش أوامر لسه» or an old time on it.
String buildHealthLine({
  required int versionCode,
  required bool managerConnected,
  RequestNote? lastCommand,
}) {
  final buffer = StringBuffer('نسخة $versionCode');
  buffer.write(' • ');
  buffer.write(managerConnected ? 'المدير: متصل' : 'المدير: غير متصل');
  buffer.write(' • ');
  if (lastCommand == null) {
    buffer.write('آخر أمر: مفيش أوامر لسه');
  } else {
    buffer.write('آخر أمر: ${commandName(lastCommand.path)} '
        '${clockOf(lastCommand.at)} (${lastCommand.status})');
  }
  return buffer.toString();
}

/// The newest thing that went wrong, in red beside the status line. It says
/// why, not which request: the line already names the request, its time and
/// its answer. Empty when nothing has gone wrong.
String buildAlarmLine({
  RequestNote? lastCommand,
  ({String file, String reason, DateTime at})? playerError,
  String missingFile = '',
}) {
  final refused = lastCommand != null && !lastCommand.ok ? lastCommand : null;
  final playerAt = playerError?.at;
  if (refused != null && (playerAt == null || !playerAt.isAfter(refused.at))) {
    if (refused.error.isEmpty) return 'الأمر اترفض (${refused.status})';
    return 'مرفوض: ${refused.error}';
  }
  if (playerError != null) {
    return 'خطأ فيديو: ${playerError.file} — ${playerError.reason}';
  }
  if (missingFile.isNotEmpty) {
    return 'ملف مش موجود على الفلاشة: $missingFile';
  }
  return '';
}
