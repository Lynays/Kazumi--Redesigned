import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/card/bangumi_card.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/bangumi/bangumi_tag.dart';
import 'package:kazumi/modules/search/search_history_module.dart';
import 'package:kazumi/pages/menu/cinema_search_bar.dart';
import 'package:kazumi/pages/menu/cinema_top_bar.dart';
import 'package:kazumi/pages/menu/menu.dart';
import 'package:kazumi/pages/popular/category_controller.dart';
import 'package:kazumi/pages/popular/category_detail_view.dart';
import 'package:kazumi/pages/popular/category_overview_view.dart';
import 'package:kazumi/pages/popular/popular_controller.dart';
import 'package:kazumi/pages/popular/popular_dashboard.dart';
import 'package:kazumi/pages/popular/popular_page.dart';
import 'package:kazumi/repositories/search_history_repository.dart';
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
    tempDir = await Directory.systemTemp.createTemp('kazumi_cat_rebuild_');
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

  testWidgets(
    'starting category detail pagination does not rebuild top bar, search bar, detail view, or existing grid cards, and preserves append/retry/nav transitions',
    (t) async {
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      Completer<CategoryPageResult>? pendingGate;
      final popularController = _FakePopularController();
      final categoryController = CategoryController(
        mirrorEnabledProvider: () => true,
        pageFetcher: ({
          required tag,
          required limit,
          required offset,
          required useMirror,
        }) {
          if (offset == 0) {
            return Future<CategoryPageResult>.value(
              CategoryPageResult(
                items: List.generate(24, (i) => _item(i + 1)),
                rawCount: 24,
                failed: false,
              ),
            );
          }
          pendingGate = Completer<CategoryPageResult>();
          return pendingGate!.future;
        },
      );
      addTearDown(() {
        if (pendingGate != null && !pendingGate!.isCompleted) {
          pendingGate!.complete(
            const CategoryPageResult(
              items: <BangumiItem>[],
              rawCount: 0,
              failed: true,
            ),
          );
        }
        categoryController.dispose();
      });

      final historyRepo = _FakeSearchHistoryRepository();
      final module = createModule(
        register: (c) {
          c
            ..addSingleton<PopularController>(() => popularController)
            ..addSingleton<CategoryController>(() => categoryController)
            ..addSingleton<ISearchHistoryRepository>(() => historyRepo)
            ..route(
              '/tab',
              child: (_, state) => ScaffoldMenu(
                location: state.uri.path,
                popularController: popularController,
                categoryController: categoryController,
                historyRepository: historyRepo,
              ),
              children: (sub) {
                sub.route(
                  '/popular/',
                  transition: TransitionType.none,
                  child: (_, _) => PopularPage(
                    controller: popularController,
                    categoryController: categoryController,
                  ),
                );
              },
            );
        },
      );

      await t.pumpWidget(
        ModularApp(
          key: UniqueKey(),
          module: module,
          initialRoute: '/tab/popular/',
          child: Builder(
            builder: (ctx) => MaterialApp.router(
              theme: ThemeData(
                brightness: Brightness.dark,
                colorSchemeSeed: Colors.green,
                useMaterial3: true,
              ),
              routerConfig: ModularApp.routerConfigOf(ctx),
            ),
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));

      // Verify Home -> Category Overview -> Category Detail -> Back navigation.
      expect(find.byType(PopularDashboard), findsOneWidget);
      expect(
        find.byKey(const ValueKey('top-nav-indicator-首页-true')),
        findsOneWidget,
      );

      await t.tap(find.text('分类'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byType(CategoryOverviewView), findsOneWidget);
      expect(
        find.byKey(const ValueKey('top-nav-indicator-分类-true')),
        findsOneWidget,
      );

      categoryController.openCategoryDetail('日常');
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      await t.pump(const Duration(milliseconds: 50));

      expect(find.byType(CategoryDetailView), findsOneWidget);
      expect(find.text('分类 · 日常'), findsOneWidget);
      expect(find.text('全部类别'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('top-nav-indicator-分类 · 日常-true')),
        findsOneWidget,
      );
      expect(categoryController.feedFor('日常').items.length, 24);
      expect(categoryController.feedFor('日常').isLoading, isFalse);

      // Trigger page 2 loading without returning data and count rebuilds.
      var topBarRebuilds = 0;
      var searchBarRebuilds = 0;
      var detailViewRebuilds = 0;
      var bangumiCardRebuilds = 0;

      final prevHook = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
        final w = e.widget;
        if (w is CinemaTopBar) topBarRebuilds++;
        if (w is CinemaSearchBar) searchBarRebuilds++;
        if (w is CategoryDetailView) detailViewRebuilds++;
        if (w is BangumiCardV) bangumiCardRebuilds++;
      };
      try {
        unawaited(categoryController.loadMoreDetail('日常'));
        await t.pump();
      } finally {
        debugOnRebuildDirtyWidget = prevHook;
      }

      expect(topBarRebuilds, 0);
      expect(searchBarRebuilds, 0);
      expect(detailViewRebuilds, 0);
      expect(bangumiCardRebuilds, 0);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      // Scroll slightly, then release page 2 -> new cards appear and scroll offset holds.
      final detailScroll = t
          .widget<CustomScrollView>(
            find.byKey(const ValueKey('category-detail-scroll-日常')),
          )
          .controller!;
      detailScroll.jumpTo(120.0);
      await t.pump();
      final offsetBeforeAppend = detailScroll.offset;

      pendingGate!.complete(
        CategoryPageResult(
          items: List.generate(24, (i) => _item(25 + i)),
          rawCount: 24,
          failed: false,
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));

      expect(categoryController.feedFor('日常').items.length, 48);
      expect(detailScroll.offset, offsetBeforeAppend);
      final firstCard = t.widget<BangumiCardV>(find.byType(BangumiCardV).first);
      expect(firstCard.bangumiItem.id, 11);

      // Trigger page 3 and fail -> footer retry button appears and recovers.
      unawaited(categoryController.loadMoreDetail('日常'));
      await t.pump();
      pendingGate!.complete(
        const CategoryPageResult(
          items: <BangumiItem>[],
          rawCount: 0,
          failed: true,
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));

      detailScroll.jumpTo(detailScroll.position.maxScrollExtent);
      await t.pump();
      expect(find.text('加载更多失败 · 点击重试'), findsOneWidget);

      await t.tap(find.text('加载更多失败 · 点击重试'));
      await t.pump();
      pendingGate!.complete(
        CategoryPageResult(
          items: List.generate(10, (i) => _item(49 + i)),
          rawCount: 10,
          failed: false,
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(categoryController.feedFor('日常').items.length, 58);
      detailScroll.jumpTo(detailScroll.position.maxScrollExtent);
      await t.pump();
      expect(find.text('已加载全部 58 部番剧'), findsOneWidget);

      // Return via top bar back button -> overview, then tap home -> home.
      await t.tap(find.text('全部类别'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byType(CategoryOverviewView), findsOneWidget);
      expect(find.text('全部类别'), findsNothing);
      expect(
        find.byKey(const ValueKey('top-nav-indicator-分类-true')),
        findsOneWidget,
      );

      await t.tap(find.text('首页'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byType(PopularDashboard), findsOneWidget);
      expect(
        find.byKey(const ValueKey('top-nav-indicator-首页-true')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );
}

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);
  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _FakePopularController extends PopularController {
  @override
  Future<BangumiSearchPage?> fetchTrendPage({
    required bool useMirror,
    required int limit,
    required int offset,
  }) async {
    final items = List.generate(limit, (i) => _item(offset + i + 1));
    return BangumiSearchPage(items: items, rawCount: items.length);
  }

  @override
  Future<List<BangumiItem>> fetchTagPage({
    required bool useMirror,
    required String tag,
    required int offset,
  }) async => List.generate(24, (i) => _item(1000 + offset + i + 1));
}

class _FakeSearchHistoryRepository implements ISearchHistoryRepository {
  @override
  List<SearchHistory> getAllHistories() => const <SearchHistory>[];

  @override
  Future<void> clearAllHistories() async {}

  @override
  Future<void> deleteDuplicates(String keyword) async {}

  @override
  Future<void> deleteHistory(SearchHistory history) async {}

  @override
  Future<void> deleteOldest() async {}

  @override
  bool isHistoryFull(int maxCount) => false;

  @override
  Future<bool> saveHistory(String keyword) async => true;
}

BangumiItem _item(int id) => BangumiItem(
  id: id,
  type: 2,
  name: 'Anime $id',
  nameCn: '番剧 $id',
  summary: '测试简介 $id',
  airDate: '2026-01-01',
  airWeekday: 1,
  rank: id,
  images: const <String, String>{},
  tags: const <BangumiTag>[],
  alias: const <String>[],
  ratingScore: 8.8,
  votes: 100,
  votesCount: const <int>[1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
  info: '',
);
