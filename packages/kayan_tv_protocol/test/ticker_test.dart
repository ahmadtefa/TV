import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('TickerConfig defaults', () {
    test('an old client that sends only text keeps the bottom strip', () {
      final ticker = TickerConfig.fromJson({'enabled': true, 'text': 'عروض'});
      expect(ticker.text, 'عروض');
      expect(ticker.direction, TickerDirection.rtl);
      expect(ticker.background, TickerConfig.defaultBackground);
      expect(ticker.color, TickerConfig.defaultColor);
      expect(ticker.fontFamily, TickerConfig.defaultFontFamily);
      expect(ticker.fontSize, TickerConfig.defaultFontSize);
      expect(ticker.speed, 60);
      expect(ticker.isBottomBar, isTrue);
      expect(ticker.transparentBackground, isFalse);
    });
  });

  group('TickerConfig from the manager', () {
    test('reads direction, colours, font, size, speed and place', () {
      final ticker = TickerConfig.fromJson({
        'enabled': true,
        'text': 'خصم 20%',
        'direction': 'ltr',
        'background': '#2755F3',
        'color': '#FFFFFF',
        'fontFamily': 'Almarai',
        'fontSize': 40,
        'speed': 120,
        'x': 0.5,
        'y': 0.1,
        'width': 0.4,
      });
      expect(ticker.direction, TickerDirection.ltr);
      expect(ticker.background, '#2755F3');
      expect(ticker.fontSize, 40);
      expect(ticker.speed, 120);
      expect(ticker.x, 0.5);
      expect(ticker.y, 0.1);
      expect(ticker.width, 0.4);
      expect(ticker.isBottomBar, isFalse);
    });

    test('transparent means no bar at all', () {
      final ticker = TickerConfig.fromJson({'background': 'transparent'});
      expect(ticker.transparentBackground, isTrue);
      final none = TickerConfig.fromJson({'background': 'none'});
      expect(none.transparentBackground, isTrue);
    });

    test('nonsense values fall back instead of breaking the screen', () {
      final ticker = TickerConfig.fromJson({
        'background': 'red',
        'color': 'blue',
        'fontFamily': 'Comic Sans',
        'fontSize': 400,
        'speed': 5000,
        'direction': 'sideways',
      });
      expect(ticker.background, TickerConfig.defaultBackground);
      expect(ticker.color, TickerConfig.defaultColor);
      // A family the screen does not have is kept as sent, so the manager can
      // see which name it asked for; the screen falls back to its own face.
      expect(ticker.fontFamily, 'Comic Sans');
      expect(ticker.fontSize, TickerConfig.maxFontSize);
      expect(ticker.speed, TickerConfig.maxSpeed);
      expect(ticker.direction, TickerDirection.rtl);
    });

    test('the family arrives as fontFamily or as font', () {
      expect(
        TickerConfig.fromJson({'fontFamily': 'Cairo'}).fontFamily,
        'Cairo',
      );
      expect(TickerConfig.fromJson({'font': 'Noto Kufi Arabic'}).fontFamily,
          'Noto Kufi Arabic');
      expect(TickerConfig.fromJson({'fontFamily': '  '}).fontFamily,
          TickerConfig.defaultFontFamily,
          reason: 'اسم فاضي يبقى الافتراضي');
      expect(
        TickerConfig.fromJson({'font': 'Rubik', 'fontFamily': 'Cairo'})
            .fontFamily,
        'Cairo',
        reason: 'fontFamily هي الاسم الرسمي وبتغلب',
      );
    });

    test('a wide ticker is pulled back inside the screen', () {
      final ticker = TickerConfig.fromJson({'x': 0.9, 'width': 0.6});
      expect(ticker.width, 0.6);
      expect(ticker.x, closeTo(0.4, 0.0001));
    });

    test('a partial update keeps what the manager set before', () {
      const base = TickerConfig(
        enabled: true,
        text: 'قديم',
        background: '#2755F3',
        color: '#FFD400',
        fontFamily: 'Almarai',
        fontSize: 44,
        direction: TickerDirection.ltr,
        x: 0.1,
        y: 0.2,
        width: 0.5,
      );
      final ticker = TickerConfig.fromJson({'text': 'جديد'}, base: base);
      expect(ticker.text, 'جديد');
      expect(ticker.background, '#2755F3');
      expect(ticker.color, '#FFD400');
      expect(ticker.fontFamily, 'Almarai');
      expect(ticker.fontSize, 44);
      expect(ticker.direction, TickerDirection.ltr);
      expect(ticker.x, 0.1);
      expect(ticker.width, 0.5);
    });

    test('survives a round trip through JSON', () {
      const ticker = TickerConfig(
        enabled: true,
        text: 'عروض',
        speed: 90,
        direction: TickerDirection.ltr,
        background: 'transparent',
        color: '#FFD400',
        fontFamily: 'NotoSansArabic',
        fontSize: 36,
        x: 0.25,
        y: 0.75,
        width: 0.5,
      );
      final again = TickerConfig.fromJson(ticker.toJson());
      expect(again.toJson(), ticker.toJson());
    });
  });

  group('DisplayConfig', () {
    test('the header is on unless the manager turns it off', () {
      expect(const DisplayConfig().headerVisible, isTrue);
      final hidden = DisplayConfig.fromJson({'headerVisible': false});
      expect(hidden.headerVisible, isFalse);
    });

    test('a partial update keeps the header setting', () {
      const base = DisplayConfig(headerVisible: false);
      expect(DisplayConfig.fromJson({}, base: base).headerVisible, isFalse);
    });
  });

  group('BrandConfig', () {
    test('defaults to the name the app ships with', () {
      const brand = BrandConfig();
      expect(brand.displayName, BrandConfig.defaultName);
      expect(brand.hasLogo, isFalse);
    });

    test('a partial update keeps the logo', () {
      const base = BrandConfig(name: 'كيان', logoFile: 'logo.png');
      final brand = BrandConfig.fromJson({'name': 'شركة النور'}, base: base);
      expect(brand.displayName, 'شركة النور');
      expect(brand.logoFile, 'logo.png');
    });

    test('a file name with a path is refused', () {
      final brand = BrandConfig.fromJson({'logoFile': '../../etc/passwd'});
      expect(brand.logoFile, isEmpty);
    });
  });
}
