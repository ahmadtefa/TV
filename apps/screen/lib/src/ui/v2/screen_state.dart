import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'video_diagnostic.dart';

/// Everything the reception screen can show, as plain data, so the same
/// widgets can be driven by the live service and by the golden tests.
///
/// Every string here is the official text from spec 709 v2.3, written exactly
/// as it appears on the screen.
enum ScreenMode { both, images, videos }

/// One part of the screen, as the layout needs it: where its picture is, how
/// it is fitted, and where it is in its own list.
class SlotView {
  const SlotView({
    required this.id,
    this.title = '',
    this.imagePath,
    this.nextImagePath,
    this.fit = SlotFit.cover,
    this.index = 0,
    this.count = 0,
    this.hasVideo = false,
    this.videoProblem = '',
    this.rotation = 0,
  });

  final String id;
  final String title;

  /// The picture on the flash drive, or null when the part is empty or shows a
  /// video the player owns.
  final String? imagePath;

  /// The picture this part will show next, decoded while this one is on
  /// screen so the swap does not wait for a decode.
  final String? nextImagePath;
  final SlotFit fit;
  final int index;
  final int count;
  final bool hasVideo;

  /// Why this part has no picture: the video file is not on the flash drive, or
  /// the player refused it. Empty while the part is playing.
  final String videoProblem;

  /// Quarter turns clockwise: 0, 90, 180 or 270.
  final int rotation;
}

class ProductCard {
  const ProductCard(this.name, this.tone, this.icon, {this.imagePath});

  final String name;
  final Color tone;
  final IconData icon;

  /// The picture on the flash drive; empty in the golden tests, which draw
  /// the tone block instead.
  final String? imagePath;
}

class VideoCard {
  const VideoCard(this.title);

  final String title;
}

class ScreenView {
  const ScreenView({
    this.storeName = 'كيان',
    this.brandLogoPath,
    this.headerVisible = true,
    this.showDiagnosticsPeek = false,
    this.mode = ScreenMode.both,
    this.slots = const [],
    this.arrangement = Arrangement.single,
    this.gap = 12,
    this.online = true,
    this.backgroundColor = const Color(0xFFFFFFFF),
    this.shadow = true,
    this.products = demoProducts,
    this.videos = demoVideos,
    this.nowVideo = 0,
    this.videoProgress = 0.42,
    this.videoProgressTick,
    this.tickerEnabled = true,
    this.tickerText = demoTicker,
    this.tickerLeftToRight = false,
    this.tickerBackground = '#333333',
    this.tickerColor = '#FFFFFF',
    this.tickerFontFamily = 'Tajawal',
    this.tickerFontSize = 48,
    this.tickerBold = false,
    this.tickerSpeed = 60,
    this.tickerX = 0,
    this.tickerY = 1,
    this.tickerWidth = 1,
    this.callActive = false,
    this.callFrom = '',
    this.receiving = false,
    this.receiveProgress = 0.45,
    this.problemTitle = '',
    this.problemFix = '',
    this.startup = false,
    this.waiting = false,
    this.empty = false,
    this.kioskExit = false,
    this.showDiagnostics = false,
    this.kioskError = false,
    this.storageNote = '',
    this.frameLine = '',
    this.pin = '',
    this.ipLine = '',
    this.showPairing = false,
    this.volumeSummary = '',
    this.diagnostics = const [],
    this.beaconLine = '',
    this.beaconLog = const [],
    this.brokenFiles = const [],
    this.brokenReasons = const {},
    this.healthLine = '',
    this.healthAlarm = '',
    this.videoDiagnostic,
  });

  final String storeName;

  /// The company logo the manager sent, on the flash drive. Null keeps the
  /// logo that ships inside the app.
  final String? brandLogoPath;

  /// The top bar and the status bar. False = the content fills the screen.
  final bool headerVisible;

  /// The diagnostics strip, shown for a few seconds after a tap when the
  /// header is hidden so the signal and storage lines are never lost.
  final bool showDiagnosticsPeek;
  final ScreenMode mode;

  /// The parts of the screen, in order. Empty falls back to the older
  /// two-panel layout.
  final List<SlotView> slots;
  final Arrangement arrangement;

  /// Space between the parts, in logical pixels.
  final int gap;
  final bool online;

  /// The screen's own background, behind the parts and in the margins.
  final Color backgroundColor;

  /// Soft shadows behind light text, so it stays readable over a bright photo.
  final bool shadow;
  final List<ProductCard> products;
  final List<VideoCard> videos;
  final int nowVideo;
  final double videoProgress;

  /// The bar over the video follows this on its own, so a tick of the clip's
  /// clock redraws one line instead of rebuilding the screen.
  final ValueListenable<double>? videoProgressTick;
  final bool tickerEnabled;
  final String tickerText;

  /// Left to right instead of the Arabic right to left.
  final bool tickerLeftToRight;

  /// `#RRGGBB` or `transparent` for a ticker that floats over the content.
  final String tickerBackground;
  final String tickerColor;
  final String tickerFontFamily;
  final int tickerFontSize;
  final bool tickerBold;

  /// Logical pixels per second.
  final int tickerSpeed;

  /// Where the ticker sits, as fractions of the screen, and how wide it is.
  final double tickerX;
  final double tickerY;
  final double tickerWidth;

  /// True when the manager asked for no bar behind the ticker text.
  bool get tickerTransparent {
    final value = tickerBackground.trim().toLowerCase();
    return value.isEmpty || value == 'transparent' || value == 'none';
  }

  /// True when the ticker floats at a chosen place instead of keeping the
  /// full-width strip at the bottom of the screen.
  bool get tickerFloating => !(tickerWidth >= 0.999 && tickerY >= 0.999);
  final bool callActive;

  /// Who is calling, from the manager's `from` field. Empty when the caller
  /// did not say, and then the screen shows the plain word "نداء".
  final String callFrom;
  final bool receiving;
  final double receiveProgress;

  /// Two lines shown in the red box: the problem and how to fix it.
  final String problemTitle;
  final String problemFix;

  final bool startup;

  /// The manager cleared the screen: the logo and the name wait for content.
  final bool waiting;
  final bool empty;
  final bool kioskExit;

  /// The diagnostics panel the manager asked to show, open for a while.
  final bool showDiagnostics;
  final bool kioskError;

  /// A quiet line in the status bar, such as the screen running on its own
  /// storage because no flash drive is plugged in. Never a warning box.
  final String storageNote;

  /// How the screen is really drawing, measured on the device.
  final String frameLine;

  /// The six digits the manager program pairs with.
  final String pin;

  /// The screen's own address on the network, `192.168.1.20:47800`.
  final String ipLine;

  /// True while no office program has paired yet: the code and the address are
  /// on the screen so the manager can be pointed at this screen by hand when
  /// automatic discovery finds nothing.
  final bool showPairing;

  /// Files the screen gave up on, named on the screen so a video the device
  /// cannot decode is visible instead of leaving its part black.
  final List<String> brokenFiles;

  /// The player's own error text for each broken file.
  final Map<String, String> brokenReasons;

  /// A short line in the status bar with how many storage places the screen
  /// can see, so a flash drive that Android mounts but the app cannot write to
  /// is visible without opening anything.
  final String volumeSummary;

  /// The always-on line under the picture: the build, the manager link and the
  /// last command with its time, so a screen that never got the call says so
  /// on its own face.
  final String healthLine;

  /// The newest failure, drawn in red beside the line. Empty when nothing has
  /// gone wrong since the screen started.
  final String healthAlarm;

  /// The video diagnosis, drawn over everything while the show has a video.
  /// Null hides it, which is what every test and the golden states use.
  final VideoDiagnostic? videoDiagnostic;

  /// One line per storage volume, printed in the diagnostics panel behind the
  /// kiosk window.
  final List<String> diagnostics;

  /// The status-bar line that proves the discovery signal is going out, with
  /// this screen's address and the time of the last signal.
  final String beaconLine;

  /// The network lines of the diagnostics panel: broadcast targets, how many
  /// signals went out, and whether any search request arrived.
  final List<String> beaconLog;

  bool get hasProblem => problemTitle.isNotEmpty;

  ScreenView copyWith({
    ScreenMode? mode,
    List<SlotView>? slots,
    Arrangement? arrangement,
    int? gap,
    List<ProductCard>? products,
    List<VideoCard>? videos,
    bool? online,
    Color? backgroundColor,
    bool? shadow,
    bool? callActive,
    String? callFrom,
    bool? receiving,
    String? problemTitle,
    String? problemFix,
    bool? startup,
    bool? waiting,
    bool? empty,
    bool? kioskExit,
    bool? showDiagnostics,
    bool? kioskError,
    String? storageNote,
    String? frameLine,
    String? pin,
    String? ipLine,
    bool? showPairing,
    String? volumeSummary,
    List<String>? diagnostics,
    String? beaconLine,
    List<String>? beaconLog,
    List<String>? brokenFiles,
    Map<String, String>? brokenReasons,
    String? healthLine,
    String? healthAlarm,
    VideoDiagnostic? videoDiagnostic,
    String? storeName,
    String? brandLogoPath,
    bool? headerVisible,
    bool? showDiagnosticsPeek,
    bool? tickerEnabled,
    String? tickerText,
    bool? tickerLeftToRight,
    String? tickerBackground,
    String? tickerColor,
    String? tickerFontFamily,
    int? tickerFontSize,
    bool? tickerBold,
    int? tickerSpeed,
    double? tickerX,
    double? tickerY,
    double? tickerWidth,
  }) =>
      ScreenView(
        storeName: storeName ?? this.storeName,
        brandLogoPath: brandLogoPath ?? this.brandLogoPath,
        headerVisible: headerVisible ?? this.headerVisible,
        showDiagnosticsPeek: showDiagnosticsPeek ?? this.showDiagnosticsPeek,
        mode: mode ?? this.mode,
        slots: slots ?? this.slots,
        arrangement: arrangement ?? this.arrangement,
        gap: gap ?? this.gap,
        online: online ?? this.online,
        backgroundColor: backgroundColor ?? this.backgroundColor,
        shadow: shadow ?? this.shadow,
        products: products ?? this.products,
        videos: videos ?? this.videos,
        nowVideo: nowVideo,
        videoProgress: videoProgress,
        videoProgressTick: videoProgressTick,
        tickerEnabled: tickerEnabled ?? this.tickerEnabled,
        tickerText: tickerText ?? this.tickerText,
        tickerLeftToRight: tickerLeftToRight ?? this.tickerLeftToRight,
        tickerBackground: tickerBackground ?? this.tickerBackground,
        tickerColor: tickerColor ?? this.tickerColor,
        tickerFontFamily: tickerFontFamily ?? this.tickerFontFamily,
        tickerFontSize: tickerFontSize ?? this.tickerFontSize,
        tickerBold: tickerBold ?? this.tickerBold,
        tickerSpeed: tickerSpeed ?? this.tickerSpeed,
        tickerX: tickerX ?? this.tickerX,
        tickerY: tickerY ?? this.tickerY,
        tickerWidth: tickerWidth ?? this.tickerWidth,
        callActive: callActive ?? this.callActive,
        callFrom: callFrom ?? this.callFrom,
        receiving: receiving ?? this.receiving,
        receiveProgress: receiveProgress,
        problemTitle: problemTitle ?? this.problemTitle,
        problemFix: problemFix ?? this.problemFix,
        startup: startup ?? this.startup,
        waiting: waiting ?? this.waiting,
        empty: empty ?? this.empty,
        kioskExit: kioskExit ?? this.kioskExit,
        showDiagnostics: showDiagnostics ?? this.showDiagnostics,
        kioskError: kioskError ?? this.kioskError,
        storageNote: storageNote ?? this.storageNote,
        frameLine: frameLine ?? this.frameLine,
        pin: pin ?? this.pin,
        ipLine: ipLine ?? this.ipLine,
        showPairing: showPairing ?? this.showPairing,
        volumeSummary: volumeSummary ?? this.volumeSummary,
        diagnostics: diagnostics ?? this.diagnostics,
        beaconLine: beaconLine ?? this.beaconLine,
        beaconLog: beaconLog ?? this.beaconLog,
        brokenFiles: brokenFiles ?? this.brokenFiles,
        brokenReasons: brokenReasons ?? this.brokenReasons,
        healthLine: healthLine ?? this.healthLine,
        healthAlarm: healthAlarm ?? this.healthAlarm,
        videoDiagnostic: videoDiagnostic ?? this.videoDiagnostic,
      );

  static const List<ProductCard> demoProducts = [
    ProductCard('سكر', Color(0xFFE8E0D2), IconData(0xe1bd, fontFamily: 'MaterialIcons')),
    ProductCard('أرز بسمتي', Color(0xFFEFE7D0), IconData(0xe1bd, fontFamily: 'MaterialIcons')),
    ProductCard('زيت دوار الشمس', Color(0xFFF3E2B8), IconData(0xe1bd, fontFamily: 'MaterialIcons')),
    ProductCard('دقيق', Color(0xFFEDE6DC), IconData(0xe1bd, fontFamily: 'MaterialIcons')),
    ProductCard('شاي', Color(0xFFDDE7D6), IconData(0xe1bd, fontFamily: 'MaterialIcons')),
    ProductCard('صابون غسيل', Color(0xFFD8E4EC), IconData(0xe1bd, fontFamily: 'MaterialIcons')),
    ProductCard('منظف أرضيات', Color(0xFFE4E0EE), IconData(0xe1bd, fontFamily: 'MaterialIcons')),
    ProductCard('عدس', Color(0xFFEDE3D6), IconData(0xe1bd, fontFamily: 'MaterialIcons')),
  ];

  static const List<VideoCard> demoVideos = [
    VideoCard('جولة في مخزن الأصناف'),
    VideoCard('تجهيز طلب عميل'),
    VideoCard('تحميل الشحنة'),
  ];

  static const String demoTicker =
      'عروض الأسبوع على زيت دوار الشمس والأرز البسمتي — اسأل الريسبشن';

  // --- Official screen texts (spec 709 v2.3, section 9) -------------------

  static const String screenName = 'شاشة الريسبشن';
  static const String onlineText = 'البرنامج متصل';

  /// Shown under the logo when the manager cleared every part.
  static const String waitingLine = 'في انتظار المحتوى';
  static const String offlineText = 'البرنامج غير متصل';
  static const String imagesPanelTitle = 'صور المنتجات';
  static const String videosPanelTitle = 'فيديوهات';
  static const String nextLabel = 'التالي';
  static const String tickerLabel = 'إعلانات';
  static const String callWord = 'نداء';

  /// The name in the middle of the red circle: the caller when the manager
  /// sent one, otherwise the plain word.
  String get callTitle {
    final name = callFrom.trim();
    return name.isEmpty ? callWord : name;
  }
  static const String callLine = 'العرض متوقف مؤقتًا — بانتظار الرد';

  static const String emptyImages = 'لا توجد صور مضافة';
  static const String emptyVideos = 'لا توجد فيديوهات مضافة';
  static const String emptyHint =
      'شغّل «برنامج المدير» على اللابتوب وابعت المحتوى ووضع العرض.';

  static const String receivingTitle = 'جارٍ استقبال محتوى جديد…';
  static const String receivingLine =
      'الملفات بتتخزن على الفلاشة، والشاشة شغالة على المحتوى الحالي لحد ما الاستقبال يخلص.';

  static const String failedTitle =
      'المشكلة: فشل استقبال المحتوى الجديد من اللابتوب.';
  static const String failedFix =
      'طريقة التصحيح: التأكد من وصلة اللابتوب ومن الفلاشة ثم إعادة الإرسال من «برنامج المدير».';

  static const String usbMissingTitle =
      'المشكلة: الشاشة مش لاقية مكان تخزين تكتب عليه.';
  static const String usbMissingFix =
      'طريقة التصحيح: ركّب فلاشة في مدخل الشاشة، والشاشة هتلقطها لوحدها في أقل من دقيقة، '
      'أو فرّغ مساحة على ذاكرة الشاشة.';

  /// Status-bar line while the content lives on the screen's own storage
  /// because no flash drive is plugged in.
  static const String internalStorageNote = 'مفيش فلاشة';

  static const String storageFullTitle =
      'المشكلة: مساحة التخزين على الشاشة قربت تخلص.';
  static const String storageFullFix =
      'طريقة التصحيح: قلّل عدد الملفات من «برنامج المدير»، أو ركّب فلاشة، '
      'أو فرّغ مساحة على الشاشة.';

  static const String usbFullTitle =
      'المشكلة: المساحة على الفلاشة مش كافية للمحتوى الجديد.';
  static const String usbFullFix =
      'طريقة التصحيح: تقليل عدد الملفات من «برنامج المدير» أو تركيب فلاشة أكبر ثم إعادة الإرسال.';

  static const String startupLine = 'جارٍ التشغيل';

  static const String kioskTitle = 'الخروج من وضع الكيوسك';
  static const String kioskPasswordLabel = 'كلمة المرور';
  static const String kioskEnter = 'تأكيد الخروج';
  static const String kioskCancel = 'إلغاء';
  static const String pairingTitle = 'كود الربط';
  static const String pairingHint =
      'اكتب الكود ده في «برنامج المدير» على اللابتوب';
  static const String addressLabel = 'عنوان الشاشة';
  static const String brokenTitle = 'ملفات مش بتشتغل على الشاشة';
  static const String diagnosticsTitle = 'أماكن التخزين اللي الشاشة شايفاها';
  static const String frameTitle = 'حركة الشاشة';
  static const String diagnosticsPanelTitle = 'تشخيص الشاشة';
  static const String networkTitle = 'الاتصال والشبكة';

  static const String kioskErrorTitle = 'المشكلة: كلمة المرور غير صحيحة.';
  static const String kioskErrorFix =
      'طريقة التصحيح: إدخال كلمة المرور الصحيحة ثم «تأكيد الخروج».';
}
