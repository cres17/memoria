import 'dart:io';

import 'package:gal/gal.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Photo-library authorization as exposed to Memoria workflows.
enum PhotoLibraryAccessState {
  notDetermined,
  restricted,
  denied,
  authorized,
  limited,
}

extension PhotoLibraryAccessStateX on PhotoLibraryAccessState {
  bool get canReadLibrary =>
      this == PhotoLibraryAccessState.authorized ||
      this == PhotoLibraryAccessState.limited;

  bool get isLimited => this == PhotoLibraryAccessState.limited;
}

/// Owns the three intentionally different photo authorization paths.
///
/// * System picker: never requests whole-library permission.
/// * Recent-photo browser: reads the current state only. Access is requested
///   through [PhotoAccessGate] when the user taps the allow button.
/// * Export: requests add-only access immediately before saving.
///
/// iOS treats read/write and add-only as independent authorization levels, so
/// they must not be collapsed into one generic "photos permission" check.
class MediaPermissionService {
  /// The platform picker vends only user-selected files and never needs the
  /// whole-library authorization represented by this service.
  static const systemPickerRequiresLibraryAccess = false;

  static const recentPhotoRequestOption = PermissionRequestOption(
    iosAccessLevel: IosAccessLevel.readWrite,
    androidPermission: AndroidPermission(
      type: RequestType.image,
      mediaLocation: false,
    ),
  );

  static Future<PhotoLibraryAccessState> currentRecentPhotoAccess() async {
    final state = await PhotoManager.getPermissionState(
      requestOption: recentPhotoRequestOption,
    );
    return mapPhotoManagerState(state);
  }

  static Future<PhotoLibraryAccessState> requestRecentPhotoAccess() async {
    final state = await PhotoManager.requestPermissionExtend(
      requestOption: recentPhotoRequestOption,
    );
    return mapPhotoManagerState(state);
  }

  /// Requests PhotoKit add-only access on iOS. Gal returns true without a
  /// runtime prompt on Android versions whose MediaStore writes need none.
  static Future<bool> ensurePhotoLibraryWriteAccess() async {
    if (await Gal.hasAccess()) return true;
    return Gal.requestAccess();
  }

  static PhotoLibraryAccessState mapPhotoManagerState(PermissionState state) {
    return switch (state) {
      PermissionState.notDetermined => PhotoLibraryAccessState.notDetermined,
      PermissionState.restricted => PhotoLibraryAccessState.restricted,
      PermissionState.denied => PhotoLibraryAccessState.denied,
      PermissionState.authorized => PhotoLibraryAccessState.authorized,
      PermissionState.limited => PhotoLibraryAccessState.limited,
    };
  }

  /// 일부 사진만 허용한 상태에서 볼 사진을 더 고르는 시스템 화면을 연다.
  static Future<void> choosePhotosToShare() =>
      PhotoManager.presentLimited(type: RequestType.image);

  /// 안드로이드가 권한을 한 번 더 물을 수 있는지. 처음 묻기 전과 더는 묻지 않을 때가
  /// 모두 false라서 [PhotoAccessGate]가 물어본 적이 있는지 따로 적어 둔다.
  static Future<bool> systemWillExplain() async =>
      await Permission.photos.shouldShowRequestRationale ||
      await Permission.storage.shouldShowRequestRationale;

  /// Opens the operating system's app-permission screen from Settings.
  static Future<bool> openAppPermissionSettings() => openAppSettings();
}

/// '허용'을 눌렀을 때 할 일을 정한다.
///
/// 시스템이 물어볼 수 있으면 묻고, 이미 거절해 더는 묻지 않으면 앱 설정을 연다. 그러지
/// 않으면 단추를 눌러도 아무 일도 일어나지 않는 것처럼 보인다.
class PhotoAccessGate {
  static const _askedKey = 'photo_access_asked';

  final bool isIOS;
  final Future<PhotoLibraryAccessState> Function() current;
  final Future<PhotoLibraryAccessState> Function() request;
  final Future<bool> Function() willExplain;
  final Future<void> Function() chooseMore;
  final Future<bool> Function() openSettings;

  PhotoAccessGate({
    bool? isIOS,
    this.current = MediaPermissionService.currentRecentPhotoAccess,
    this.request = MediaPermissionService.requestRecentPhotoAccess,
    this.willExplain = MediaPermissionService.systemWillExplain,
    this.chooseMore = MediaPermissionService.choosePhotosToShare,
    this.openSettings = MediaPermissionService.openAppPermissionSettings,
  }) : isIOS = isIOS ?? Platform.isIOS;

  Future<void> allow() async {
    final before = await current();
    if (before.isLimited) return chooseMore();
    if (before.canReadLibrary) return;
    if (isIOS) {
      // 아이폰은 한 번만 묻는다.
      if (before == PhotoLibraryAccessState.notDetermined) {
        await request();
      } else {
        await openSettings();
      }
      return;
    }
    final preferences = await SharedPreferences.getInstance();
    final asked = preferences.getBool(_askedKey) ?? false;
    final explained = await willExplain();
    await preferences.setBool(_askedKey, true);
    final after = await request();
    final blocked = asked && !explained && !await willExplain();
    if (!after.canReadLibrary && blocked) await openSettings();
  }
}
