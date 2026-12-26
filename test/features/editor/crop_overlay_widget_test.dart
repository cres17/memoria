import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/features/editor/widgets/crop_overlay_widget.dart';

void main() {
  testWidgets('dragging a corner resizes the frame, also from just outside it',
      (tester) async {
    var rect = const Rect.fromLTRB(0, 0, 1, 1);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 336,
            height: 236,
            child: StatefulBuilder(
              builder: (context, setState) => CropOverlayWidget(
                imageSize: const Size(300, 200),
                touchMargin: 18,
                cropLeft: rect.left,
                cropTop: rect.top,
                cropRight: rect.right,
                cropBottom: rect.bottom,
                gridMode: CropGridMode.thirds,
                onCropChanged: (left, top, right, bottom) => setState(
                  () => rect = Rect.fromLTRB(left, top, right, bottom),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final box = tester.getRect(find.byType(CropOverlayWidget));
    await tester.dragFrom(
      box.topLeft + const Offset(10, 10),
      const Offset(60, 50),
    );
    await tester.pump();

    expect(rect.left, closeTo(60 / 300, 0.02));
    expect(rect.top, closeTo(50 / 200, 0.02));
    expect(rect.right, 1);
    expect(rect.bottom, 1);
  });
}
