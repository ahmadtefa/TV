import 'package:kayan_tv_protocol/kayan_tv_protocol.dart';
import 'package:test/test.dart';

/// `storageMode` is the field the manager reads to know where the content is.
/// `usbPresent` alone cannot tell a screen playing from its own memory from one
/// that has nowhere to write: both are `usbPresent: false`.
void main() {
  test('الحالة بتطلع storageMode وfreeBytes وtotalBytes مع المفاتيح القديمة',
      () {
    final json = const ScreenStatus(
      usbPresent: false,
      usbFreeBytes: 1234,
      usbTotalBytes: 5678,
      storageMode: StorageMode.internal,
    ).toJson();
    expect(json['storageMode'], 'internal');
    expect(json['storageReason'], '');
    expect(json['freeBytes'], 1234);
    expect(json['totalBytes'], 5678);
    expect(json['usbPresent'], false);
    expect(json['usbFreeBytes'], 1234);
    expect(json['usbTotalBytes'], 5678);
  });

  test('مفيش مكان تخزين: storageMode=none والسبب معاه', () {
    final json = const ScreenStatus(
      storageMode: StorageMode.none,
      storageReason: 'مفيش مكان تخزين الشاشة قادرة تكتب عليه',
    ).toJson();
    expect(json['storageMode'], 'none');
    expect(json['storageReason'], 'مفيش مكان تخزين الشاشة قادرة تكتب عليه');
    expect(json['freeBytes'], 0);
  });

  test('الحالة بتتقري زي ما اتكتبت', () {
    const original = ScreenStatus(
      usbFreeBytes: 900,
      usbTotalBytes: 1000,
      storageMode: StorageMode.internal,
    );
    final back = ScreenStatus.fromJson(original.toJson());
    expect(back.storageMode, StorageMode.internal);
    expect(back.usbFreeBytes, 900);
    expect(back.usbTotalBytes, 1000);
  });

  test('شاشة قديمة مبعتتش storageMode بتتقري من usbPresent', () {
    final withFlash = ScreenStatus.fromJson(
        const {'usbPresent': true, 'usbFreeBytes': 10, 'usbTotalBytes': 20});
    expect(withFlash.storageMode, StorageMode.flash);
    expect(withFlash.usbFreeBytes, 10);

    final without = ScreenStatus.fromJson(const {'usbPresent': false});
    expect(without.storageMode, StorageMode.none);
  });

  test('قايمة الملفات وفحص المساحة بيقولوا التخزين فين', () {
    final listing = MediaListing.fromJson(const {
      'usbPresent': false,
      'freeBytes': 500,
      'totalBytes': 1000,
      'storageMode': 'internal',
      'media': [],
    });
    expect(listing.storageMode, StorageMode.internal);
    expect(listing.freeBytes, 500);

    final oldListing = MediaListing.fromJson(const {'usbPresent': true});
    expect(oldListing.storageMode, StorageMode.flash);

    final check = SpaceCheck.fromJson(
        const {'ok': true, 'freeBytes': 700, 'storageMode': 'internal'});
    expect(check.storageMode, StorageMode.internal);
  });
}
