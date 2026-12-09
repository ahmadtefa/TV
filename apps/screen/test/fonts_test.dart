import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:kayan_screen/src/ui/v2/fonts.dart';

/// The eleven families the manager program offers, spelled the way it spells
/// them, plus the device font.
void main() {
  const managerFamilies = [
    'Cairo',
    'Changa',
    'El Messiri',
    'Reem Kufi',
    'Noto Kufi Arabic',
    'Noto Naskh Arabic',
    'Noto Sans Arabic',
    'Rubik',
    'Tajawal',
    'Almarai',
    'Amiri',
  ];

  test('كل خطوط المدير معروفة عند الشاشة', () {
    for (final family in managerFamilies) {
      expect(KayanFonts.resolve(family), isNotNull,
          reason: '$family لازم يكون جوه التطبيق');
      expect(KayanFonts.isMissing(family), isFalse);
    }
    expect(managerFamilies.length, 11);
  });

  test('الاسم بيتقري بمسافات أو من غيرها وبأي حالة', () {
    expect(KayanFonts.resolve('noto kufi arabic'), 'Noto Kufi Arabic');
    expect(KayanFonts.resolve('NotoKufiArabic'), 'Noto Kufi Arabic');
    expect(KayanFonts.resolve('noto-kufi-arabic'), 'Noto Kufi Arabic');
    expect(KayanFonts.resolve('EL MESSIRI'), 'El Messiri');
  });

  test('خط الجهاز معناه خط النظام', () {
    expect(KayanFonts.resolve('system'), KayanFonts.system);
    expect(KayanFonts.resolve('خط الجهاز'), KayanFonts.system);
    expect(KayanFonts.textFamily('خط الجهاز'), isNull);
    expect(KayanFonts.textFamily('Cairo'), 'Cairo');
  });

  test('خط العرض بيسري على الشاشة كلها', () {
    expect(KayanFonts.showFamily('Cairo', 'Tajawal'), 'Cairo');
    expect(KayanFonts.showFamily('', 'Changa'), 'Changa');
    expect(KayanFonts.showFamily('', ''), 'Tajawal');
    expect(KayanFonts.showFamily('خط الجهاز', 'Tajawal'), '');
    expect(KayanFonts.showFamily('Comic Sans', 'Tajawal'), 'Tajawal',
        reason: 'اسم غريب بيرجع لخط الشاشة مش لخط عشوائي');
  });

  test('الاسم الغريب بيتقال عليه مش موجود', () {
    expect(KayanFonts.resolve('Comic Sans'), isNull);
    expect(KayanFonts.isMissing('Comic Sans'), isTrue);
  });

  test('ملفات كل عائلة موجودة في الأصول', () {
    for (final file in const [
      'Cairo-Regular.ttf',
      'Cairo-Bold.ttf',
      'Changa-Regular.ttf',
      'Changa-Bold.ttf',
      'ElMessiri-Regular.ttf',
      'ElMessiri-Bold.ttf',
      'ReemKufi-Regular.ttf',
      'ReemKufi-Bold.ttf',
      'NotoKufiArabic-Regular.ttf',
      'NotoKufiArabic-Bold.ttf',
      'NotoNaskhArabic-Regular.ttf',
      'NotoNaskhArabic-Bold.ttf',
      'Rubik-Regular.ttf',
      'Rubik-Bold.ttf',
      'Tajawal-Regular.ttf',
      'Tajawal-Bold.ttf',
      'Almarai-Regular.ttf',
      'Almarai-Bold.ttf',
      'Amiri-Regular.ttf',
      'Amiri-Bold.ttf',
      'NotoSansArabic-Variable.ttf',
    ]) {
      expect(File('assets/fonts/$file').existsSync(), isTrue,
          reason: 'assets/fonts/$file مش موجود');
    }
  });
}
