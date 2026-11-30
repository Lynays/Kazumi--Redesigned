import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/appbar/sys_app_bar.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/bangumi/bangumi_tag.dart';
import 'package:kazumi/modules/search/search_history_module.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/pages/menu/cinema_backdrop.dart';
import 'package:kazumi/pages/menu/cinema_navigation_bars.dart';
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
import 'package:kazumi/services/platform/desktop_window_config.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/device.dart';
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
    tempDir = await Directory.systemTemp.createTemp('kazumi_cinema_shell_');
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

  group('Cinema Shell Integration (CS-05)', () {
    testWidgets(
      'landscape dark shell supports 3-tab toggle-to-home, category overview/detail navigation, search params, history, and close deduplication',
      (t) async {
        final popularController = _FakePopularController();
        final categoryController = _createFakeCategoryController();
        addTearDown(categoryController.dispose);
        final historyRepo = _FakeSearchHistoryRepository([
          SearchHistory('葬送的芙莉莲', 100),
        ]);
        Uri? lastSearchUri;
        var historyOpened = false;

        await _pumpCinemaShell(
          t,
          size: const Size(1280, 800),
          brightness: Brightness.dark,
          popularController: popularController,
          categoryController: categoryController,
          historyRepository: historyRepo,
          onSearchRoute: (uri) => lastSearchUri = uri,
          onHistoryRoute: () => historyOpened = true,
        );

        // Dark mode uses CinemaBackdrop with CustomPaint & transparent PopularPage.
        expect(find.byType(CinemaBackdrop), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(CinemaBackdrop),
            matching: find.byType(CustomPaint),
          ),
          findsWidgets,
        );
        expect(find.byType(CinemaSideRail), findsOneWidget);
        expect(find.byType(CinemaBottomBar), findsNothing);
        expect(find.byType(CinemaTopBar), findsOneWidget);
        expect(find.byType(PopularDashboard), findsOneWidget);
        expect(find.text('立即观看'), findsOneWidget);

        // On Home: none of the 3 side rail buttons are highlighted.
        expect(find.byIcon(Icons.calendar_today_outlined), findsOneWidget);
        expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
        expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
        expect(
          find.byKey(const ValueKey('top-nav-indicator-首页-true')),
          findsOneWidget,
        );

        // Tap timeline -> enters timeline, highlights timeline, persists top bar,
        // and suppresses duplicate CloseButton inside nested SysAppBar.
        await t.tap(find.byTooltip('时间表'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(find.text('stub-timeline'), findsOneWidget);
        expect(find.byIcon(Icons.calendar_today_rounded), findsOneWidget);
        expect(find.byType(CinemaSearchBar), findsOneWidget);
        expect(
          find.byKey(const ValueKey('top-nav-indicator-首页-false')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(SysAppBar),
            matching: find.byType(CloseButton),
          ),
          findsNothing,
        );

        // Tap timeline again -> toggles back to Home.
        await t.tap(find.byTooltip('时间表'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(find.byType(PopularDashboard), findsOneWidget);
        expect(find.byIcon(Icons.calendar_today_outlined), findsOneWidget);

        // Switch settings -> collect -> tap collect again to return Home.
        await t.tap(find.byTooltip('设置'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(find.text('stub-my'), findsOneWidget);
        await t.tap(find.byTooltip('喜欢'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(find.text('stub-collect'), findsOneWidget);
        await t.tap(find.byTooltip('喜欢'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(find.byType(PopularDashboard), findsOneWidget);

        // Tap '分类' in top bar: no dropdown menu, enters CategoryOverviewView directly.
        await t.tap(find.text('分类'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(find.text('热门番组'), findsNothing);
        expect(find.byType(CategoryOverviewView), findsOneWidget);
        expect(
          find.byKey(const ValueKey('top-nav-indicator-分类-true')),
          findsOneWidget,
        );

        // Scroll overview down slightly, then tap '日常' label -> enters CategoryDetailView.
        await t.drag(
          find.byKey(const ValueKey('category-overview-scroll')),
          const Offset(0, -120),
        );
        await t.pump();
        final savedOverviewOffset = categoryController.overviewScrollOffset;
        expect(savedOverviewOffset, greaterThan(0));

        await t.drag(
          find.byKey(const ValueKey('category-overview-scroll')),
          const Offset(0, 120),
        );
        await t.pump();

        await t.tap(find.text('日常').first);
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));

        expect(categoryController.mode, PopularBrowseMode.categoryDetail);
        expect(categoryController.activeTag, '日常');
        expect(find.byType(CategoryDetailView), findsOneWidget);
        expect(find.text('分类 · 日常'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(CinemaTopBar),
            matching: find.text('全部类别'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('top-nav-indicator-分类 · 日常-true')),
          findsOneWidget,
        );
        expect(find.byType(SliverGrid), findsOneWidget);

        // Tap top bar '全部类别' back button -> returns to CategoryOverviewView.
        await t.tap(find.text('全部类别'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(categoryController.mode, PopularBrowseMode.categoryOverview);
        expect(find.byType(CategoryOverviewView), findsOneWidget);
        expect(find.text('全部类别'), findsNothing);

        // Navigate to Settings tab, then tap '首页' in top bar -> returns directly
        // to PopularDashboard.
        await t.tap(find.byTooltip('设置'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(find.text('stub-my'), findsOneWidget);

        await t.tap(find.text('首页'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(categoryController.mode, PopularBrowseMode.home);
        expect(find.byType(PopularDashboard), findsOneWidget);
        expect(
          find.byKey(const ValueKey('top-nav-indicator-首页-true')),
          findsOneWidget,
        );

        // From a non-home tab, tapping '分类' jumps directly to CategoryOverviewView.
        await t.tap(find.byTooltip('设置'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(find.text('stub-my'), findsOneWidget);

        await t.tap(find.text('分类'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(categoryController.mode, PopularBrowseMode.categoryOverview);
        expect(find.byType(CategoryOverviewView), findsOneWidget);

        await t.tap(find.text('首页'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(categoryController.mode, PopularBrowseMode.home);
        expect(find.byType(PopularDashboard), findsOneWidget);

        // Open top search bar -> secondary filter -> apply query + hideWatched.
        await t.tap(find.byType(TextField));
        await t.pump();
        await t.pump(const Duration(milliseconds: 200));
        await t.tap(find.text('按条件查找'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 200));
        await t.tap(find.text('题材标签'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        await t.tap(find.widgetWithText(FilterChip, '奇幻'));
        await t.pump();
        await t.dragUntilVisible(
          find.text('收藏状态'),
          find.descendant(
            of: find.byKey(const ValueKey('cinema-search-secondary-panel')),
            matching: find.byType(ListView),
          ),
          const Offset(0, -180),
        );
        await t.tap(find.text('收藏状态'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        await t.ensureVisible(find.text('隐藏看过的番剧'));
        await t.pump();
        await t.tap(find.text('隐藏看过的番剧'));
        await t.pump();
        await t.tap(find.text('查看结果'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));

        expect(lastSearchUri, isNotNull);
        expect(lastSearchUri!.path, '/search/');
        expect(lastSearchUri!.queryParameters['query'], 'tag:奇幻');
        expect(lastSearchUri!.queryParameters['hideWatched'], '1');
        expect(lastSearchUri!.queryParameters['hideAbandoned'], isNull);
        expect(lastSearchUri!.queryParameters['submit'], '1');

        // Pop search route back to shell, then open history from top-left rail button.
        await t.tap(find.byTooltip('Back'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));

        await t.tap(find.byTooltip('历史记录'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(historyOpened, isTrue);

        // Independent pushed root route (history) keeps SysAppBar's CloseButton
        // when running in borderless desktop mode.
        if (isDesktop() && !DesktopWindowConfig.showWindowButton) {
          expect(
            find.descendant(
              of: find.byType(SysAppBar),
              matching: find.byType(CloseButton),
            ),
            findsOneWidget,
          );
        }
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'portrait light shell uses CinemaBottomBar, top-left history button, and light theme palette',
      (t) async {
        final popularController = _FakePopularController();
        final categoryController = _createFakeCategoryController();
        addTearDown(categoryController.dispose);
        final historyRepo = _FakeSearchHistoryRepository(const []);
        var historyOpened = false;

        await _pumpCinemaShell(
          t,
          size: const Size(390, 844),
          brightness: Brightness.light,
          popularController: popularController,
          categoryController: categoryController,
          historyRepository: historyRepo,
          onHistoryRoute: () => historyOpened = true,
        );

        expect(find.byType(CinemaSideRail), findsNothing);
        expect(find.byType(CinemaBottomBar), findsOneWidget);
        expect(find.byType(CinemaTopBar), findsOneWidget);
        expect(find.byTooltip('历史记录'), findsOneWidget);
        expect(find.byType(PopularDashboard), findsOneWidget);

        // Toggle collect -> tap collect again -> back to Home.
        await t.tap(find.text('喜欢'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(find.text('stub-collect'), findsOneWidget);

        await t.tap(find.text('喜欢'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(find.byType(PopularDashboard), findsOneWidget);

        // Top-left history button opens history route.
        await t.tap(find.byTooltip('历史记录'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(historyOpened, isTrue);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'starting on non-home tab, opening category, then pressing back loads home trends',
      (t) async {
        final popularController = _FakePopularController();
        final categoryController = _createFakeCategoryController();
        addTearDown(categoryController.dispose);
        final historyRepo = _FakeSearchHistoryRepository(const []);

        await _pumpCinemaShell(
          t,
          size: const Size(1280, 800),
          brightness: Brightness.dark,
          popularController: popularController,
          categoryController: categoryController,
          historyRepository: historyRepo,
          initialRoute: '/tab/timeline/',
        );

        expect(find.text('stub-timeline'), findsOneWidget);
        expect(popularController.trendList, isEmpty);

        // Tap top-bar '分类' from non-home startup tab -> mounts PopularPage directly
        // in categoryOverview mode without fetching home trends yet.
        await t.tap(find.text('分类'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(categoryController.mode, PopularBrowseMode.categoryOverview);
        expect(find.byType(CategoryOverviewView), findsOneWidget);
        expect(popularController.trendList, isEmpty);

        // System back steps back to Home -> must automatically fetch trends.
        expect(categoryController.handleBack(), isTrue);
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(categoryController.mode, PopularBrowseMode.home);
        expect(find.byType(PopularDashboard), findsOneWidget);
        expect(popularController.trendList, isNotEmpty);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'reloads home trends from the new source after returning from a covering page where the source was switched',
      (t) async {
        var useMirror = false;
        final popularController = _FakePopularController(
          mirrorProvider: () => useMirror,
        );
        final categoryController = _createFakeCategoryController();
        addTearDown(categoryController.dispose);

        await _pumpCinemaShell(
          t,
          size: const Size(1280, 800),
          brightness: Brightness.dark,
          popularController: popularController,
          categoryController: categoryController,
          historyRepository: _FakeSearchHistoryRepository(const []),
        );
        expect(popularController.trendList.first.id, 1);
        expect(popularController.trendList.length, 70);

        // Cover the shell, switch source while covered, then return.
        await t.tap(find.byTooltip('历史记录'));
        await _settle(t);
        useMirror = true;
        await t.binding.handlePopRoute();
        await _settle(t);
        await _settle(t);

        expect(popularController.trendSources.last, isTrue);
        expect(popularController.trendList, isNotEmpty);
        expect(
          popularController.trendList.every((e) => e.id > 10000),
          isTrue,
        );
        expect(find.byType(PopularDashboard), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'system back dismisses search overlay layers before routing on timeline, category detail, and home while preserving date picker priority',
      (t) async {
        final popularController = _FakePopularController();
        final categoryController = _createFakeCategoryController();
        addTearDown(categoryController.dispose);
        final historyRepo = _FakeSearchHistoryRepository([
          SearchHistory('葬送的芙莉莲', 100),
        ]);

        await _pumpCinemaShell(
          t,
          size: const Size(1280, 800),
          brightness: Brightness.dark,
          popularController: popularController,
          categoryController: categoryController,
          historyRepository: historyRepo,
        );

        final searchInput = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == '搜索番剧名称',
        );

        // 1. Timeline: two backs close secondary -> primary; third navigates to Home.
        await t.tap(find.byTooltip('时间表'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(find.text('stub-timeline'), findsOneWidget);

        await t.tap(searchInput);
        await _settle(t);
        await t.tap(find.text('按条件查找'));
        await _settle(t);
        expect(
          find.byKey(const ValueKey('cinema-search-secondary-panel')),
          findsOneWidget,
        );

        await t.binding.handlePopRoute();
        await _settle(t);
        expect(
          find.byKey(const ValueKey('cinema-search-secondary-panel')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('cinema-search-primary-panel')),
          findsOneWidget,
        );
        expect(find.text('stub-timeline'), findsOneWidget);
        expect(find.text('再按一次退出应用'), findsNothing);

        await t.binding.handlePopRoute();
        await _settle(t);
        expect(
          find.byKey(const ValueKey('cinema-search-primary-panel')),
          findsNothing,
        );
        expect(find.text('stub-timeline'), findsOneWidget);
        expect(find.text('再按一次退出应用'), findsNothing);

        await t.binding.handlePopRoute();
        await _settle(t);
        expect(find.byType(PopularDashboard), findsOneWidget);

        // 2. CategoryDetail: two backs close panels; third returns to CategoryOverview.
        await t.tap(find.text('分类'));
        await _settle(t);
        await t.tap(find.text('日常').first);
        await _settle(t);
        expect(categoryController.mode, PopularBrowseMode.categoryDetail);
        expect(categoryController.activeTag, '日常');

        await t.tap(searchInput);
        await _settle(t);
        await t.tap(find.text('按条件查找'));
        await _settle(t);

        await t.binding.handlePopRoute();
        await _settle(t);
        expect(
          find.byKey(const ValueKey('cinema-search-secondary-panel')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('cinema-search-primary-panel')),
          findsOneWidget,
        );
        expect(categoryController.mode, PopularBrowseMode.categoryDetail);
        expect(categoryController.activeTag, '日常');

        await t.binding.handlePopRoute();
        await _settle(t);
        expect(
          find.byKey(const ValueKey('cinema-search-primary-panel')),
          findsNothing,
        );
        expect(categoryController.mode, PopularBrowseMode.categoryDetail);
        expect(categoryController.activeTag, '日常');

        await t.binding.handlePopRoute();
        await _settle(t);
        expect(categoryController.mode, PopularBrowseMode.categoryOverview);
        expect(find.byType(CategoryOverviewView), findsOneWidget);

        // Step back to Home.
        await t.binding.handlePopRoute();
        await _settle(t);
        expect(find.byType(PopularDashboard), findsOneWidget);

        // 3. Home + DateRangePicker: back/Esc closes only modal route first;
        //    next two backs close secondary & primary without exit prompt;
        //    final back shows exit prompt toast.
        await t.tap(searchInput);
        await _settle(t);
        await t.tap(find.text('按条件查找'));
        await _settle(t);

        await t.tap(find.text('放送时间'));
        await _settle(t);
        await t.ensureVisible(find.text('自定义日期'));
        await _settle(t);
        await t.tap(find.text('自定义日期'));
        await _settle(t);
        expect(find.byType(DateRangePickerDialog), findsOneWidget);

        // System back dismisses only DateRangePickerDialog.
        await t.binding.handlePopRoute();
        await _settle(t);
        expect(find.byType(DateRangePickerDialog), findsNothing);
        expect(
          find.byKey(const ValueKey('cinema-search-secondary-panel')),
          findsOneWidget,
        );

        // Reopen date picker and verify Esc also dismisses only DateRangePickerDialog.
        await t.tap(find.text('自定义日期'));
        await _settle(t);
        expect(find.byType(DateRangePickerDialog), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await _settle(t);
        expect(find.byType(DateRangePickerDialog), findsNothing);
        expect(
          find.byKey(const ValueKey('cinema-search-secondary-panel')),
          findsOneWidget,
        );

        // First shell back closes secondary (no exit toast).
        await t.binding.handlePopRoute();
        await _settle(t);
        expect(
          find.byKey(const ValueKey('cinema-search-secondary-panel')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('cinema-search-primary-panel')),
          findsOneWidget,
        );
        expect(find.text('再按一次退出应用'), findsNothing);

        // Second shell back closes primary (no exit toast).
        await t.binding.handlePopRoute();
        await _settle(t);
        expect(
          find.byKey(const ValueKey('cinema-search-primary-panel')),
          findsNothing,
        );
        expect(find.text('再按一次退出应用'), findsNothing);

        // Third shell back triggers the exit prompt toast.
        await t.binding.handlePopRoute();
        await t.pump();
        expect(find.text('再按一次退出应用'), findsOneWidget);
        // Drain KazumiDialog toast timer.
        await t.pump(const Duration(seconds: 3));
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'resumes partially failed popular trend load via category -> home tap, deduplicates rapid home taps, and preserves existing items',
      (t) async {
        var failSecondOnce = true;
        Completer<void>? resumeGate;
        final popularController = _FakePopularController(
          onTrendPage: (offset) async {
            if (offset == 24 && failSecondOnce) {
              failSecondOnce = false;
              return null;
            }
            if (offset == 24 && resumeGate != null) {
              await resumeGate.future;
            }
            return _page(List.generate(24, (i) => _item(offset + i + 1)));
          },
        );
        final categoryController = _createFakeCategoryController();
        addTearDown(categoryController.dispose);

        await _pumpCinemaShell(
          t,
          size: const Size(1280, 800),
          brightness: Brightness.dark,
          popularController: popularController,
          categoryController: categoryController,
          historyRepository: _FakeSearchHistoryRepository(const []),
        );

        expect(popularController.trendOffsets, [0, 24]);
        expect(popularController.trendList.length, 24);
        expect(popularController.isTimeOut, isFalse);

        // Navigate to Category, gate the retry request, then tap '首页'.
        await t.tap(find.text('分类'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(find.byType(CategoryOverviewView), findsOneWidget);

        resumeGate = Completer<void>();
        await t.tap(find.text('首页'));
        await t.pump();

        // While resuming: existing 24 items remain intact and rapid home taps
        // must not issue duplicate requests for offset 24.
        expect(popularController.trendList.length, 24);
        expect(popularController.trendOffsets, [0, 24, 24]);
        await t.tap(find.text('首页'));
        await t.tap(find.text('首页'));
        await t.pump();
        expect(popularController.trendOffsets, [0, 24, 24]);

        resumeGate.complete();
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));

        expect(popularController.trendOffsets, [0, 24, 24, 48]);
        expect(popularController.trendList.length, 70);
        expect(
          popularController.trendList.map((e) => e.id).toSet().length,
          70,
        );
        expect(find.byType(PopularDashboard), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'resumes partially failed popular trend load when returning from category via system back',
      (t) async {
        var failSecondOnce = true;
        final popularController = _FakePopularController(
          onTrendPage: (offset) async {
            if (offset == 24 && failSecondOnce) {
              failSecondOnce = false;
              return null;
            }
            return _page(List.generate(24, (i) => _item(offset + i + 1)));
          },
        );
        final categoryController = _createFakeCategoryController();
        addTearDown(categoryController.dispose);

        await _pumpCinemaShell(
          t,
          size: const Size(1280, 800),
          brightness: Brightness.dark,
          popularController: popularController,
          categoryController: categoryController,
          historyRepository: _FakeSearchHistoryRepository(const []),
        );

        expect(popularController.trendOffsets, [0, 24]);
        expect(popularController.trendList.length, 24);

        await t.tap(find.text('分类'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(find.byType(CategoryOverviewView), findsOneWidget);

        await t.binding.handlePopRoute();
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));

        expect(popularController.trendOffsets, [0, 24, 24, 48]);
        expect(popularController.trendList.length, 70);
        expect(
          popularController.trendList.map((e) => e.id).toSet().length,
          70,
        );
        expect(find.byType(PopularDashboard), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'shell tracks search overlay geometry across resize and preserves filter draft across landscape <-> portrait switch',
      (t) async {
        final popularController = _FakePopularController();
        final categoryController = _createFakeCategoryController();
        addTearDown(categoryController.dispose);
        Uri? lastSearchUri;

        await _pumpCinemaShell(
          t,
          size: const Size(1400, 900),
          brightness: Brightness.dark,
          popularController: popularController,
          categoryController: categoryController,
          historyRepository: _FakeSearchHistoryRepository([
            SearchHistory('葬送的芙莉莲', 100),
          ]),
          onSearchRoute: (uri) => lastSearchUri = uri,
        );

        final searchBarFinder = find.byType(CinemaSearchBar);
        final mainInput = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == '搜索番剧名称',
        );
        await t.tap(mainInput);
        await _settle(t);

        // Resize desktop shell while primary overlay stays open.
        final wideBarRect = t.getRect(searchBarFinder);
        t.view.physicalSize = const Size(900, 700);
        await t.pump();

        final shrunkBarRect = t.getRect(searchBarFinder);
        final shrunkPanelRect = t.getRect(
          find.byKey(const ValueKey('cinema-search-primary-panel')),
        );
        expect(shrunkBarRect.left, lessThan(wideBarRect.left - 100));
        expect(shrunkPanelRect.left, closeTo(shrunkBarRect.left, 1.0));

        // Tap inside new search bar area outside old search bar area -> stays open.
        final newBarPoint = Offset(
          shrunkBarRect.left + 64,
          shrunkBarRect.center.dy,
        );
        expect(wideBarRect.contains(newBarPoint), isFalse);
        await t.tapAt(newBarPoint);
        await _settle(t);
        expect(
          find.byKey(const ValueKey('cinema-search-primary-panel')),
          findsOneWidget,
        );

        // Expand back to 1400x900, open secondary filter, fill draft, then
        // switch to 700x800 (portrait + stacked) and back to 1400x900.
        t.view.physicalSize = const Size(1400, 900);
        await _settle(t);
        await t.tap(find.text('按条件查找'));
        await _settle(t);
        await t.tap(find.text('题材标签'));
        await _settle(t);
        await t.tap(find.widgetWithText(FilterChip, '日常'));
        await _settle(t);

        final customTagInput = find.byKey(
          const PageStorageKey('custom-tag-input'),
        );
        await t.enterText(customTagInput, '音乐');
        await t.pump();

        await t.dragUntilVisible(
          find.text('收藏状态'),
          find.descendant(
            of: find.byKey(const ValueKey('cinema-search-secondary-panel')),
            matching: find.byType(ListView),
          ),
          const Offset(0, -180),
        );
        await t.tap(find.text('收藏状态'));
        await _settle(t);
        await t.ensureVisible(find.text('隐藏看过的番剧'));
        await _settle(t);
        await t.tap(find.text('隐藏看过的番剧'));
        await _settle(t);

        // Switch 1400x900 (landscape) -> 700x800 (portrait + stacked).
        t.view.physicalSize = const Size(700, 800);
        await _settle(t);
        expect(t.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('cinema-search-secondary-panel')),
          findsOneWidget,
        );
        expect(
          t
              .widget<SwitchListTile>(
                find.widgetWithText(SwitchListTile, '隐藏看过的番剧'),
              )
              .value,
          isTrue,
        );
        await t.dragUntilVisible(
          find.widgetWithText(FilterChip, '日常'),
          find.descendant(
            of: find.byKey(const ValueKey('cinema-search-secondary-panel')),
            matching: find.byType(ListView),
          ),
          const Offset(0, 180),
        );
        await _settle(t);
        expect(
          t.widget<FilterChip>(find.widgetWithText(FilterChip, '日常')).selected,
          isTrue,
        );
        await t.ensureVisible(customTagInput);
        await _settle(t);
        expect(t.widget<TextField>(customTagInput).controller!.text, '音乐');

        // Switch back 700x800 -> 1400x900, confirm custom tag, and submit.
        t.view.physicalSize = const Size(1400, 900);
        await _settle(t);
        expect(
          t.widget<FilterChip>(find.widgetWithText(FilterChip, '日常')).selected,
          isTrue,
        );
        expect(t.widget<TextField>(customTagInput).controller!.text, '音乐');
        await t.ensureVisible(find.byTooltip('添加标签'));
        await _settle(t);
        await t.tap(find.byTooltip('添加标签'));
        await _settle(t);
        await t.tap(find.text('查看结果'));
        await _settle(t);

        expect(lastSearchUri, isNotNull);
        expect(lastSearchUri!.queryParameters['query'], 'tag:日常 tag:音乐');
        expect(lastSearchUri!.queryParameters['hideWatched'], '1');
        expect(lastSearchUri!.queryParameters['submit'], '1');
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'portrait shell keeps search dropdown above soft keyboard and landscape shell avoids side rail overflow',
      (t) async {
        final popularController = _FakePopularController();
        final categoryController = _createFakeCategoryController();
        addTearDown(categoryController.dispose);
        Uri? lastSearchUri;

        await _pumpCinemaShell(
          t,
          size: const Size(390, 700),
          brightness: Brightness.dark,
          popularController: popularController,
          categoryController: categoryController,
          historyRepository: _FakeSearchHistoryRepository([
            for (var i = 1; i <= 10; i++) SearchHistory('历史条目 $i', 1000 - i),
          ]),
          onSearchRoute: (uri) => lastSearchUri = uri,
        );

        final mainInput = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == '搜索番剧名称',
        );
        await t.tap(mainInput);
        t.view.viewInsets = const FakeViewPadding(bottom: 320);
        await _settle(t);

        final panelRect = t.getRect(
          find.byKey(const ValueKey('cinema-search-primary-panel')),
        );
        expect(panelRect.bottom, lessThanOrEqualTo(380));

        await t.dragUntilVisible(
          find.text('历史条目 10'),
          find.descendant(
            of: find.byKey(const ValueKey('cinema-search-primary-panel')),
            matching: find.byType(SingleChildScrollView),
          ),
          const Offset(0, -140),
        );
        await _settle(t);
        await t.tap(find.text('历史条目 10'));
        await _settle(t);
        expect(lastSearchUri?.queryParameters['query'], '历史条目 10');

        // Return to shell, switch to 844x390 landscape with 240px keyboard.
        t.view.viewInsets = FakeViewPadding.zero;
        await t.tap(find.byTooltip('Back'));
        await _settle(t);

        t.view.physicalSize = const Size(844, 390);
        t.view.viewInsets = const FakeViewPadding(bottom: 240);
        await _settle(t);
        expect(t.takeException(), isNull);
        expect(find.byType(CinemaSideRail), findsOneWidget);

        // Scroll compact side rail to reach and tap '设置'.
        final railScroll = find.descendant(
          of: find.byType(CinemaSideRail),
          matching: find.byType(SingleChildScrollView),
        );
        expect(railScroll, findsOneWidget);
        await t.drag(railScroll, const Offset(0, -160));
        await _settle(t);
        await t.tap(find.byTooltip('设置'));
        await _settle(t);
        expect(find.text('stub-my'), findsOneWidget);

        // Dismiss keyboard -> rail restores pinned top/bottom layout with Settings active.
        t.view.viewInsets = FakeViewPadding.zero;
        await _settle(t);
        expect(railScroll, findsNothing);
        expect(find.byIcon(Icons.settings_rounded), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'landscape shell keeps secondary filter panel usable for custom tag input and submit under 240px and 250px soft keyboards',
      (t) async {
        final popularController = _FakePopularController();
        final categoryController = _createFakeCategoryController();
        addTearDown(categoryController.dispose);
        final searchUris = <Uri>[];

        await _pumpCinemaShell(
          t,
          size: const Size(844, 390),
          brightness: Brightness.dark,
          popularController: popularController,
          categoryController: categoryController,
          historyRepository: _FakeSearchHistoryRepository([
            SearchHistory('葬送的芙莉莲', 100),
          ]),
          onSearchRoute: searchUris.add,
        );

        final mainInput = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == '搜索番剧名称',
        );
        final customTagInput = find.byKey(
          const PageStorageKey('custom-tag-input'),
        );

        for (final entry in const [(240.0, '治愈'), (250.0, '悬疑')]) {
          final (keyboardHeight, customTag) = entry;

          await t.tap(mainInput);
          await _settle(t);
          if (find.byTooltip('清空输入').evaluate().isNotEmpty) {
            await t.tap(find.byTooltip('清空输入'));
            await _settle(t);
          }
          await t.tap(find.text('按条件查找'));
          await _settle(t);
          if (customTagInput.evaluate().isEmpty) {
            await t.tap(find.text('题材标签'));
            await _settle(t);
          }
          await t.ensureVisible(customTagInput);
          await _settle(t);
          await t.tap(customTagInput);
          t.view.viewInsets = FakeViewPadding(bottom: keyboardHeight);
          await _settle(t);

          expect(t.takeException(), isNull);
          final secondaryRect = t.getRect(
            find.byKey(const ValueKey('cinema-search-secondary-panel')),
          );
          expect(secondaryRect.height, greaterThanOrEqualTo(60));
          expect(secondaryRect.bottom, lessThanOrEqualTo(390 - keyboardHeight));
          expect(
            t.widget<TextField>(customTagInput).focusNode!.hasFocus,
            isTrue,
          );

          // Primary panel collapses to preserve secondary space while keyboard is up.
          expect(
            find.byKey(const ValueKey('cinema-search-primary-panel')),
            findsNothing,
          );

          // Tap custom tag field, enter text, add tag, and submit while keyboard stays up.
          await t.ensureVisible(customTagInput);
          await _settle(t);
          await t.tap(customTagInput);
          await _settle(t);
          await t.enterText(customTagInput, customTag);
          await _settle(t);
          await t.ensureVisible(find.byTooltip('添加标签'));
          await _settle(t);
          await t.tap(find.byTooltip('添加标签'));
          await _settle(t);
          await t.ensureVisible(find.text('查看结果'));
          await _settle(t);
          await t.tap(find.text('查看结果'));
          await _settle(t);

          expect(searchUris.last.queryParameters['query'], 'tag:$customTag');
          expect(searchUris.last.queryParameters['submit'], '1');

          // Return to shell and dismiss keyboard for next case.
          t.view.viewInsets = FakeViewPadding.zero;
          await t.tap(find.byTooltip('Back'));
          await t.pump();
          await t.pump(const Duration(milliseconds: 500));
          expect(t.takeException(), isNull);
        }

        // Verify dismissing keyboard while secondary is open restores primary panel cleanly.
        await t.tap(mainInput);
        await _settle(t);
        await t.tap(find.text('按条件查找'));
        await _settle(t);
        t.view.viewInsets = const FakeViewPadding(bottom: 240);
        await _settle(t);
        expect(
          find.byKey(const ValueKey('cinema-search-primary-panel')),
          findsNothing,
        );
        t.view.viewInsets = FakeViewPadding.zero;
        await _settle(t);
        expect(
          find.byKey(const ValueKey('cinema-search-primary-panel')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('cinema-search-secondary-panel')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
      },
    );
  });
}

Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

Future<void> _pumpCinemaShell(
  WidgetTester t, {
  required Size size,
  required Brightness brightness,
  required PopularController popularController,
  required CategoryController categoryController,
  required ISearchHistoryRepository historyRepository,
  String initialRoute = '/tab/popular/',
  ValueChanged<Uri>? onSearchRoute,
  VoidCallback? onHistoryRoute,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);

  final module = createModule(
    register: (c) {
      c
        ..addSingleton<PopularController>(() => popularController)
        ..addSingleton<CategoryController>(() => categoryController)
        ..addSingleton<ISearchHistoryRepository>(() => historyRepository)
        ..route(
          '/tab',
          child: (_, state) => ScaffoldMenu(
            location: state.uri.path,
            popularController: popularController,
            categoryController: categoryController,
            historyRepository: historyRepository,
          ),
          children: (sub) {
            sub
              ..route(
                '/popular/',
                transition: TransitionType.none,
                child: (_, _) => PopularPage(
                  controller: popularController,
                  categoryController: categoryController,
                ),
              )
              ..route(
                '/timeline/',
                transition: TransitionType.none,
                child: (_, _) => const Scaffold(
                  appBar: SysAppBar(title: Text('时间表')),
                  body: Center(child: Text('stub-timeline')),
                ),
              )
              ..route(
                '/collect/',
                transition: TransitionType.none,
                child: (_, _) => const Scaffold(
                  appBar: SysAppBar(title: Text('追番')),
                  body: Center(child: Text('stub-collect')),
                ),
              )
              ..route(
                '/my/',
                transition: TransitionType.none,
                child: (_, _) => const Scaffold(
                  appBar: SysAppBar(title: Text('我的')),
                  body: Center(child: Text('stub-my')),
                ),
              );
          },
        )
        ..route(
          '/search/',
          child: (context, state) {
            onSearchRoute?.call(state.uri);
            return Scaffold(
              appBar: AppBar(
                leading: IconButton(
                  tooltip: 'Back',
                  onPressed: () => context.maybePop(),
                  icon: const Icon(Icons.arrow_back),
                ),
                title: const Text('search-route'),
              ),
              body: Text(state.uri.toString()),
            );
          },
        )
        ..route(
          '/settings/history/',
          child: (_, _) {
            onHistoryRoute?.call();
            return const Scaffold(
              appBar: SysAppBar(title: Text('历史记录页')),
              body: Center(child: Text('history-route')),
            );
          },
        );
    },
  );

  await t.pumpWidget(
    ModularApp(
      key: UniqueKey(),
      navigatorObservers: [rootRouteObserver],
      module: module,
      initialRoute: initialRoute,
      child: Builder(
        builder: (ctx) => MaterialApp.router(
          theme: ThemeData(
            brightness: brightness,
            colorSchemeSeed: Colors.green,
            useMaterial3: true,
          ),
          routerConfig: ModularApp.routerConfigOf(ctx),
        ),
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);
  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

CategoryController _createFakeCategoryController() => CategoryController(
  mirrorEnabledProvider: () => true,
  pageFetcher: ({
    required tag,
    required limit,
    required offset,
    required useMirror,
  }) async => CategoryPageResult(
    items: List.generate(limit, (i) => _item(5000 + offset + i + 1)),
    rawCount: limit,
    failed: false,
  ),
);

class _FakePopularController extends PopularController {
  _FakePopularController({
    Future<BangumiSearchPage?> Function(int offset)? onTrendPage,
    this.mirrorProvider,
  }) : _onTrendPage = onTrendPage;

  final Future<BangumiSearchPage?> Function(int offset)? _onTrendPage;
  final bool Function()? mirrorProvider;
  final List<int> trendOffsets = <int>[];
  final List<bool> trendSources = <bool>[];

  @override
  bool get useMirrorTrend => mirrorProvider?.call() ?? super.useMirrorTrend;

  @override
  Future<BangumiSearchPage?> fetchTrendPage({
    required bool useMirror,
    required int limit,
    required int offset,
  }) {
    trendOffsets.add(offset);
    trendSources.add(useMirror);
    final base = useMirror ? 10000 : 0;
    return _onTrendPage?.call(offset) ??
        Future<BangumiSearchPage?>.value(
          _page(List.generate(24, (i) => _item(base + offset + i + 1))),
        );
  }

  @override
  Future<List<BangumiItem>> fetchTagPage({
    required bool useMirror,
    required String tag,
    required int offset,
  }) async => List.generate(24, (i) => _item(1000 + offset + i + 1));
}

BangumiSearchPage _page(List<BangumiItem> items) =>
    BangumiSearchPage(items: items, rawCount: items.length);

class _FakeSearchHistoryRepository implements ISearchHistoryRepository {
  _FakeSearchHistoryRepository(List<SearchHistory> initial)
    : histories = List<SearchHistory>.from(initial);

  final List<SearchHistory> histories;

  @override
  List<SearchHistory> getAllHistories() => List<SearchHistory>.from(histories);

  @override
  Future<void> clearAllHistories() async => histories.clear();

  @override
  Future<void> deleteDuplicates(String keyword) async =>
      histories.removeWhere((h) => h.keyword == keyword);

  @override
  Future<void> deleteHistory(SearchHistory history) async =>
      histories.removeWhere((h) => h.key == history.key);

  @override
  Future<void> deleteOldest() async {
    if (histories.isNotEmpty) histories.removeLast();
  }

  @override
  bool isHistoryFull(int maxCount) => histories.length >= maxCount;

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
  rank: 0,
  images: const <String, String>{},
  tags: const <BangumiTag>[],
  alias: const <String>[],
  ratingScore: 8.8,
  votes: 0,
  votesCount: const <int>[],
  info: '',
);
