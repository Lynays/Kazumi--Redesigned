import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:kazumi/bean/card/bangumi_card.dart';
import 'package:kazumi/bean/widget/bangumi_mirror_error_widget.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/popular/category_controller.dart';
import 'package:kazumi/pages/popular/category_detail_view.dart';
import 'package:kazumi/pages/popular/category_overview_view.dart';
import 'package:kazumi/pages/popular/popular_controller.dart';
import 'package:kazumi/pages/popular/popular_dashboard.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/utils/constants.dart';
import 'package:mobx/mobx.dart';

class PopularPage extends StatefulWidget {
  const PopularPage({
    super.key,
    required this.controller,
    this.categoryController,
  });

  final PopularController controller;
  final CategoryController? categoryController;

  @override
  State<PopularPage> createState() => _PopularPageState();
}

class _PopularPageState extends State<PopularPage> {
  static const double _progressHeight = 4;

  late final ScrollController scrollController;
  late ReactionDisposer _tagReactionDisposer;
  PopularBrowseMode? _lastBrowseMode;

  PopularController get popularController => widget.controller;
  CategoryController? get categoryController => widget.categoryController;

  ReactionDisposer _bindTagReaction() => reaction<String>(
    (_) => popularController.currentTag,
    (_) {
      popularController.scrollOffset = 0.0;
      if (scrollController.hasClients) {
        scrollController.jumpTo(0);
      }
    },
  );

  @override
  void initState() {
    super.initState();
    scrollController = ScrollController(
      initialScrollOffset: popularController.scrollOffset,
    );
    scrollController.addListener(scrollListener);
    _tagReactionDisposer = _bindTagReaction();
    _lastBrowseMode = categoryController?.browseState.value.mode;
    categoryController?.browseState.addListener(_onBrowseStateChanged);
    popularController.attachTrendView();
    if (popularController.currentTag.isEmpty &&
        (categoryController == null ||
            categoryController!.browseState.value.mode ==
                PopularBrowseMode.home)) {
      unawaited(popularController.ensureTrendLoaded());
    }
  }

  @override
  void didUpdateWidget(PopularPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.categoryController != widget.categoryController) {
      oldWidget.categoryController?.browseState.removeListener(
        _onBrowseStateChanged,
      );
      _lastBrowseMode = widget.categoryController?.browseState.value.mode;
      widget.categoryController?.browseState.addListener(_onBrowseStateChanged);
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.detachTrendView();
      _tagReactionDisposer();
      _tagReactionDisposer = _bindTagReaction();
      widget.controller.attachTrendView();
      if (widget.controller.currentTag.isEmpty &&
          (widget.categoryController == null ||
              widget.categoryController!.browseState.value.mode ==
                  PopularBrowseMode.home)) {
        unawaited(widget.controller.ensureTrendLoaded());
      }
    }
  }

  @override
  void dispose() {
    categoryController?.browseState.removeListener(_onBrowseStateChanged);
    _tagReactionDisposer();
    popularController.detachTrendView();
    scrollController.removeListener(scrollListener);
    scrollController.dispose();
    super.dispose();
  }

  void _onBrowseStateChanged() {
    final nextMode = categoryController?.browseState.value.mode;
    final enteredHome =
        nextMode == PopularBrowseMode.home &&
        _lastBrowseMode != PopularBrowseMode.home;
    _lastBrowseMode = nextMode;
    if (enteredHome && popularController.currentTag.isEmpty) {
      unawaited(popularController.ensureTrendLoaded());
    }
  }

  void scrollListener() {
    popularController.scrollOffset = scrollController.offset;
    if (popularController.currentTag.isNotEmpty &&
        scrollController.position.pixels >=
            scrollController.position.maxScrollExtent - 200 &&
        !popularController.isLoadingMore) {
      KazumiLogger().i(
        'PopularPageController: Fetching next recommendation batch',
      );
      popularController.queryBangumiByTag();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cat = categoryController;
    if (cat == null) {
      return _buildHomeScaffold(context);
    }

    return ValueListenableBuilder<CategoryBrowseState>(
      valueListenable: cat.browseState,
      builder: (context, browseState, _) {
        switch (browseState.mode) {
          case PopularBrowseMode.categoryOverview:
            final isDark = Theme.of(context).brightness == Brightness.dark;
            return Scaffold(
              backgroundColor: isDark ? Colors.transparent : null,
              body: LayoutBuilder(
                builder: (_, constraints) => CategoryOverviewView(
                  controller: cat,
                  viewportHeight: constraints.maxHeight,
                ),
              ),
            );
          case PopularBrowseMode.categoryDetail:
            return LayoutBuilder(
              builder: (_, constraints) => CategoryDetailView(
                controller: cat,
                tag: browseState.activeTag,
                viewportWidth: constraints.maxWidth,
                viewportHeight: constraints.maxHeight,
              ),
            );
          case PopularBrowseMode.home:
            return _buildHomeScaffold(context);
        }
      },
    );
  }

  Widget _buildHomeScaffold(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark ? Colors.transparent : null,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final viewportWidth = constraints.maxWidth;
          final viewportHeight = constraints.maxHeight - _progressHeight;
          return CustomScrollView(
            controller: scrollController,
            slivers: [
              SliverToBoxAdapter(
                child: Observer(
                  builder: (_) => AnimatedOpacity(
                    opacity: popularController.isLoadingMore ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 300),
                    child: popularController.isLoadingMore
                        ? const LinearProgressIndicator(
                            minHeight: _progressHeight,
                          )
                        : const SizedBox(height: _progressHeight),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  StyleString.cardSpace,
                  0,
                  StyleString.cardSpace,
                  0,
                ),
                sliver: Observer(
                  builder: (observerContext) => _buildResults(
                    observerContext,
                    viewportWidth,
                    viewportHeight,
                  ),
                ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: Observer(
        builder: (_) {
          if (popularController.currentTag.isEmpty) {
            return const SizedBox.shrink();
          }
          return FloatingActionButton(
            onPressed: () => scrollController.animateTo(
              0,
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOut,
            ),
            child: const Icon(Icons.arrow_upward),
          );
        },
      ),
    );
  }

  Widget _buildResults(
    BuildContext observerContext,
    double viewportWidth,
    double viewportHeight,
  ) {
    if (popularController.isTimeOut) {
      return SliverToBoxAdapter(
        child: SizedBox(
          height: 400,
          child: BangumiMirrorErrorWidget(
            onRetry: () {
              if (popularController.currentTag.isEmpty) {
                unawaited(popularController.ensureTrendLoaded());
              } else {
                unawaited(popularController.queryBangumiByTag());
              }
            },
            onSettingsReturned: () {
              if (mounted) {
                setState(() {});
              }
            },
          ),
        ),
      );
    }
    if (popularController.currentTag.isNotEmpty) {
      return contentGrid(
        observerContext,
        popularController.bangumiList,
        viewportWidth,
      );
    }
    if (popularController.isTrendEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: GeneralEmptyState(
          icon: Icons.live_tv_outlined,
          title: '暂无热门推荐',
          actions: [
            StateActionButton.tonal(
              onPressed: () => unawaited(
                popularController.queryBangumiByTrend(type: 'init'),
              ),
              icon: Icons.refresh_rounded,
              text: '刷新',
            ),
          ],
        ),
      );
    }
    return SliverToBoxAdapter(
      child: PopularDashboard(
        sections: popularController.popularSections,
        viewportHeight: viewportHeight,
      ),
    );
  }

  Widget contentGrid(
    BuildContext gridContext,
    List<BangumiItem> bangumiList,
    double viewportWidth,
  ) {
    final availableWidth = viewportWidth.isFinite && viewportWidth > 0
        ? viewportWidth
        : 0.0;
    int crossCount = 3;
    if (availableWidth > LayoutBreakpoint.compact['width']!) {
      crossCount = 5;
    }
    if (availableWidth > LayoutBreakpoint.medium['width']!) {
      crossCount = 6;
    }
    return SliverPadding(
      padding: const EdgeInsets.all(8),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          // 行间距
          mainAxisSpacing: StyleString.cardSpace - 2,
          // 列间距
          crossAxisSpacing: StyleString.cardSpace,
          // 列数
          crossAxisCount: crossCount,
          mainAxisExtent:
              availableWidth / crossCount / 0.65 +
              MediaQuery.textScalerOf(gridContext).scale(32.0),
        ),
        delegate: SliverChildBuilderDelegate((BuildContext context, int index) {
          return bangumiList.isNotEmpty
              ? BangumiCardV(bangumiItem: bangumiList[index])
              : null;
        }, childCount: bangumiList.isNotEmpty ? bangumiList.length : 10),
      ),
    );
  }
}
