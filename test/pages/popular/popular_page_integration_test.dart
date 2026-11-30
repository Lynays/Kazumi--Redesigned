import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/widget/bangumi_mirror_error_widget.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/bangumi/bangumi_tag.dart';
import 'package:kazumi/pages/popular/popular_controller.dart';
import 'package:kazumi/pages/popular/popular_dashboard.dart';
import 'package:kazumi/pages/popular/popular_page.dart';
import 'package:kazumi/request/apis/bangumi_api.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:logger/logger.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

void main() {
  late Directory tempDir;
  late PathProviderPlatform originalPathProvider;
  late Level originalLogLevel;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    originalLogLevel = Logger.level;
    Logger.level = Level.off;
    tempDir = await Directory.systemTemp.createTemp(
      'kazumi_popular_page_test_',
    );
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(tempDir.path);
    Hive.init(tempDir.path);
    await GStorage.init();
  });

  tearDownAll(() async {
    Logger.level = originalLogLevel;
    await Hive.close();
    PathProviderPlatform.instance = originalPathProvider;
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('PopularPage PR-10 integration', () {
    testWidgets(
      'bounds trend prefetch to 70 unique items, 5 pages max, blocks duplicate in-flight calls, and ref-counts views',
      (t) async {
        final gate = Completer<void>();
        final controller = _FakePopularController(
          onTrendPage: (offset) async {
            if (offset == 0) {
              await gate.future;
            }
            return _page(List.generate(24, (i) => _item(offset + i + 1)));
          },
        );
        controller.attachTrendView();

        final first = controller.queryBangumiByTrend();
        final duplicate = controller.queryBangumiByTrend();
        gate.complete();
        await Future.wait([first, duplicate]);

        expect(controller.trendOffsets, [0, 24, 48]);
        expect(controller.trendList.length, 70);
        expect(controller.trendList.map((e) => e.id).toSet().length, 70);
        expect(controller.isLoadingMore, isFalse);
        expect(controller.isTimeOut, isFalse);

        var cappedBatch = 0;
        final cappedController = _FakePopularController(
          onTrendPage: (_) async {
            final start = cappedBatch * 10;
            cappedBatch++;
            return _page(
              List.generate(24, (i) => _item(start + (i % 10) + 1)),
            );
          },
        );
        cappedController.attachTrendView();
        await cappedController.queryBangumiByTrend();

        expect(cappedController.trendOffsets.length, 5);
        expect(cappedController.trendList.length, 50);

        cappedController.attachTrendView();
        cappedController.detachTrendView();
        await cappedController.queryBangumiByTrend();
        expect(cappedController.trendOffsets.length, 5);

        cappedController.detachTrendView();
        cappedController.detachTrendView();
        await cappedController.queryBangumiByTrend();
        cappedController.attachTrendView();
        await cappedController.queryBangumiByTrend(type: 'init');
        expect(cappedController.trendOffsets.length, 10);
      },
    );

    testWidgets(
      'switches between PopularDashboard and tag SliverGrid and disables trend scroll pagination',
      (t) async {
        final controller = _FakePopularController(
          onTrendPage: (offset) async =>
              _page(List.generate(24, (i) => _item(offset + i + 1))),
          onTagPage: (_, offset) async =>
              List.generate(24, (i) => _item(1000 + offset + i + 1)),
        );

        await _pumpPopularPage(t, controller, size: const Size(1280, 420));

        expect(find.byType(PopularDashboard), findsOneWidget);
        expect(find.byType(SliverAppBar), findsNothing);
        expect(find.byType(SliverGrid), findsNothing);
        expect(find.byType(FloatingActionButton), findsNothing);
        expect(controller.trendList.length, 70);

        final trendCallsBeforeScroll = controller.trendOffsets.length;
        await t.drag(find.byType(CustomScrollView), const Offset(0, -300));
        await t.pump();
        expect(controller.trendOffsets.length, trendCallsBeforeScroll);

        // External shell switches to a category tag.
        controller.setCurrentTag('日常');
        await controller.queryBangumiByTag(type: 'init');
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));

        expect(controller.currentTag, '日常');
        expect(find.byType(PopularDashboard), findsNothing);
        expect(find.byType(SliverGrid), findsOneWidget);
        expect(find.byType(FloatingActionButton), findsOneWidget);
        expect(controller.tagOffsets.length, 1);

        await t.drag(find.byType(CustomScrollView), const Offset(0, -700));
        await t.pump();
        await t.drag(find.byType(CustomScrollView), const Offset(0, -700));
        await t.pump();
        expect(controller.tagOffsets.length, 2);
        expect(controller.scrollOffset, greaterThan(0.0));

        // External shell returns to Home: MobX reaction must reset scrollOffset to 0.
        controller.setCurrentTag('');
        controller.clearBangumiList();
        await controller.queryBangumiByTrend(
          type: controller.trendList.isEmpty ? 'init' : 'add',
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));

        expect(controller.currentTag, isEmpty);
        expect(controller.scrollOffset, 0.0);
        expect(find.byType(PopularDashboard), findsOneWidget);
        expect(find.byType(SliverGrid), findsNothing);
        expect(find.byType(FloatingActionButton), findsNothing);
        expect(controller.bangumiList, isEmpty);
        expect(controller.trendOffsets.length, trendCallsBeforeScroll);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'retries trend load cleanly after initial timeout when switching tags and returning',
      (t) async {
        var shouldFailTrend = true;
        final controller = _FakePopularController(
          onTrendPage: (offset) async {
            if (shouldFailTrend) return null;
            return _page(List.generate(24, (i) => _item(offset + i + 1)));
          },
          onTagPage: (_, offset) async =>
              List.generate(24, (i) => _item(2000 + offset + i + 1)),
        );

        await _pumpPopularPage(t, controller, size: const Size(1280, 640));

        expect(controller.isTimeOut, isTrue);
        expect(find.byType(BangumiMirrorErrorWidget), findsOneWidget);

        shouldFailTrend = false;
        controller.setCurrentTag('日常');
        await controller.queryBangumiByTag(type: 'init');
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(controller.currentTag, '日常');

        controller.setCurrentTag('');
        controller.clearBangumiList();
        await controller.queryBangumiByTrend(
          type: controller.trendList.isEmpty ? 'init' : 'add',
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));

        expect(controller.currentTag, isEmpty);
        expect(controller.isTimeOut, isFalse);
        expect(controller.trendList, isNotEmpty);
        expect(find.byType(PopularDashboard), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'retries failed trend page at the same offset after partial success, recovers after consecutive failures, and terminates on genuine empty/short pages',
      (t) async {
        var failSecondPage = true;
        final controller = _FakePopularController(
          onTrendPage: (offset) async {
            if (failSecondPage && offset == 24) {
              return null;
            }
            return _page(List.generate(24, (i) => _item(offset + i + 1)));
          },
        );
        controller.attachTrendView();

        await controller.ensureTrendLoaded();
        expect(controller.trendOffsets, [0, 24]);
        expect(controller.trendList.length, 24);
        expect(controller.isTimeOut, isFalse);

        // Four additional consecutive failures at offset 24 must not exhaust
        // the 5-page success budget.
        for (var i = 0; i < 4; i++) {
          await controller.ensureTrendLoaded();
        }
        expect(controller.trendOffsets, [0, 24, 24, 24, 24, 24]);
        expect(controller.trendList.length, 24);
        expect(controller.isTimeOut, isFalse);

        failSecondPage = false;
        await controller.ensureTrendLoaded();
        expect(controller.trendOffsets, [0, 24, 24, 24, 24, 24, 24, 48]);
        expect(controller.trendList.length, 70);
        expect(controller.trendList.map((e) => e.id).toSet().length, 70);
        expect(controller.isTimeOut, isFalse);

        // Genuine empty page at offset 24 marks exhausted and stops further calls.
        final emptySecondController = _FakePopularController(
          onTrendPage: (offset) async => offset == 0
              ? _page(List.generate(24, (i) => _item(i + 1)))
              : const BangumiSearchPage(items: <BangumiItem>[], rawCount: 0),
        );
        emptySecondController.attachTrendView();
        await emptySecondController.ensureTrendLoaded();
        await emptySecondController.ensureTrendLoaded();
        expect(emptySecondController.trendOffsets, [0, 24]);
        expect(emptySecondController.trendList.length, 24);
        expect(emptySecondController.isTimeOut, isFalse);

        // Genuine empty first page marks exhausted so ensureTrendLoaded stops.
        final emptyFirstController = _FakePopularController(
          onTrendPage: (_) async =>
              const BangumiSearchPage(items: <BangumiItem>[], rawCount: 0),
        );
        emptyFirstController.attachTrendView();
        await emptyFirstController.ensureTrendLoaded();
        await emptyFirstController.ensureTrendLoaded();
        expect(emptyFirstController.trendOffsets, [0]);
        expect(emptyFirstController.trendList, isEmpty);

        // Short final page marks exhausted and stops further calls.
        final shortController = _FakePopularController(
          onTrendPage: (offset) async => _page(
            List.generate(
              offset == 0 ? 24 : 12,
              (i) => _item(offset + i + 1),
            ),
          ),
        );
        shortController.attachTrendView();

        await shortController.ensureTrendLoaded();
        await shortController.ensureTrendLoaded();
        expect(shortController.trendOffsets, [0, 24]);
        expect(shortController.trendList.length, 36);
      },
    );

    testWidgets(
      'resets trend pagination cleanly on Official <-> Mirror switch and discards stale in-flight source responses',
      (t) async {
        var useMirror = false;
        var failOfficialSecond = true;
        final requests = <(bool, int)>[];

        final controller = _FakePopularController(
          useMirrorProvider: () => useMirror,
          onTrendRequest: (mirror, offset) async {
            requests.add((mirror, offset));
            if (!mirror && offset == 24 && failOfficialSecond) {
              failOfficialSecond = false;
              return null;
            }
            final base = mirror ? 10000 : 0;
            return _page(List.generate(24, (i) => _item(base + offset + i + 1)));
          },
        );
        controller.attachTrendView();

        // Official page 0 succeeds, page 24 fails.
        await controller.ensureTrendLoaded();
        expect(requests, [(false, 0), (false, 24)]);
        expect(controller.trendList.length, 24);
        expect(controller.trendList.first.id, 1);

        // Switch source to Mirror -> must reset and start from Mirror offset 0.
        useMirror = true;
        await controller.ensureTrendLoaded();
        expect(requests, [
          (false, 0),
          (false, 24),
          (true, 0),
          (true, 24),
          (true, 48),
        ]);
        expect(controller.trendList.length, 70);
        expect(controller.trendList.every((item) => item.id > 10000), isTrue);
        expect(controller.trendList.first.id, 10001);

        // Stale in-flight Official response must be discarded after switching to Mirror.
        var raceMirror = false;
        final officialGate = Completer<BangumiSearchPage?>();
        final raceController = _FakePopularController(
          useMirrorProvider: () => raceMirror,
          onTrendRequest: (mirror, offset) async {
            if (!mirror) {
              return officialGate.future;
            }
            return _page(
              List.generate(24, (i) => _item(20000 + offset + i + 1)),
            );
          },
        );
        raceController.attachTrendView();

        final staleFuture = raceController.ensureTrendLoaded();
        raceMirror = true;
        await raceController.ensureTrendLoaded();
        officialGate.complete(
          _page(List.generate(24, (i) => _item(i + 1))),
        );
        await staleFuture;

        expect(raceController.trendList.length, 70);
        expect(
          raceController.trendList.every((item) => item.id > 20000),
          isTrue,
        );
        expect(raceController.isLoadingMore, isFalse);
        expect(raceController.isTimeOut, isFalse);
      },
    );

    testWidgets(
      'restarts from the new source offset 0 when the source switches while an old request is in flight',
      (t) async {
        var useMirror = false;
        final officialGate = Completer<BangumiSearchPage?>();
        final requests = <(bool, int)>[];
        final controller = _FakePopularController(
          useMirrorProvider: () => useMirror,
          onTrendRequest: (mirror, offset) async {
            requests.add((mirror, offset));
            if (!mirror && offset == 24) return officialGate.future;
            final base = mirror ? 10000 : 0;
            return _page(List.generate(24, (i) => _item(base + offset + i + 1)));
          },
        );
        controller.attachTrendView();

        final first = controller.ensureTrendLoaded();
        await t.pump();
        expect(requests, [(false, 0), (false, 24)]);
        expect(controller.trendList.length, 24);

        // Source changes with no explicit trigger; old request then returns.
        useMirror = true;
        officialGate.complete(_page(List.generate(24, (i) => _item(24 + i + 1))));
        await first;
        await t.pump();
        await t.pump();

        expect(requests.where((r) => r.$1).first, (true, 0));
        expect(controller.trendList, isNotEmpty);
        expect(controller.trendList.every((e) => e.id > 10000), isTrue);
        expect(controller.isLoadingMore, isFalse);
      },
    );

    testWidgets(
      'distinguishes successful empty home, initial failure, and partial-failure dashboard states in PopularPage',
      (t) async {
        // 1. Successful empty response -> GeneralEmptyState (NOT network error) and stops prefetch.
        var returnDataOnRefresh = false;
        final emptyController = _FakePopularController(
          onTrendPage: (offset) async {
            if (!returnDataOnRefresh) {
              return const BangumiSearchPage(
                items: <BangumiItem>[],
                rawCount: 0,
              );
            }
            return _page(List.generate(24, (i) => _item(offset + i + 1)));
          },
        );
        await _pumpPopularPage(t, emptyController, size: const Size(1280, 640));

        expect(emptyController.isTimeOut, isFalse);
        expect(emptyController.isTrendEmpty, isTrue);
        expect(find.byType(GeneralEmptyState), findsOneWidget);
        expect(find.text('暂无热门推荐'), findsOneWidget);
        expect(find.byType(BangumiMirrorErrorWidget), findsNothing);
        expect(emptyController.trendOffsets, [0]);

        await emptyController.ensureTrendLoaded();
        expect(emptyController.trendOffsets, [0]);

        // Explicit refresh recovers when data is available.
        returnDataOnRefresh = true;
        await t.tap(find.text('刷新'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(emptyController.isTrendEmpty, isFalse);
        expect(emptyController.trendList.length, 70);
        expect(find.byType(PopularDashboard), findsOneWidget);

        // 2. Initial network failure -> BangumiMirrorErrorWidget.
        final failedController = _FakePopularController(
          onTrendPage: (_) async => null,
        );
        await _pumpPopularPage(t, failedController, size: const Size(1280, 640));
        expect(failedController.isTimeOut, isTrue);
        expect(failedController.isTrendEmpty, isFalse);
        expect(find.byType(BangumiMirrorErrorWidget), findsOneWidget);
        expect(find.byType(GeneralEmptyState), findsNothing);

        // 3. Partial success + continuation failure -> keeps PopularDashboard with 24 items.
        final partialController = _FakePopularController(
          onTrendPage: (offset) async => offset == 0
              ? _page(List.generate(24, (i) => _item(i + 1)))
              : null,
        );
        await _pumpPopularPage(t, partialController, size: const Size(1280, 640));
        expect(partialController.isTimeOut, isFalse);
        expect(partialController.isTrendEmpty, isFalse);
        expect(partialController.trendList.length, 24);
        expect(find.byType(PopularDashboard), findsOneWidget);
        expect(find.byType(BangumiMirrorErrorWidget), findsNothing);
        expect(find.byType(GeneralEmptyState), findsNothing);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'preserves consumed raw offset when page 0 had zero displayable items and page 24 fails then recovers',
      (t) async {
        var failSecondOnce = true;
        final controller = _FakePopularController(
          onTrendPage: (offset) async {
            if (offset == 0) {
              return const BangumiSearchPage(
                items: <BangumiItem>[],
                rawCount: 24,
              );
            }
            if (offset == 24 && failSecondOnce) {
              failSecondOnce = false;
              return null;
            }
            return _page(List.generate(24, (i) => _item(offset + i + 1)));
          },
        );

        await _pumpPopularPage(t, controller, size: const Size(1280, 640));
        expect(controller.trendOffsets, [0, 24]);
        expect(controller.trendList, isEmpty);
        expect(controller.isTimeOut, isTrue);
        expect(find.byType(BangumiMirrorErrorWidget), findsOneWidget);

        // Resuming via ensureTrendLoaded must continue directly at offset 24,
        // without re-requesting the already-consumed offset 0.
        await controller.ensureTrendLoaded();
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(controller.trendOffsets, [0, 24, 24, 48, 72]);
        expect(controller.trendList.length, 70);
        expect(controller.trendList.first.id, 25);
        expect(controller.isTimeOut, isFalse);
        expect(find.byType(PopularDashboard), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  });
}

Future<void> _pumpPopularPage(
  WidgetTester t,
  PopularController controller, {
  required Size size,
}) async {
  t.view.physicalSize = const Size(1440, 900);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);

  await t.pumpWidget(
    MaterialApp(
      home: Center(
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: PopularPage(controller: controller),
        ),
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

class _FakePopularController extends PopularController {
  _FakePopularController({
    Future<BangumiSearchPage?> Function(int offset)? onTrendPage,
    Future<BangumiSearchPage?> Function(bool useMirror, int offset)?
    onTrendRequest,
    bool Function()? useMirrorProvider,
    Future<List<BangumiItem>> Function(String tag, int offset)? onTagPage,
  }) : _onTrendPage = onTrendPage,
       _onTrendRequest = onTrendRequest,
       _useMirrorProvider = useMirrorProvider,
       _onTagPage = onTagPage;

  final Future<BangumiSearchPage?> Function(int offset)? _onTrendPage;
  final Future<BangumiSearchPage?> Function(bool useMirror, int offset)?
  _onTrendRequest;
  final bool Function()? _useMirrorProvider;
  final Future<List<BangumiItem>> Function(String tag, int offset)? _onTagPage;
  final List<int> trendOffsets = <int>[];
  final List<int> tagOffsets = <int>[];

  @override
  bool get useMirrorTrend => _useMirrorProvider?.call() ?? super.useMirrorTrend;

  @override
  Future<BangumiSearchPage?> fetchTrendPage({
    required bool useMirror,
    required int limit,
    required int offset,
  }) {
    trendOffsets.add(offset);
    if (_onTrendRequest != null) {
      return _onTrendRequest(useMirror, offset);
    }
    return _onTrendPage!(offset);
  }

  @override
  Future<List<BangumiItem>> fetchTagPage({
    required bool useMirror,
    required String tag,
    required int offset,
  }) {
    tagOffsets.add(offset);
    return _onTagPage?.call(tag, offset) ??
        Future<List<BangumiItem>>.value(const <BangumiItem>[]);
  }
}

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);
  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

BangumiSearchPage _page(List<BangumiItem> items) =>
    BangumiSearchPage(items: items, rawCount: items.length);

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
  ratingScore: 8.5,
  votes: 0,
  votesCount: const <int>[],
  info: '',
);
