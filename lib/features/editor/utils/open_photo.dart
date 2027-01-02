import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:memoria/core/error/error_handler.dart';
import 'package:memoria/core/l10n/strings.dart';
import 'package:memoria/core/utils/platform_utils.dart';
import 'package:memoria/features/editor/editor_session.dart';
import 'package:memoria/features/editor/utils/raw_pick.dart';

bool _picking = false;

/// 사진을 골라 바로 편집 화면을 연다. 여러 장을 고르면 한 화면에서 이어서 편집한다.
///
/// 홈, 가운데 단추, 필터 목록, 저장한 뒤의 화면이 모두 이 길을 쓴다. [presetId]를
/// 주면 그 필터를, [lookId]를 주면 그 프리셋을 입힌 채로 연다. [replace]면 지금 화면을 바꿔
/// 뒤로 가기가 지나온 사진으로 되돌아가지 않게 한다.
Future<void> pickPhotoAndEdit(
  BuildContext context, {
  String? presetId,
  String? lookId,
  bool replace = false,
}) async {
  if (_picking) return;
  _picking = true;
  hapticMedium();
  try {
    final files =
        await ImagePicker().pickMultiImage(limit: EditorSession.maxPhotos);
    final paths = <String>[];
    // 오래된 기기의 사진 고르기는 장수를 막지 못한다.
    for (final file in files.take(EditorSession.maxPhotos)) {
      if (!context.mounted) return;
      final path = await resolvePickedPhotoPath(context, file.path);
      if (path != null && !paths.contains(path)) paths.add(path);
    }
    if (paths.isEmpty || !context.mounted) return;
    if (files.length > EditorSession.maxPhotos) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(S
            .get('photo.too_many')
            .replaceAll('{n}', '${EditorSession.maxPhotos}')),
        behavior: SnackBarBehavior.floating,
      ));
    }
    final Object extra = paths.length > 1
        ? EditorSession(paths, presetId: presetId, lookId: lookId)
        : <String, String?>{
            'imagePath': paths.single,
            'presetId': presetId,
            'lookId': lookId,
          };
    if (replace) {
      context.pushReplacementNamed('editor', extra: extra);
    } else {
      context.pushNamed('editor', extra: extra);
    }
  } on PlatformException catch (error, stackTrace) {
    ErrorLogger.log('Photo picker unavailable', error.code, stackTrace);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(S.get('photo.pick_failed')),
        behavior: SnackBarBehavior.floating,
      ),
    );
  } finally {
    _picking = false;
  }
}
