import 'dart:async';
import 'dart:math';
import 'package:kazumi/pages/popular/popular_sections.dart';
import 'package:kazumi/request/apis/bangumi_api.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/services/network/bangumi_acceleration.dart';
import 'package:mobx/mobx.dart';

part 'popular_controller.g.dart';

class PopularController = _PopularController with _$PopularController;

abstract class _PopularController with Store {
  static const int _trendPageSize = 24;
  static const int _trendTarget = 70;
  static const int _maxTrendPages = 5;

  int _trendSuccessPages = 0;
  int _trendNextOffset = 0;
  int _activeTrendViews = 0;
  bool _trendExhausted = false;
  bool _trendLastRequestFailed = false;
  bool? _trendUseMirror;
  int _trendGeneration = 0;
  int? _activeTrendGeneration;
  Object? _tagRequest;

  @observable
  String currentTag = '';

  @observable
  ObservableList<BangumiItem> bangumiList = ObservableList.of([]);

  @observable
  ObservableList<BangumiItem> trendList = ObservableList.of([]);

  late final Computed<PopularSections> _popularSectionsComputed = Computed(
    () => splitPopularItems(trendList),
    name: '_PopularController.popularSections',
    keepAlive: true,
  );

  PopularSections get popularSections => _popularSectionsComputed.value;

  double scrollOffset = 0.0;

  @observable
  bool isLoadingMore = false;

  @observable
  bool isTimeOut = false;

  /// Exposed as a non-`@action` getter so tests can toggle Official/Mirror
  /// sources without modifying global storage.
  bool get useMirrorTrend =>
      BangumiAcceleration.current == BangumiAcceleration.mirror;

  bool get _isTrendLoadingCurrent =>
      _activeTrendGeneration != null &&
      _activeTrendGeneration == _trendGeneration;

  bool get _canPrefetchTrend =>
      currentTag.isEmpty &&
      _activeTrendViews > 0 &&
      !_trendExhausted &&
      trendList.length < _trendTarget &&
      _trendSuccessPages < _maxTrendPages;

  /// True when Home trend fetching finished cleanly with zero displayable items
  /// (distinct from a failed request, which sets [isTimeOut]).
  bool get isTrendEmpty =>
      currentTag.isEmpty &&
      !isLoadingMore &&
      !isTimeOut &&
      trendList.isEmpty &&
      (_trendExhausted || _trendSuccessPages >= _maxTrendPages);

  void attachTrendView() {
    _activeTrendViews++;
  }

  void detachTrendView() {
    if (_activeTrendViews > 0) {
      _activeTrendViews--;
    }
  }

  void _syncTrendSource(bool useMirror) {
    if (_trendUseMirror == null) {
      _trendUseMirror = useMirror;
      return;
    }
    if (_trendUseMirror == useMirror) {
      return;
    }
    _trendGeneration++;
    _activeTrendGeneration = null;
    _trendUseMirror = useMirror;
    _trendSuccessPages = 0;
    _trendNextOffset = 0;
    _trendExhausted = false;
    _trendLastRequestFailed = false;
    runInAction(() {
      trendList.clear();
      if (currentTag.isEmpty) {
        isLoadingMore = false;
        isTimeOut = false;
      }
    });
  }

  /// Starts initial trend loading or resumes from the saved raw pagination
  /// offset. Switches sources cleanly when Official/Mirror changes, and no-ops
  /// if a request for the current source is already in flight, the target is
  /// filled, the feed is exhausted, or no home view is attached.
  Future<void> ensureTrendLoaded() {
    _syncTrendSource(useMirrorTrend);
    if (_isTrendLoadingCurrent || !_canPrefetchTrend) {
      return Future<void>.value();
    }
    return queryBangumiByTrend(type: 'add');
  }

  /// Exposed as a non-`@action` helper so integration tests can stub trend
  /// responses without touching MobX generated code.
  /// Returns `null` on failure and a [BangumiSearchPage] on success.
  Future<BangumiSearchPage?> fetchTrendPage({
    required bool useMirror,
    required int limit,
    required int offset,
  }) => useMirror
      ? BangumiApi.getBangumiMirrorPopularPage(limit: limit, offset: offset)
      : BangumiApi.getBangumiTrendsPage(limit: limit, offset: offset);

  /// Exposed as a non-`@action` helper so integration tests can stub tag
  /// responses without touching MobX generated code.
  Future<List<BangumiItem>> fetchTagPage({
    required bool useMirror,
    required String tag,
    required int offset,
  }) => useMirror
      ? BangumiApi.getBangumiMirrorPopularSubjects(tag: tag, offset: offset)
      : BangumiApi.getBangumiList(rank: Random().nextInt(8000) + 1, tag: tag);

  void setCurrentTag(String s) {
    if (currentTag == s) return;
    _tagRequest = null;
    runInAction(() {
      currentTag = s;
      isLoadingMore = s.isEmpty && _isTrendLoadingCurrent;
      isTimeOut = s.isEmpty && _trendLastRequestFailed && trendList.isEmpty;
    });
  }

  void clearBangumiList() {
    bangumiList.clear();
  }

  // Async actions commit each segment between awaits as one transaction,
  // batching the completion writes into a single notification.
  @action
  Future<void> queryBangumiByTrend({String type = 'add'}) async {
    if (currentTag.isNotEmpty || _activeTrendViews == 0) {
      return;
    }
    final useMirror = useMirrorTrend;
    _syncTrendSource(useMirror);
    if (_isTrendLoadingCurrent) {
      return;
    }
    if (type == 'init') {
      _trendGeneration++;
      trendList.clear();
      _trendSuccessPages = 0;
      _trendNextOffset = 0;
      _trendExhausted = false;
      _trendLastRequestFailed = false;
    }
    if (!_canPrefetchTrend) return;

    final generation = _trendGeneration;
    _activeTrendGeneration = generation;
    isLoadingMore = true;
    isTimeOut = false;
    try {
      final seenIds = trendList.map((item) => item.id).toSet();
      while (generation == _trendGeneration && _canPrefetchTrend) {
        final offset = _trendNextOffset;
        BangumiSearchPage? page;
        try {
          page = await fetchTrendPage(
            useMirror: useMirror,
            limit: _trendPageSize,
            offset: offset,
          );
        } catch (_) {
          page = null;
        }
        if (generation != _trendGeneration) {
          break;
        }
        if (useMirror != useMirrorTrend) {
          _syncTrendSource(useMirrorTrend);
          break;
        }
        if (page == null) {
          _trendLastRequestFailed = true;
          // Stop this pass without advancing _trendNextOffset or marking
          // exhausted so a later explicit return to Home can retry this offset.
          break;
        }
        _trendSuccessPages++;
        _trendLastRequestFailed = false;
        if (page.rawCount == 0) {
          _trendExhausted = true;
          break;
        }
        _trendNextOffset += page.rawCount;
        trendList.addAll(
          page.items
              .where((item) => seenIds.add(item.id))
              .take(_trendTarget - trendList.length),
        );
        _trendExhausted = page.rawCount < _trendPageSize;
      }
    } finally {
      if (generation != _trendGeneration) {
        // The source changed while this request was in flight. The reset has
        // already cleared state, so restart from the new source's offset 0
        // unless a newer load already owns the controller.
        if (_activeTrendGeneration == null &&
            currentTag.isEmpty &&
            _activeTrendViews > 0) {
          unawaited(ensureTrendLoaded());
        }
      } else {
        _activeTrendGeneration = null;
        if (currentTag.isEmpty) {
          isLoadingMore = false;
          isTimeOut = trendList.isEmpty && _trendLastRequestFailed;
        }
      }
    }
  }

  @action
  Future<void> queryBangumiByTag({String type = 'add'}) async {
    final tag = currentTag;
    if (tag.isEmpty || _tagRequest != null) return;
    final request = Object();
    _tagRequest = request;
    if (type == 'init') {
      bangumiList.clear();
    }
    isLoadingMore = true;
    isTimeOut = false;
    try {
      final result = await fetchTagPage(
        useMirror: useMirrorTrend,
        tag: tag,
        offset: bangumiList.length,
      );
      if (_tagRequest == request) {
        bangumiList.addAll(result);
        isTimeOut = bangumiList.isEmpty;
      }
    } finally {
      if (_tagRequest == request) {
        _tagRequest = null;
        isLoadingMore = false;
      }
    }
  }
}
