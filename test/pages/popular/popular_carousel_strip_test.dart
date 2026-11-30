import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/bangumi/bangumi_tag.dart';
import 'package:kazumi/pages/menu/cinema_tokens.dart';
import 'package:kazumi/pages/popular/popular_carousel_strip.dart';

void main() {
  group('PopularCarouselStrip', () {
    testWidgets('renders 0/1/20 items without header and overlaid title', (
      t,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      for (final count in const [0, 1, 20]) {
        for (final height in const [96.0, 220.0]) {
          final items = List.generate(count, (i) => _item(i + 1, score: 8.5));
          await _pumpStrip(t, items, controller, width: 640, height: height);
          expect(find.text('TOP 11-30'), findsNothing);
          if (count == 0) {
            expect(find.text('暂无更多热门番剧'), findsOneWidget);
          } else {
            final posterRect = t.getRect(find.byType(NetworkImgLayer).first);
            final titleRect = t.getRect(find.text('番剧 1'));
            expect(titleRect.bottom, lessThanOrEqualTo(posterRect.bottom + 1));
            expect(titleRect.top, greaterThanOrEqualTo(posterRect.top));
          }
          expect(t.takeException(), isNull);
        }
      }
    });

    testWidgets('does not dispose external ScrollController', (t) async {
      final controller = ScrollController();
      final items = List.generate(12, (i) => _item(i + 1));
      await _pumpStrip(t, items, controller, width: 480, label: '热门精选');
      expect(find.text('热门精选'), findsOneWidget);

      await t.pumpWidget(const SizedBox.shrink());
      expect(() => controller.dispose(), returnsNormally);
    });

    testWidgets('ignores animateTo and detects user drag', (t) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      var starts = 0;
      var ends = 0;
      final items = List.generate(20, (i) => _item(i + 1));

      await _pumpStrip(
        t,
        items,
        controller,
        width: 360,
        onStart: () => starts++,
        onEnd: () => ends++,
      );

      controller.animateTo(
        180,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
      await t.pumpAndSettle();
      expect(controller.offset, 180);
      expect(starts, 0);
      expect(ends, 0);

      await t.drag(find.byType(ListView), const Offset(-140, 0));
      expect(starts, 1);
      await t.pumpAndSettle();
      expect(ends, 1);
    });

    testWidgets('hover zooms poster and pauses, exit restores, tap navigates', (
      t,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final items = List.generate(6, (i) => _item(i + 11));
      var starts = 0;
      var ends = 0;
      Object? pushedArgs;

      await _pumpStrip(
        t,
        items,
        controller,
        onStart: () => starts++,
        onEnd: () => ends++,
        onInfo: (args) => pushedArgs = args,
      );

      double firstScale() {
        final transform = t.widget<Transform>(
          find
              .ancestor(
                of: find.byType(NetworkImgLayer).first,
                matching: find.byType(Transform),
              )
              .first,
        );
        return transform.transform.storage[0];
      }

      double firstTitleOpacity() => t
          .widget<Opacity>(
            find
                .ancestor(
                  of: find.text('番剧 11'),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity;

      final gesture = await t.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: const Offset(1, 1));
      await t.pump();
      await gesture.moveTo(t.getCenter(find.byType(NetworkImgLayer).first));
      await t.pumpAndSettle();
      expect(starts, 1);
      expect(ends, 0);
      expect(find.byType(Tooltip), findsNothing);
      expect(firstScale(), closeTo(1.2, 1e-4));
      expect(firstTitleOpacity(), closeTo(0.0, 1e-4));

      await gesture.moveTo(const Offset(1, 1));
      await t.pumpAndSettle();
      expect(ends, 1);
      expect(firstScale(), closeTo(1.0, 1e-4));
      expect(firstTitleOpacity(), closeTo(1.0, 1e-4));

      await t.tap(find.text('番剧 11'));
      await t.pumpAndSettle();
      expect(identical(pushedArgs, items.first), isTrue);
      expect(find.text('info-route'), findsOneWidget);
    });

    testWidgets(
      'uses cinema dark canvas for horizontal fade edges in dark mode',
      (t) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final items = List.generate(8, (i) => _item(i + 1));

        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 500,
                  child: PopularCarouselStrip(
                    items: items,
                    controller: controller,
                    height: 180,
                    onUserInteractionStart: () {},
                    onUserInteractionEnd: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();

        final fadeColors = t
            .widgetList<DecoratedBox>(find.byType(DecoratedBox))
            .map((box) => box.decoration)
            .whereType<BoxDecoration>()
            .map((dec) => dec.gradient)
            .whereType<LinearGradient>()
            .where(
              (grad) =>
                  (grad.begin == Alignment.centerLeft &&
                      grad.end == Alignment.centerRight) ||
                  (grad.begin == Alignment.centerRight &&
                      grad.end == Alignment.centerLeft),
            )
            .map((grad) => grad.colors.first)
            .toList();

        expect(fadeColors.length, 2);
        for (final color in fadeColors) {
          expect(color, CinemaTokens.darkCanvas.withValues(alpha: 0.64));
        }
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'uses RenderSliverFixedExtentList with exact margins, gaps, maxScrollExtent, gap non-clickability, semantics order, and deep scroll accuracy',
      (t) async {
        // Check 1 and 20 items in both compact (96) and regular (220) heights.
        for (final height in const [96.0, 220.0]) {
          final compact = height < 120;
          final expectedGap = compact ? 12.0 : 18.0;
          const sidePadding = 16.0;
          const stripWidth = 640.0;

          final singleController = ScrollController();
          addTearDown(singleController.dispose);
          await _pumpStrip(
            t,
            [_item(1)],
            singleController,
            width: stripWidth,
            height: height,
          );
          final stripRect1 = t.getRect(find.byType(PopularCarouselStrip));
          final posterRect1 = t.getRect(find.byType(NetworkImgLayer).first);
          expect(posterRect1.left - stripRect1.left, closeTo(sidePadding, 0.5));
          expect(singleController.position.maxScrollExtent, closeTo(0.0, 0.5));

          final controller20 = ScrollController();
          addTearDown(controller20.dispose);
          Object? tappedItem;
          final items20 = List.generate(20, (i) => _item(i + 1));
          await _pumpStrip(
            t,
            items20,
            controller20,
            width: stripWidth,
            height: height,
            onInfo: (args) => tappedItem = args,
          );

          // Verify underlying sliver is RenderSliverFixedExtentList (O(1) layout).
          RenderSliverFixedExtentBoxAdaptor? sliver;
          void findSliver(RenderObject node) {
            if (node is RenderSliverFixedExtentBoxAdaptor) {
              sliver = node;
              return;
            }
            node.visitChildren(findSliver);
          }

          findSliver(t.renderObject(find.byType(ListView)));
          expect(sliver, isA<RenderSliverFixedExtentList>());

          final stripRect = t.getRect(find.byType(PopularCarouselStrip));
          final posterRects = t
              .elementList(find.byType(NetworkImgLayer))
              .map((e) => t.getRect(find.byElementPredicate((el) => el == e)))
              .toList()
            ..sort((a, b) => a.left.compareTo(b.left));
          final posterW = posterRects[0].width;
          expect(
            (sliver! as RenderSliverFixedExtentList).itemExtent,
            closeTo(posterW + expectedGap, 1e-6),
          );
          expect(posterRects[0].left - stripRect.left, closeTo(sidePadding, 0.5));
          expect(
            posterRects[1].left - posterRects[0].right,
            closeTo(expectedGap, 0.5),
          );

          final expectedMaxExtent =
              sidePadding * 2 + 20 * posterW + 19 * expectedGap - stripWidth;
          expect(
            controller20.position.maxScrollExtent,
            closeTo(expectedMaxExtent, 0.5),
          );

          // Tapping strictly inside the gap between card 0 and card 1 must not navigate.
          final gapCenter = Offset(
            (posterRects[0].right + posterRects[1].left) / 2,
            posterRects[0].center.dy,
          );
          await t.tapAt(gapCenter);
          await t.pump();
          expect(tappedItem, isNull);

          // Scrolling to maxScrollExtent aligns last card's right edge to sidePadding.
          controller20.jumpTo(controller20.position.maxScrollExtent);
          await t.pump();
          expect(find.text('番剧 20'), findsOneWidget);
          final lastPosterRects = t
              .elementList(find.byType(NetworkImgLayer))
              .map((e) => t.getRect(find.byElementPredicate((el) => el == e)))
              .toList()
            ..sort((a, b) => a.left.compareTo(b.left));
          expect(
            stripRect.right - lastPosterRects.last.right,
            closeTo(sidePadding, 0.5),
          );
        }

        // Check semantics button bounds match poster bounds (never expanding into card gap)
        // in both regular and compact layouts, and growing items updates maxScrollExtent.
        t.view.physicalSize = const Size(1280, 800);
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.reset);

        final deepController = ScrollController();
        addTearDown(deepController.dispose);
        final semanticsHandle = t.ensureSemantics();
        try {
          for (final height in const [220.0, 96.0]) {
            final expectedGap = height < 120 ? 12.0 : 18.0;
            final boundsController = ScrollController();
            addTearDown(boundsController.dispose);
            await t.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 1280,
                      child: PopularCarouselStrip(
                        items: List.generate(20, (i) => _item(i + 1)),
                        controller: boundsController,
                        height: height,
                        onUserInteractionStart: () {},
                        onUserInteractionEnd: () {},
                      ),
                    ),
                  ),
                ),
              ),
            );
            await t.pump();

            final posterRects = t
                .elementList(find.byType(NetworkImgLayer))
                .map((e) => t.getRect(find.byElementPredicate((el) => el == e)))
                .toList()
              ..sort((a, b) => a.left.compareTo(b.left));
            final firstSemantics = t.getSemantics(find.text('番剧 1'));
            final secondSemantics = t.getSemantics(find.text('番剧 2'));
            expect(firstSemantics.label, contains('番剧 1'));
            expect(secondSemantics.label, contains('番剧 2'));
            expect(firstSemantics.indexInParent, 0);
            expect(secondSemantics.indexInParent, 1);

            final firstGlobalRect = _globalSemanticsRect(firstSemantics);
            final secondGlobalRect = _globalSemanticsRect(secondSemantics);
            expect(firstGlobalRect.left, closeTo(posterRects[0].left, 0.5));
            expect(firstGlobalRect.right, closeTo(posterRects[0].right, 0.5));
            expect(firstGlobalRect.width, closeTo(posterRects[0].width, 0.5));
            expect(secondGlobalRect.left, closeTo(posterRects[1].left, 0.5));
            expect(
              secondGlobalRect.left - firstGlobalRect.right,
              closeTo(expectedGap, 0.5),
            );
          }

          await t.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 640,
                    child: PopularCarouselStrip(
                      items: List.generate(20, (i) => _item(i + 1)),
                      controller: deepController,
                      height: 220,
                      onUserInteractionStart: () {},
                      onUserInteractionEnd: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await t.pump();
          final extent20 = deepController.position.maxScrollExtent;

          await t.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 640,
                    child: PopularCarouselStrip(
                      items: List.generate(1000, (i) => _item(i + 1)),
                      controller: deepController,
                      height: 220,
                      onUserInteractionStart: () {},
                      onUserInteractionEnd: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await t.pump();
          final extent1000 = deepController.position.maxScrollExtent;
          expect(extent1000, greaterThan(extent20 * 40));

          deepController.jumpTo(extent1000);
          await t.pump();
          expect(find.text('番剧 1000'), findsOneWidget);
          expect(t.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });
}

Rect _globalSemanticsRect(SemanticsNode node) {
  var rect = node.rect;
  SemanticsNode? current = node;
  while (current != null) {
    final transform = current.transform;
    if (transform != null) {
      rect = MatrixUtils.transformRect(transform, rect);
    }
    current = current.parent;
  }
  return rect;
}

Future<void> _pumpStrip(
  WidgetTester tester,
  List<BangumiItem> items,
  ScrollController controller, {
  double width = 500,
  double height = 180,
  String label = '',
  VoidCallback? onStart,
  VoidCallback? onEnd,
  void Function(Object?)? onInfo,
}) async {
  final strip = SizedBox(
    width: width,
    child: PopularCarouselStrip(
      items: items,
      controller: controller,
      height: height,
      label: label,
      onUserInteractionStart: onStart ?? () {},
      onUserInteractionEnd: onEnd ?? () {},
    ),
  );
  final module = createModule(
    register: (c) => c
      ..route(
        '/',
        child: (_, _) => Scaffold(body: Center(child: strip)),
      )
      ..route(
        '/info/',
        child: (_, s) {
          onInfo?.call(s.arguments);
          return const Scaffold(body: Text('info-route'));
        },
      ),
  );
  await tester.pumpWidget(
    ModularApp(
      key: UniqueKey(),
      module: module,
      child: Builder(
        builder: (ctx) =>
            MaterialApp.router(routerConfig: ModularApp.routerConfigOf(ctx)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

BangumiItem _item(int id, {double score = 0}) => BangumiItem(
  id: id,
  type: 2,
  name: 'Anime $id',
  nameCn: '番剧 $id',
  summary: '',
  airDate: '2026-01-01',
  airWeekday: 1,
  rank: 0,
  images: const <String, String>{},
  tags: const <BangumiTag>[],
  alias: const <String>[],
  ratingScore: score,
  votes: 0,
  votesCount: const <int>[],
  info: '',
);
