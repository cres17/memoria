import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/core/services/media_permission_service.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('system picker never requires whole-library authorization', () {
    expect(MediaPermissionService.systemPickerRequiresLibraryAccess, isFalse);
  });

  test('maps every PhotoKit and Android library authorization state', () {
    const matrix = <PermissionState, PhotoLibraryAccessState>{
      PermissionState.notDetermined: PhotoLibraryAccessState.notDetermined,
      PermissionState.restricted: PhotoLibraryAccessState.restricted,
      PermissionState.denied: PhotoLibraryAccessState.denied,
      PermissionState.authorized: PhotoLibraryAccessState.authorized,
      PermissionState.limited: PhotoLibraryAccessState.limited,
    };

    for (final entry in matrix.entries) {
      expect(
        MediaPermissionService.mapPhotoManagerState(entry.key),
        entry.value,
      );
    }
  });

  test('only full and limited authorization can read recent photos', () {
    expect(PhotoLibraryAccessState.notDetermined.canReadLibrary, isFalse);
    expect(PhotoLibraryAccessState.restricted.canReadLibrary, isFalse);
    expect(PhotoLibraryAccessState.denied.canReadLibrary, isFalse);
    expect(PhotoLibraryAccessState.authorized.canReadLibrary, isTrue);
    expect(PhotoLibraryAccessState.limited.canReadLibrary, isTrue);
    expect(PhotoLibraryAccessState.limited.isLimited, isTrue);
  });

  test('recent-photo request uses read/write images without location', () {
    const option = MediaPermissionService.recentPhotoRequestOption;
    expect(option.iosAccessLevel, IosAccessLevel.readWrite);
    expect(option.androidPermission.type, RequestType.image);
    expect(option.androidPermission.mediaLocation, isFalse);
  });

  group('허용을 눌렀을 때', () {
    late List<String> log;
    setUp(() {
      log = [];
      SharedPreferences.setMockInitialValues({});
    });

    PhotoAccessGate gate({
      required bool isIOS,
      required PhotoLibraryAccessState state,
      PhotoLibraryAccessState answer = PhotoLibraryAccessState.denied,
      List<bool> explains = const [false],
    }) {
      final left = [...explains];
      return PhotoAccessGate(
        isIOS: isIOS,
        current: () async => state,
        request: () async {
          log.add('request');
          return answer;
        },
        willExplain: () async =>
            left.length > 1 ? left.removeAt(0) : left.single,
        chooseMore: () async => log.add('more'),
        openSettings: () async {
          log.add('settings');
          return true;
        },
      );
    }

    test('아이폰은 처음에만 묻고, 거절한 뒤에는 설정을 연다', () async {
      await gate(isIOS: true, state: PhotoLibraryAccessState.notDetermined)
          .allow();
      await gate(isIOS: true, state: PhotoLibraryAccessState.denied).allow();
      expect(log, ['request', 'settings']);
    });

    test('안드로이드는 물을 수 있는 동안 묻는다', () async {
      const denied = PhotoLibraryAccessState.denied;
      // 처음 거절하면 한 번 더 물을 수 있다.
      await gate(isIOS: false, state: denied, explains: [false, true]).allow();
      // 두 번째로 거절한 바로 그때는 설정으로 끌고 가지 않는다.
      await gate(isIOS: false, state: denied, explains: [true, false]).allow();
      expect(log, ['request', 'request']);
      // 그다음부터는 시스템이 묻지 않으니 설정을 연다.
      await gate(isIOS: false, state: denied).allow();
      expect(log.last, 'settings');
    });

    test('안드로이드에서 허용하면 설정을 열지 않는다', () async {
      SharedPreferences.setMockInitialValues({'photo_access_asked': true});
      await gate(
        isIOS: false,
        state: PhotoLibraryAccessState.denied,
        answer: PhotoLibraryAccessState.authorized,
      ).allow();
      expect(log, ['request']);
    });

    test('일부만 허용했으면 사진을 더 고르고, 모두 허용했으면 아무것도 하지 않는다', () async {
      await gate(isIOS: true, state: PhotoLibraryAccessState.limited).allow();
      await gate(isIOS: true, state: PhotoLibraryAccessState.authorized)
          .allow();
      expect(log, ['more']);
    });
  });
}
