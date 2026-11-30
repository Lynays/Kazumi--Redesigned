import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/bangumi/bangumi_tag.dart';
import 'package:kazumi/pages/popular/popular_carousel_region.dart';
import 'package:kazumi/pages/popular/popular_carousel_strip.dart';

void main() {
  group('PopularCarouselRegion', () {
    testWidgets('stacks 3 rows vertically with >=0.85 ratio & own drag', (
      t,
    ) async {
      final rows = List.generate(
        3,
        (r) => List.generate(16, (i) => _item(r * 20 + i + 11)),
      );
      await _pumpRegion(t, rows, size: const Size(640, 560));

      final strips = find.byType(PopularCarouselStrip);
      expect(strips, findsNWidgets(3));
      final r0 = t.getRect(strips.at(0));
      final r1 = t.getRect(strips.at(1));
      final r2 = t.getRect(strips.at(2));
      expect(r0.top, lessThan(r1.top));
      expect(r1.top, lessThan(r2.top));
      expect(r0.left, closeTo(r1.left, 0.5));
      expect(r1.height / r0.height, greaterThanOrEqualTo(0.85));

      final lists = find.byType(ListView);
      final c0 = t.widget<ListView>(lists.at(0)).controller!;
      final c1 = t.widget<ListView>(lists.at(1)).controller!;
      final before0 = c0.offset;
      await t.drag(lists.at(0), const Offset(-160, 0));
      await t.pump();
      expect(c0.offset, greaterThan(before0));
      expect(c1.hasClients, isTrue);
    });

    testWidgets('cruises at staggered speeds and skips empty rows', (t) async {
      final rows = [
        List.generate(16, (i) => _item(i + 11)),
        const <BangumiItem>[],
        List.generate(16, (i) => _item(i + 51)),
      ];
      await _pumpRegion(t, rows, size: const Size(480, 560));
      await t.pump();

      final lists = find.byType(ListView);
      final c0 = t.widget<ListView>(lists.at(0)).controller!;
      final c2 = t.widget<ListView>(lists.at(1)).controller!;
      final s0 = c0.offset;
      final s2 = c2.offset;
      expect(s2, greaterThan(s0));

      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      final d0 = c0.offset - s0;
      final d2 = c2.offset - s2;
      expect(d0, greaterThan(5));
      expect(d2, greaterThan(d0));
    });

    testWidgets('pauses only hovered row, obeys reduce-motion & disposes', (
      t,
    ) async {
      final rows = List.generate(
        3,
        (r) => List.generate(16, (i) => _item(r * 20 + i + 11)),
      );
      await _pumpRegion(t, rows, size: const Size(480, 560));
      await t.pump();

      final lists = find.byType(ListView);
      final c0 = t.widget<ListView>(lists.at(0)).controller!;
      final c2 = t.widget<ListView>(lists.at(2)).controller!;

      final gesture = await t.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: const Offset(1, 1));
      await t.pump();
      await gesture.moveTo(
        t.getCenter(find.byType(PopularCarouselStrip).first),
      );
      await t.pump();
      final p0 = c0.offset;
      final p2 = c2.offset;

      for (var i = 0; i < 15; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(c0.offset, p0);
      expect(c2.offset, greaterThan(p2));

      await gesture.moveTo(const Offset(1, 1));
      await _pumpRegion(
        t,
        rows,
        size: const Size(480, 560),
        disableAnimations: true,
      );
      final r0 = c0.offset;
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(c0.offset, r0);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 2));
      expect(t.takeException(), isNull);
    });

    testWidgets('pauses offscreen rows and resumes at the same offsets', (
      t,
    ) async {
      final vertical = ScrollController();
      addTearDown(vertical.dispose);
      final rows = List.generate(
        3,
        (r) => List.generate(16, (i) => _item(r * 20 + i + 11)),
      );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 480,
                height: 240,
                child: SingleChildScrollView(
                  controller: vertical,
                  child: Column(
                    children: [
                      SizedBox(
                        height: 204,
                        child: PopularCarouselRegion(rows: rows),
                      ),
                      const SizedBox(height: 300),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final controllers = t
          .widgetList<ListView>(find.byType(ListView))
          .map((list) => list.controller!)
          .toList();
      List<double> offsets() =>
          controllers.map((controller) => controller.offset).toList();
      await t.pump(const Duration(milliseconds: 50));
      await t.pump(const Duration(milliseconds: 50));
      expect(offsets().first, greaterThan(0.0));

      vertical.jumpTo(vertical.position.maxScrollExtent);
      await t.pump();
      final paused = offsets();
      await t.pump(const Duration(milliseconds: 250));
      expect(offsets(), paused);

      vertical.jumpTo(0);
      await t.pump();
      expect(offsets(), paused);
      await t.pump(const Duration(milliseconds: 50));
      await t.pump(const Duration(milliseconds: 50));
      for (var i = 0; i < controllers.length; i++) {
        expect(controllers[i].offset, greaterThan(paused[i]));
      }
    });

    testWidgets('cancels pending row reset on hover and reduce-motion', (
      t,
    ) async {
      final rows = List.generate(
        3,
        (r) => List.generate(16, (i) => _item(r * 20 + i + 11)),
      );
      await _pumpRegion(t, rows, size: const Size(480, 560));
      await t.pump();

      final lists = find.byType(ListView);
      final c0 = t.widget<ListView>(lists.at(0)).controller!;
      final max0 = c0.position.maxScrollExtent;
      double row0Opacity() => t
          .widget<AnimatedOpacity>(
            find
                .ancestor(
                  of: find.byType(PopularCarouselStrip).first,
                  matching: find.byType(AnimatedOpacity),
                )
                .first,
          )
          .opacity;

      c0.jumpTo(max0 - 1.0);
      await t.pump(const Duration(milliseconds: 40));
      await t.pump(const Duration(milliseconds: 40));
      await t.pump();
      expect(row0Opacity(), 0.0);

      final gesture = await t.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: const Offset(1, 1));
      await t.pump();
      await gesture.moveTo(
        t.getCenter(find.byType(PopularCarouselStrip).first),
      );
      await t.pump();
      expect(row0Opacity(), 1.0);

      await t.pump(const Duration(milliseconds: 250));
      expect(c0.offset, greaterThan(max0 - 5.0));

      await gesture.moveTo(const Offset(1, 1));
      await t.pump();
      await t.pump(const Duration(milliseconds: 40));
      await t.pump(const Duration(milliseconds: 40));
      await t.pump();
      expect(row0Opacity(), 0.0);

      await _pumpRegion(
        t,
        rows,
        size: const Size(480, 560),
        disableAnimations: true,
      );
      expect(row0Opacity(), 1.0);

      await t.pump(const Duration(milliseconds: 250));
      expect(c0.offset, greaterThan(max0 - 5.0));
      expect(t.takeException(), isNull);
    });

    testWidgets(
      'emits 0 start/end notifications during 60 steady cruise frames with exact speeds and caps long frame deltas',
      (t) async {
        final rows = List.generate(
          3,
          (r) => List.generate(30, (i) => _item(r * 100 + i + 11)),
        );
        var starts = 0;
        var updates = 0;
        var ends = 0;
        var recording = false;

        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (recording && n.metrics.axis == Axis.horizontal) {
                    if (n is ScrollStartNotification) starts++;
                    if (n is ScrollUpdateNotification) updates++;
                    if (n is ScrollEndNotification) ends++;
                  }
                  return false;
                },
                child: SizedBox(
                  width: 1280,
                  height: 520,
                  child: PopularCarouselRegion(rows: rows),
                ),
              ),
            ),
          ),
        );
        await t.pump();
        const frameStep = Duration(microseconds: 16667);
        for (var i = 0; i < 4; i++) {
          await t.pump(frameStep);
        }

        final controllers = t
            .widgetList<ListView>(find.byType(ListView))
            .map((l) => l.controller!)
            .toList();
        final before = controllers.map((c) => c.offset).toList();

        recording = true;
        for (var i = 0; i < 60; i++) {
          await t.pump(frameStep);
        }
        recording = false;

        expect(starts, 0);
        expect(ends, 0);
        expect(updates, 180);
        expect(controllers[0].offset - before[0], closeTo(24.0, 0.05));
        expect(controllers[1].offset - before[1], closeTo(15.5, 0.05));
        expect(controllers[2].offset - before[2], closeTo(31.0, 0.05));

        // A single long frame (500ms) must still cap displacement at 50ms.
        final beforeLongFrame = controllers.map((c) => c.offset).toList();
        await t.pump(const Duration(milliseconds: 500));
        expect(
          controllers[0].offset - beforeLongFrame[0],
          closeTo(24.0 * 0.05, 0.05),
        );
        expect(
          controllers[1].offset - beforeLongFrame[1],
          closeTo(15.5 * 0.05, 0.05),
        );
        expect(
          controllers[2].offset - beforeLongFrame[2],
          closeTo(31.0 * 0.05, 0.05),
        );
      },
    );

    testWidgets(
      'allows first touch tap and touch-hold drag to interrupt moving carousel posters',
      (t) async {
        final rows = List.generate(
          3,
          (r) => List.generate(20, (i) => _item(r * 100 + i + 11)),
        );
        Object? pushedArgs;
        final module = createModule(
          register: (c) => c
            ..route(
              '/',
              child: (_, _) => Scaffold(
                body: SizedBox(
                  width: 960,
                  height: 520,
                  child: PopularCarouselRegion(rows: rows),
                ),
              ),
            )
            ..route(
              '/info/',
              child: (_, s) {
                pushedArgs = s.arguments;
                return const Scaffold(body: Text('info-route'));
              },
            ),
        );

        await t.pumpWidget(
          ModularApp(
            key: UniqueKey(),
            module: module,
            child: Builder(
              builder: (ctx) => MaterialApp.router(
                routerConfig: ModularApp.routerConfigOf(ctx),
              ),
            ),
          ),
        );
        await t.pump();
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 16));
        }

        final c0 = t.widget<ListView>(find.byType(ListView).first).controller!;
        expect(c0.offset, greaterThan(0));

        // Touch down & hold on moving row 0 -> halts immediately without jumping.
        final row0Center = t.getCenter(find.byType(PopularCarouselStrip).first);
        final touch = await t.startGesture(row0Center);
        await t.pump();
        final heldOffset = c0.offset;
        for (var i = 0; i < 5; i++) {
          await t.pump(const Duration(milliseconds: 30));
        }
        expect(c0.offset, closeTo(heldOffset, 0.01));
        await touch.moveBy(const Offset(-30, 0));
        await t.pump();
        await touch.moveBy(const Offset(-90, 0));
        await t.pump();
        expect(c0.offset, greaterThan(heldOffset + 40));
        await touch.up();
        await t.pump(const Duration(milliseconds: 300));
        await t.pump();

        // Cruise resumes smoothly after drag settles.
        final afterDrag = c0.offset;
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 25));
        }
        expect(c0.offset, greaterThan(afterDrag));

        // First touch tap directly on a moving poster navigates immediately.
        final movingPoster = find.text('番剧 13');
        expect(movingPoster, findsOneWidget);
        await t.tap(movingPoster);
        await t.pumpAndSettle();
        expect(find.text('info-route'), findsOneWidget);
        expect((pushedArgs as BangumiItem).id, 13);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'clamps out-of-range offset back into bounds when items shrink or row widens mid-cruise',
      (t) async {
        // Case 1: Shrink row 0 from 20 items -> 2 items while actively cruising past 900px.
        final fullRows = List.generate(
          3,
          (r) => List.generate(20, (i) => _item(r * 100 + i + 11)),
        );
        await _pumpRegion(t, fullRows, size: const Size(640, 560));
        await t.pump();

        final c0 = t.widget<ListView>(find.byType(ListView).first).controller!;
        c0.jumpTo(900.0);
        // Pump several frames so CarouselCruiseScrollActivity is actively cruising.
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 25));
        }
        expect(c0.offset, greaterThan(900.0));

        // Shrink row 0 to 2 items (maxScrollExtent -> 0.0), including a tick on
        // the same frame via duration.
        final shrunkRows = [
          List.generate(2, (i) => _item(i + 11)),
          fullRows[1],
          fullRows[2],
        ];
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 640,
                  height: 560,
                  child: PopularCarouselRegion(rows: shrunkRows),
                ),
              ),
            ),
          ),
          duration: const Duration(milliseconds: 16),
        );
        for (var i = 0; i < 36; i++) {
          await t.pump(const Duration(milliseconds: 16));
        }

        expect(c0.position.maxScrollExtent, closeTo(0.0, 0.5));
        expect(c0.offset, closeTo(0.0, 0.5));
        expect(find.text('番剧 11'), findsOneWidget);
        expect(find.text('番剧 12'), findsOneWidget);

        // Case 2: Widen row available width mid-cruise so 4 items fit with maxScrollExtent == 0.
        final fourItemRows = [
          List.generate(4, (i) => _item(i + 11)),
          fullRows[1],
          fullRows[2],
        ];
        await _pumpRegion(t, fourItemRows, size: const Size(360, 560));
        await t.pump();
        final cWide = t
            .widget<ListView>(find.byType(ListView).first)
            .controller!;
        expect(cWide.position.maxScrollExtent, greaterThan(100.0));
        cWide.jumpTo(cWide.position.maxScrollExtent * 0.6);
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 25));
        }
        expect(cWide.offset, greaterThan(60.0));

        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 1200,
                  height: 560,
                  child: PopularCarouselRegion(rows: fourItemRows),
                ),
              ),
            ),
          ),
          duration: const Duration(milliseconds: 16),
        );
        for (var i = 0; i < 36; i++) {
          await t.pump(const Duration(milliseconds: 16));
        }

        expect(cWide.position.maxScrollExtent, closeTo(0.0, 0.5));
        expect(cWide.offset, closeTo(0.0, 0.5));
        expect(find.text('番剧 11'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  });
}

Future<void> _pumpRegion(
  WidgetTester t,
  List<List<BangumiItem>> rows, {
  required Size size,
  bool disableAnimations = false,
}) async {
  await t.pumpWidget(
    MaterialApp(
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(disableAnimations: disableAnimations),
        child: child!,
      ),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: PopularCarouselRegion(rows: rows),
          ),
        ),
      ),
    ),
  );
}

BangumiItem _item(int id) => BangumiItem(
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
  ratingScore: 8.6,
  votes: 0,
  votesCount: const <int>[],
  info: '',
);
