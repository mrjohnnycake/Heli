// The index column of a track list fits its largest number in the app's
// font (a podcast can have hundreds or thousands of episodes).
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heli/pages/common.dart';
import 'package:heli/state.dart';

import 'pages_smoke_test.dart' show appFor, prepareEnv;

void main() {
  setUpAll(prepareEnv);

  for (final (count, min) in [(963, 26.0), (9999, 26.0), (1200, 32.0)]) {
    testWidgets('$count rows fit with a minimum of $min', (t) async {
      final app = AppState();
      addTearDown(app.dispose);
      await t.pumpWidget(
        appFor(
          app,
          child: Center(
            child: SizedBox(
              height: 46,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RowIndex(
                    n: count,
                    hover: false,
                    current: false,
                    playing: false,
                    width: RowIndex.widthFor(count, min: min),
                    align: Alignment.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final text = t.renderObject<RenderParagraph>(find.text('$count'));
      expect(text.didExceedMaxLines, isFalse);
      expect(
        text.size.width,
        lessThanOrEqualTo(RowIndex.widthFor(count, min: min)),
      );
    });
  }

  testWidgets('a label (an episode number) shows instead of the row', (
    t,
  ) async {
    final app = AppState();
    addTearDown(app.dispose);
    await t.pumpWidget(
      appFor(
        app,
        child: Center(
          child: SizedBox(
            height: 46,
            child: RowIndex(
              n: 1,
              label: '763',
              hover: false,
              current: false,
              playing: false,
              width: RowIndex.widthForLabel('763', min: 26),
            ),
          ),
        ),
      ),
    );
    expect(find.text('763'), findsOneWidget);
    expect(find.text('1'), findsNothing);
    expect(
      t.renderObject<RenderParagraph>(find.text('763')).didExceedMaxLines,
      isFalse,
    );
  });

  test('short lists keep their minimum width', () {
    expect(RowIndex.widthFor(12, min: 26), 26);
    expect(RowIndex.widthFor(0), 32);
  });
}
