import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import '../../../core/theme/app_colors.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/utils/platform_utils.dart';
import '../../../core/widgets/filter_shelf.dart';
import '../../../core/widgets/pressable.dart';
import '../../../domain/models/filter_preset.dart';
import 'editor_slider.dart';

/// 묶음만 먼저 보여 주고, 누르면 그 오른쪽으로 필터가 펼쳐지는 줄.
class FilterStrip extends StatefulWidget {
  final List<FilterPreset> presets;
  final String? selectedId;
  final ValueChanged<FilterPreset?> onSelect;
  final Set<String> favoriteIds;

  /// 지금 편집하는 사진에 필터를 입힌 미리보기(필터 id별). 아직 없으면 견본
  /// 사진을 보여 준다.
  final Map<String, Uint8List> thumbnails;

  /// 화면에 보이는 필터의 미리보기가 필요할 때 부른다.
  final ValueChanged<FilterPreset>? onThumbnailNeeded;
  final ValueChanged<String>? onFavoriteToggle;

  /// 주면 커스텀 묶음의 맨 앞에 '톤 가져오기' 칸을 둔다.
  final VoidCallback? onImportTone;

  const FilterStrip({
    super.key,
    required this.presets,
    required this.selectedId,
    required this.onSelect,
    this.favoriteIds = const {},
    this.thumbnails = const {},
    this.onThumbnailNeeded,
    this.onFavoriteToggle,
    this.onImportTone,
  });

  @override
  State<FilterStrip> createState() => _FilterStripState();
}

class _FilterStripState extends State<FilterStrip> {
  static const _tile = 84.0;
  static const _narrow = 54.0;
  static const _gap = 8.0;
  static const _side = 12.0;

  final _scroll = ScrollController();
  late FilterShelf? _open = _shelfOfSelected();

  @override
  void initState() {
    super.initState();
    _reveal(widget.selectedId, animate: false);
  }

  @override
  void didUpdateWidget(FilterStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final id = widget.selectedId;
    if (id == null ||
        (oldWidget.selectedId == id &&
            oldWidget.presets.length == widget.presets.length)) {
      return;
    }
    // 홈에서 고르고 들어온 필터나 방금 만든 필터는 그 묶음을 펼쳐 보여 준다.
    final open = _open;
    final seen = open != null &&
        open
            .pick(widget.presets, widget.favoriteIds)
            .any((preset) => preset.id == id);
    if (!seen) _open = _shelfOfSelected();
    _reveal(id, animate: true);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  FilterShelf? _shelfOfSelected() {
    final id = widget.selectedId;
    if (id == null || id == BuiltinPresets.originalId) return null;
    final preset =
        widget.presets.where((preset) => preset.id == id).firstOrNull;
    return preset == null ? null : FilterShelf.of(preset);
  }

  /// 비어 있는 묶음은 보여 주지 않는다. 커스텀은 비어 있어도 만드는 길이 있으면 보여 준다.
  List<(FilterShelf, List<FilterPreset>)> get _shelves => [
        for (final shelf in FilterShelf.values)
          if (shelf.pick(widget.presets, widget.favoriteIds) case final inside
              when inside.isNotEmpty ||
                  (shelf == FilterShelf.custom && widget.onImportTone != null))
            (shelf, inside),
      ];

  bool get _hasOriginal =>
      widget.presets.any((preset) => preset.id == BuiltinPresets.originalId);

  /// 묶음 네 개가 한눈에 들어오는 폭.
  double _shelfWidth(double viewport) {
    final others = _side * 2 + (_hasOriginal ? _narrow + _gap : 0) + _gap * 3;
    return math.max(((viewport - others) / 4).clamp(64.0, _tile), _nameWidth);
  }

  /// 네 글자짜리 묶음 이름이 잘리지 않는 폭. 글자를 키우면 함께 넓어진다.
  double get _nameWidth => MediaQuery.textScalerOf(context).scale(13) * 4.15;

  double get _favoritesWidth => math.max(_narrow, _nameWidth);

  int _leading(FilterShelf shelf) =>
      shelf == FilterShelf.custom && widget.onImportTone != null ? 1 : 0;

  void _toggle(FilterShelf shelf) {
    hapticLight();
    setState(() => _open = _open == shelf ? null : shelf);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      // 누른 묶음을 왼쪽 끝으로 데려와 펼친 필터가 많이 보이게 한다.
      _scrollTo(_open == null ? 0 : _startOf(shelf) - _side, animate: true);
    });
  }

  double _startOf(FilterShelf shelf) {
    final width = _shelfWidth(_scroll.position.viewportDimension);
    var x = _side + (_hasOriginal ? _narrow + _gap : 0);
    for (final (each, inside) in _shelves) {
      if (each == shelf) break;
      x += _widthOf(each, width);
      if (each == _open) x += _inside(each, inside);
    }
    return x;
  }

  double _widthOf(FilterShelf shelf, double width) =>
      (shelf == FilterShelf.favorites ? _favoritesWidth : width) + _gap;

  double _inside(FilterShelf shelf, List<FilterPreset> presets) =>
      (presets.length + _leading(shelf)) * (_tile + _gap);

  void _scrollTo(double target, {required bool animate}) {
    final position = _scroll.position;
    final width = _shelfWidth(position.viewportDimension);
    var content = _side * 2 - _gap + (_hasOriginal ? _narrow + _gap : 0);
    for (final (shelf, inside) in _shelves) {
      content += _widthOf(shelf, width);
      if (shelf == _open) content += _inside(shelf, inside);
    }
    final end =
        (content - position.viewportDimension).clamp(0.0, double.infinity);
    final to = target.clamp(0.0, end);
    if (animate && !AppMotion.reduced(context)) {
      _scroll.animateTo(to,
          duration: AppMotion.panel, curve: AppMotion.easeOut);
    } else {
      _scroll.jumpTo(to);
    }
  }

  /// 고른 필터가 화면 밖에 있으면 데려온다.
  void _reveal(String? id, {required bool animate}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final open = _open;
      if (!mounted || !_scroll.hasClients || open == null) return;
      final index = open
          .pick(widget.presets, widget.favoriteIds)
          .indexWhere((preset) => preset.id == id);
      if (index < 0) return;
      final position = _scroll.position;
      final width = _shelfWidth(position.viewportDimension);
      final start = _startOf(open) +
          _widthOf(open, width) +
          (index + _leading(open)) * (_tile + _gap);
      if (start >= position.pixels &&
          start + _tile <= position.pixels + position.viewportDimension &&
          start + _tile <=
              position.maxScrollExtent + position.viewportDimension) {
        return;
      }
      _scrollTo(start - (position.viewportDimension - _tile) / 2,
          animate: animate);
    });
  }

  @override
  Widget build(BuildContext context) {
    final original = widget.presets
        .where((preset) => preset.id == BuiltinPresets.originalId)
        .firstOrNull;
    return SizedBox(
      // 견본은 정사각형, 그 아래 이름 한 줄. 시스템 글자 크기를 따른다.
      height: _tile +
          14 +
          (MediaQuery.textScalerOf(context).scale(13) * 1.35).ceilToDouble(),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = _shelfWidth(constraints.maxWidth);
          return SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(left: _side, right: _side - _gap),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (original != null) _presetTile(original, width: _narrow),
                for (final (shelf, inside) in _shelves) ...[
                  _shelfTile(shelf, inside, width),
                  SideDrawer(
                    key: ValueKey('shelf-${shelf.name}-inside'),
                    open: _open == shelf,
                    builder: (_) => Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_leading(shelf) == 1) _importTile(),
                        for (final preset in inside) _presetTile(preset),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  /// 안에 든 필터 넷을 모아 보여 주는 묶음. 펼친 동안에는 접는 화살표를 얹는다.
  Widget _shelfTile(
    FilterShelf shelf,
    List<FilterPreset> inside,
    double width,
  ) {
    final open = _open == shelf;
    final pictures = inside.take(4).toList();
    for (final preset in pictures) {
      widget.onThumbnailNeeded?.call(preset);
    }
    final holdsSelected = !open &&
        inside.any((preset) => preset.id == widget.selectedId) &&
        shelf != FilterShelf.favorites;
    return Semantics(
      expanded: open,
      child: Pressable(
        key: ValueKey('shelf-${shelf.name}'),
        label: shelf.label,
        onTap: () => _toggle(shelf),
        child: _frame(
          width: shelf == FilterShelf.favorites ? _favoritesWidth : width,
          selected: open || holdsSelected,
          outlined: holdsSelected,
          name: shelf.label,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (shelf == FilterShelf.favorites)
                const _IconFace(Icons.favorite_rounded)
              else if (inside.isEmpty)
                const _IconFace(Icons.add_rounded)
              else
                _Mosaic([
                  for (final preset in pictures)
                    _FilterThumbnail(
                      preset: preset,
                      bytes: widget.thumbnails[preset.id],
                      isFavorite: false,
                    ),
                ]),
              if (open)
                const ColoredBox(
                  color: EditorColors.accent,
                  child: Icon(Icons.chevron_left_rounded,
                      color: EditorColors.onAccent, size: 34),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _importTile() {
    return Pressable(
      key: const ValueKey('filter-import-tone'),
      label: S.get('home.tone'),
      onTap: widget.onImportTone,
      child: _frame(
        selected: false,
        name: S.get('home.tone'),
        child: const _IconFace(Icons.colorize_rounded),
      ),
    );
  }

  Widget _presetTile(FilterPreset preset, {double width = _tile}) {
    final original = preset.id == BuiltinPresets.originalId;
    final selected =
        preset.id == (widget.selectedId ?? BuiltinPresets.originalId);
    final name = original ? S.get('tone.original') : preset.name;
    widget.onThumbnailNeeded?.call(preset);
    return Pressable(
      // 이름만으로는 어느 카메라의 색인지 알기 어려워 낭독기에는 함께 읽어 준다.
      label:
          preset.brand == null ? name : '${FilterShelf.of(preset).label} $name',
      selected: selected,
      onTap: () {
        hapticLight();
        widget.onSelect(selected ? null : preset);
      },
      onLongPress: widget.onFavoriteToggle == null || original
          ? null
          : () {
              hapticLight();
              widget.onFavoriteToggle!(preset.id);
            },
      child: _frame(
        width: width,
        selected: selected,
        outlined: selected,
        name: name,
        child: _FilterThumbnail(
          preset: preset,
          bytes: widget.thumbnails[preset.id],
          isFavorite: widget.favoriteIds.contains(preset.id),
        ),
      ),
    );
  }

  Widget _frame({
    double width = _tile,
    required bool selected,
    bool outlined = false,
    required String name,
    required Widget child,
  }) {
    return Container(
      margin: const EdgeInsets.only(right: _gap, top: 4, bottom: 4),
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: AnimatedContainer(
              duration: AppMotion.duration(context, AppMotion.panel),
              curve: AppMotion.easeOut,
              // 견본 위에 그려 이름까지 두르지 않는다.
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: outlined ? EditorColors.accent : Colors.transparent,
                  width: 3,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: child,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            name,
            style: TextStyle(
              fontSize: 13,
              height: 1.35,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
              color: selected ? EditorColors.accent : EditorColors.text,
            ),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// 사진 넷을 두 줄로 놓은 그림. 넷이 안 되면 앞의 것으로 채운다.
class _Mosaic extends StatelessWidget {
  final List<Widget> pictures;

  const _Mosaic(this.pictures);

  @override
  Widget build(BuildContext context) {
    Widget row(int first) => Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final i in [first, first + 1]) ...[
                if (i != first) const SizedBox(width: 2),
                Expanded(child: pictures[i % pictures.length]),
              ],
            ],
          ),
        );
    return Column(children: [row(0), const SizedBox(height: 2), row(2)]);
  }
}

class _IconFace extends StatelessWidget {
  final IconData icon;

  const _IconFace(this.icon);

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: EditorColors.control,
        child: Icon(icon, color: EditorColors.accent, size: 28),
      );
}

class _FilterThumbnail extends StatelessWidget {
  final FilterPreset preset;
  final Uint8List? bytes;
  final bool isFavorite;

  const _FilterThumbnail({
    required this.preset,
    required this.bytes,
    required this.isFavorite,
  });

  @override
  Widget build(BuildContext context) {
    final path = preset.thumbnailPath;

    final own = bytes;
    Widget image;
    if (own != null) {
      image = Image.memory(own, fit: BoxFit.cover, gaplessPlayback: true);
    } else if (path.startsWith('assets/')) {
      image = Image.asset(
        path,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    } else if (path.isNotEmpty) {
      image = Image.file(
        File(path),
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    } else {
      image = _placeholder();
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        // 읽는 동안에도 누를 자리가 보이게 한다.
        const ColoredBox(color: EditorColors.control),
        image,
        if (isFavorite)
          Positioned(
            top: 4,
            right: 4,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.favorite_rounded,
                color: AppColors.accentOnDark,
                size: 16,
              ),
            ),
          ),
      ],
    );
  }

  Widget _placeholder() {
    return Container(
      color: EditorColors.line,
      child: const Center(
        child:
            Icon(Icons.filter_rounded, color: EditorColors.textDim, size: 24),
      ),
    );
  }
}

/// Intensity slider shown below the filter strip
class IntensitySlider extends StatelessWidget {
  final double value; // 0.0 ~ 1.0
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;

  const IntensitySlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: EditorSlider(
        label: S.get('editor.effect_strength'),
        value: value,
        min: 0,
        max: 1,
        format: EditorSlider.percent,
        onChangeStart: onChangeStart,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      ),
    );
  }
}

img.Image fixedFilterSampleForTest() {
  final image = img.Image(width: 72, height: 72);
  for (int y = 0; y < 72; y++) {
    for (int x = 0; x < 72; x++) {
      // simple non-solid gradient
      final v = (x + y) * 255 ~/ 142;
      image.setPixelRgb(x, y, v, v, v);
    }
  }
  return image;
}
