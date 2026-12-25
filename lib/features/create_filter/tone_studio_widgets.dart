part of 'tone_studio_page.dart';

// 톤 맞추기 화면의 위쪽: 제목, 크게 보는 사진, 바로 입혀 보는 사진 띠.

class _StudioHeader extends StatelessWidget {
  final VoidCallback onBack;

  const _StudioHeader({required this.onBack});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
      child: Row(
        children: [
          IconButton(
            tooltip: S.get('editor.go_back'),
            onPressed: onBack,
            icon: Icon(backIcon(), size: 21),
            color: AppColors.oceanFoam,
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              S.get('tone.title'),
              style: const TextStyle(
                fontFamily: 'Domine',
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TonePreview extends StatelessWidget {
  final ui.Image? original;
  final ui.Image? filtered;
  final bool showOriginal;
  final ValueChanged<bool> onCompare;

  const _TonePreview({
    required this.original,
    required this.filtered,
    required this.showOriginal,
    required this.onCompare,
  });

  @override
  Widget build(BuildContext context) {
    final image = showOriginal ? original : filtered ?? original;
    return Semantics(
      image: true,
      label: S.get('tone.preview'),
      hint: S.get('tone.hold'),
      child: Listener(
        onPointerDown: (_) => onCompare(true),
        onPointerUp: (_) => onCompare(false),
        onPointerCancel: (_) => onCompare(false),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: ColoredBox(
            color: const Color(0xFFE6EEE8),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (image != null)
                  RawImage(
                    image: image,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
                  ),
                Positioned(
                  left: 12,
                  bottom: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      child: Text(
                        S.get(showOriginal ? 'tone.original' : 'tone.hold'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 필터가 입혀진 작은 사진들. 누르면 위에서 크게 본다.
class _PhotoStrip extends StatelessWidget {
  static const double _size = 58;

  final List<_StripPhoto> photos;
  final _StripPhoto? selected;
  final _StripPhoto? opening;
  final ValueChanged<_StripPhoto> onOpen;
  final VoidCallback onPick;

  const _PhotoStrip({
    required this.photos,
    required this.selected,
    required this.opening,
    required this.onOpen,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _size + 20,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        itemCount: photos.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, index) {
          if (index == 0) return _pickTile();
          final photo = photos[index - 1];
          return _PhotoTile(
            key: ValueKey('tone-photo-${index - 1}'),
            size: _size,
            label: photo.label,
            selected: identical(photo, selected),
            onTap: () => onOpen(photo),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (photo.filtered != null)
                  RawImage(image: photo.filtered, fit: BoxFit.cover),
                if (identical(photo, opening))
                  const ColoredBox(
                    color: Color(0x66000000),
                    child: Center(
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _pickTile() {
    return Semantics(
      button: true,
      label: S.get('tone.my_photo'),
      excludeSemantics: true,
      child: Material(
        color: const Color(0xFFE1EEE5),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: const ValueKey('tone-pick-photo'),
          onTap: onPick,
          borderRadius: BorderRadius.circular(16),
          child: const SizedBox.square(
            dimension: _size,
            child: Icon(Icons.add_photo_alternate_outlined,
                size: 24, color: AppColors.oceanFoam),
          ),
        ),
      ),
    );
  }
}

/// 사진 한 장을 담은 둥근 칸. 고른 칸에는 테두리가 생긴다.
class _PhotoTile extends StatelessWidget {
  final double size;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  const _PhotoTile({
    super.key,
    required this.size,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: size,
          height: size,
          padding: EdgeInsets.all(selected ? 3 : 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: selected
                ? Border.all(color: AppColors.oceanFoam, width: 2)
                : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(selected ? 11 : 16),
            child: ColoredBox(color: const Color(0xFFDDE8E0), child: child),
          ),
        ),
      ),
    );
  }
}
