import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../core/error/error_handler.dart';
import '../../core/l10n/keep_words.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/widgets/app_dialog.dart';
import '../../data/repositories/filter_repository_impl.dart';
import '../../domain/models/adjust_params.dart';
import '../../domain/models/editor_look.dart';
import '../../domain/models/filter_preset.dart';
import '../../domain/models/filter_recipe.dart';
import '../../engine/cube_lut.dart';
import '../../engine/custom_lut_core.dart';
import '../../engine/filter_code.dart';
import '../../engine/lut_engine.dart';
import '../create_filter/create_filter_services.dart';
import '../create_filter/filter_making_page.dart';
import 'look_thumbnails.dart';

// 내가 만든 필터를 글자로 보내고, 받은 글자에서 필터를 꺼내 저장한다.

// 화면 상태를 함께 붙잡으면 다른 isolate로 보낼 수 없어 바깥 함수로 둔다.
Future<String?> _encode(
  String name,
  double intensity,
  Uint8List lut,
  bool monochrome,
) =>
    Isolate.run(() => encodeFilterCode(
          name: name,
          intensity: intensity,
          lut: lut,
          monochrome: monochrome,
        ));

Future<SharedFilter?> _decode(String text) =>
    Isolate.run(() => decodeFilterCode(text));

void _say(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
    ));

/// [preset]의 코드를 복사하거나 다른 앱으로 보낸다.
Future<void> shareFilter(BuildContext context, FilterPreset preset) async {
  String? code;
  try {
    final lut = await loadLutBytes(preset.lutPath);
    code = lut == null
        ? null
        : await _encode(
            preset.name,
            preset.defaultIntensity,
            lut,
            preset.effectiveRecipe.safetyMetrics['monochrome'] == true,
          );
  } catch (error, stackTrace) {
    ErrorLogger.log(
        'Filter could not be shared', error.runtimeType, stackTrace);
  }
  if (!context.mounted) return;
  if (code == null) return _say(context, S.get('share.failed'));
  final message =
      '${S.get('share.message').replaceAll('{name}', preset.name)}\n$code';
  final send = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              S.get('share.title').replaceAll('{name}', preset.name),
              style: const TextStyle(
                fontSize: 20,
                height: 1.3,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              keepWords(S.get('share.body')),
              style: const TextStyle(
                fontSize: 16,
                height: 1.45,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => Navigator.pop(sheetContext, false),
              icon: const Icon(Icons.copy_rounded),
              label: Text(S.get('share.copy')),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(sheetContext, true),
              icon: Icon(shareIcon()),
              label: Text(S.get('share.send')),
            ),
          ],
        ),
      ),
    ),
  );
  if (send == null) return;
  hapticLight();
  if (!send) {
    await Clipboard.setData(ClipboardData(text: message));
    if (context.mounted) _say(context, S.get('share.copied'));
    return;
  }
  final box = context.mounted ? context.findRenderObject() : null;
  await SharePlus.instance.share(ShareParams(
    text: message,
    // 아이패드는 창이 나올 자리를 알려 주어야 한다.
    sharePositionOrigin: box is RenderBox
        ? box.localToGlobal(Offset.zero) & Size(box.size.width, 1)
        : null,
  ));
}

/// 복사해 둔 코드로 필터를 만든다. 코드가 없으면 붙여 넣을 칸을 연다.
/// 저장했으면 그 필터를 돌려준다.
Future<FilterPreset?> importFilter(BuildContext context) async {
  hapticLight();
  String? copied;
  try {
    copied = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
  } on PlatformException catch (error, stackTrace) {
    ErrorLogger.log('Clipboard unavailable', error.code, stackTrace);
  }
  var shared = copied == null ? null : await _decode(copied);
  if (!context.mounted) return null;
  shared ??= await showDialog<SharedFilter>(
    context: context,
    builder: (_) => const _PasteDialog(),
  );
  if (shared == null || !context.mounted) return null;
  return _openShared(context, shared);
}

// 화면 상태를 함께 붙잡지 않도록 바깥 함수로 둔다.
Future<Uint8List?> _readCube(Uint8List file) =>
    Isolate.run(() => cubeToFilter(file));

/// 다른 앱에서 내보낸 `.cube` 필터 파일을 골라 내 필터로 만든다.
Future<FilterPreset?> importCubeFile(BuildContext context) async {
  hapticLight();
  try {
    // 기기가 .cube의 종류를 몰라 고를 수 없게 막기도 하므로 모두 보여 주고, 연 뒤에 가려낸다.
    final file = await openFile();
    if (file == null || !context.mounted) return null;
    final lut = await file.length() > _largestCube
        ? null
        : await _readCube(await file.readAsBytes());
    if (!context.mounted) return null;
    if (lut == null) {
      _say(context, S.get('lut.unreadable'));
      return null;
    }
    final name = file.name.replaceFirst(RegExp(r'\.[^.]*$'), '').trim();
    return _openShared(
      context,
      SharedFilter(
        name: name.isEmpty ? S.get('filters.custom') : name,
        intensity: 1,
        lut: lut,
      ),
      generator: 'cube_file',
    );
  } catch (error, stackTrace) {
    ErrorLogger.log(
        'Filter file could not be opened', error.runtimeType, stackTrace);
    if (context.mounted) _say(context, S.get('lut.unreadable'));
    return null;
  }
}

/// 129칸 표를 글로 적어도 이보다 작다.
const _largestCube = 90 * 1024 * 1024;

Future<FilterPreset?> _openShared(
  BuildContext context,
  SharedFilter shared, {
  String generator = 'shared_code',
}) async {
  final repository = FilterRepositoryImpl();
  final transaction = CreateFilterCommitTransaction(
    repository: repository,
    previewRenderer: FileCreateFilterPreviewRenderer(),
  );
  return Navigator.of(context, rootNavigator: true).push<FilterPreset>(
    MaterialPageRoute(
      builder: (_) => FilterMakingPage(
        photoPaths: const [],
        palette: const [],
        sample: const AssetImage(kTonePreviewAsset),
        suggestedName: shared.name,
        makingLabel: S.get('share.opening'),
        madeLabel: S.get('share.opened'),
        againLabel: S.get('common.cancel'),
        saveLabel: S.get('common.save'),
        make: (making) async {
          final id = const Uuid().v4();
          final base = await getApplicationDocumentsDirectory();
          final folder = Directory('${base.path}/filters/$id');
          try {
            making.report(S.get('share.stage'), 0.2);
            await folder.create(recursive: true);
            final lut = File('${folder.path}/lut.bin');
            await lut.writeAsBytes(shared.lut, flush: true);
            final now = DateTime.now();
            final preset = FilterPreset(
              id: id,
              name: shared.name,
              type: FilterPresetType.custom,
              lutPath: lut.path,
              params: AdjustParams.zero,
              defaultIntensity: shared.intensity,
              thumbnailPath: '${folder.path}/thumbnail.jpg',
              createdAt: now,
              updatedAt: now,
              recipe: FilterRecipe(
                lutDimension: customLutDim,
                engineVersion: 'filter_code_v1',
                generatorType: generator,
                lutStrength: 1,
                referenceCount: 0,
              ),
            );
            // 만든 사람의 사진은 오지 않으므로 견본은 앱의 예시 사진으로 만든다.
            await File(preset.thumbnailPath).writeAsBytes(
              await renderLook(
                await exampleLookSample(),
                EditorLook(
                    params: AdjustParams.zero, intensity: shared.intensity),
                preset,
              ),
              flush: true,
            );
            making.report(S.get('share.stage'), 0.7);
            final source = await writePreviewSample();
            return MadeFilter(
              preset: preset,
              sourcePath: source,
              previewPath: await transaction.preview(
                preset: preset,
                sourcePath: source,
                isCancelled: () => making.cancelled,
              ),
            );
          } catch (error, stackTrace) {
            if (await folder.exists()) await folder.delete(recursive: true);
            if (error is! CreateFilterCancelledException) {
              ErrorLogger.log('Shared filter could not be opened',
                  error.runtimeType, stackTrace);
              if (context.mounted) _say(context, S.get('create.error'));
            }
            rethrow;
          }
        },
        onCancel: () async {},
        save: (made, name) async {
          final preset = made.preset.copyWith(name: name);
          await transaction.save(preset, previewPath: made.previewPath);
          return preset;
        },
        discard: (made) =>
            transaction.rollback(made.preset, previewPath: made.previewPath),
      ),
    ),
  );
}

class _PasteDialog extends StatefulWidget {
  const _PasteDialog();

  @override
  State<_PasteDialog> createState() => _PasteDialogState();
}

class _PasteDialogState extends State<_PasteDialog> {
  final _text = TextEditingController();
  bool _unreadable = false;
  bool _reading = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_reading) return;
    _reading = true;
    final shared = await _decode(_text.text);
    _reading = false;
    if (!mounted) return;
    if (shared != null) return Navigator.of(context).pop(shared);
    setState(() => _unreadable = true);
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: S.get('share.paste'),
      body: S.get('share.paste_body'),
      content: TextField(
        key: const ValueKey('filter-code'),
        controller: _text,
        minLines: 3,
        maxLines: 5,
        autocorrect: false,
        enableSuggestions: false,
        onChanged: (_) {
          if (_unreadable) setState(() => _unreadable = false);
        },
        decoration: InputDecoration(
          hintText: 'MEMORIA1:…',
          errorText: _unreadable ? S.get('share.unreadable') : null,
          errorMaxLines: 3,
        ),
      ),
      cancelLabel: S.get('common.cancel'),
      confirmLabel: S.get('share.open'),
      onCancel: () => Navigator.of(context).pop(),
      onConfirm: _open,
    );
  }
}
