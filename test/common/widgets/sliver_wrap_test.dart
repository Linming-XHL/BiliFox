import 'package:bilifox/common/widgets/sliver_wrap.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

// Count actual render-tree sibling lookups (rather than wall-clock time, which
// varies by runner). Count layout only, not paint/hit testing.
class _MeasuredWrap extends SliverFixedWrap {
  const _MeasuredWrap({required super.delegate})
    : super(mainAxisExtent: 12, spacing: 4, runSpacing: 3);

  @override
  _MeasuredRenderWrap createRenderObject(BuildContext context) =>
      _MeasuredRenderWrap(
        childManager: context as SliverMultiBoxAdaptorElement,
      );
}

class _MeasuredRenderWrap extends RenderSliverFixedWrap {
  _MeasuredRenderWrap({required super.childManager})
    : super(mainAxisExtent: 12, spacing: 4, runSpacing: 3);

  int siblingSteps = 0;
  bool _inLayout = false;

  @override
  RenderBox? childAfter(RenderBox child) {
    if (_inLayout) siblingSteps++;
    return super.childAfter(child);
  }

  @override
  void performLayout() {
    siblingSteps = 0;
    _inLayout = true;
    try {
      super.performLayout();
    } finally {
      _inLayout = false;
    }
  }
}

Widget _page({
  required int count,
  required double width,
  required double height,
  ScrollController? controller,
  Axis axis = Axis.vertical,
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        height: height,
        child: CustomScrollView(
          controller: controller,
          scrollDirection: axis,
          slivers: [
            _MeasuredWrap(
              delegate: SliverChildBuilderDelegate(
                (_, i) => SizedBox(key: ValueKey(i), width: 32, height: 32),
                childCount: count,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('packing and placement use linear sibling walks', (tester) async {
    const count = 240;
    await tester.pumpWidget(_page(count: count, width: 720, height: 400));
    final render = tester.renderObject<_MeasuredRenderWrap>(
      find.byType(_MeasuredWrap),
    );
    // Use an already mounted tree: Flutter's debug-only integrity checks walk
    // every sibling on each initial insertion. Repack and lay out every chip.
    render
      ..markRowsDirty()
      ..markNeedsLayout();
    await tester.pump();
    // 20 chips per row; include the end of a row and the last row.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey(19))),
      const Offset(684, 0),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey(20))),
      const Offset(0, 15),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey(239))),
      const Offset(684, 165),
    );
    expect(render.siblingSteps, lessThan(count * 10));
  });

  testWidgets('wrap retains horizontal geometry when resized', (tester) async {
    await tester.pumpWidget(
      _page(count: 40, width: 100, height: 180, axis: Axis.horizontal),
    );
    final chip = find.byKey(const ValueKey(5));
    expect(tester.getTopLeft(chip), const Offset(15, 0));
    await tester.pumpWidget(
      _page(count: 40, width: 100, height: 110, axis: Axis.horizontal),
    );
    expect(tester.getTopLeft(chip), const Offset(15, 72));
  });

  testWidgets('can jump back to rows with no surviving children', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _page(count: 3000, width: 180, height: 90, controller: controller),
    );
    for (final offset in [150.0, 450.0, 750.0, 1050.0]) {
      controller.jumpTo(offset);
      await tester.pump();
    }
    expect(find.byKey(const ValueKey(0)), findsNothing);
    controller.jumpTo(0);
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(const ValueKey(0))), Offset.zero);
    expect(tester.takeException(), isNull);
  });
}
