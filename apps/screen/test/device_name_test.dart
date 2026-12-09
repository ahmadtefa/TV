import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/services/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('a freshly installed screen announces «سكرتاريا كيان»', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await SettingsStore.load();
    expect(settings.deviceName, 'سكرتاريا كيان');
  });

  test('an empty name goes back to «سكرتاريا كيان»', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await SettingsStore.load();
    await settings.setDeviceName('   ');
    expect(settings.deviceName, 'سكرتاريا كيان');
    await settings.setDeviceName('شاشة الاستقبال');
    expect(settings.deviceName, 'شاشة الاستقبال');
  });
}
