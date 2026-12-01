import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/pages/popular/category_controller.dart';
import 'package:kazumi/request/apis/bangumi_api.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:logger/logger.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

void main() {
  late Directory tempDir;
  late PathProviderPlatform originalPathProvider;
  late Level originalLogLevel;
  late _StubBangumiAdapter adapter;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    originalLogLevel = Logger.level;
    Logger.level = Level.off;
    tempDir = await Directory.systemTemp.createTemp('kazumi_trends_api_test_');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(tempDir.path);
    Hive.init(tempDir.path);
    await GStorage.init();
  });

  setUp(() async {
    await GStorage.putSetting(SettingsKeys.enableBangumiProxy, false);
    DioFactory.reset();
    adapter = _StubBangumiAdapter();
    DioFactory.bangumiDio.httpClientAdapter.close();
    DioFactory.bangumiDio.httpClientAdapter = adapter;
  });

  tearDownAll(() async {
    Logger.level = originalLogLevel;
    DioFactory.bangumiDio.close(force: true);
    DioFactory.reset();
    await Hive.close();
    PathProviderPlatform.instance = originalPathProvider;
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('BangumiApi trend pagination fault tolerance', () {
    test(
      'getBangumiTrendsPage skips malformed item while keeping valid items and rawCount',
      () async {
        adapter.respond = (_) async => <String, dynamic>{
          'data': [
            {'subject': _validSubject(1)},
            {'subject': _missingRatingSubject(2)},
            {'subject': _validSubject(3)},
          ],
        };

        final page = await BangumiApi.getBangumiTrendsPage(
          limit: 24,
          offset: 0,
        );

        expect(page, isNotNull);
        expect(page!.items.map((item) => item.id).toList(), [1, 3]);
        expect(page.rawCount, 3);
      },
    );

    test(
      'getBangumiTrendsPage returns null on network error or invalid payload structure',
      () async {
        adapter.respond = (request) => throw DioException(
          requestOptions: request,
          type: DioExceptionType.connectionTimeout,
        );
        expect(await BangumiApi.getBangumiTrendsPage(), isNull);

        adapter.respond = (_) async => <String, dynamic>{'unexpected': true};
        expect(await BangumiApi.getBangumiTrendsPage(), isNull);
      },
    );

    test(
      'getBangumiMirrorPopularPage skips malformed item while keeping valid items and rawCount',
      () async {
        adapter.respond = (_) async => <String, dynamic>{
          'data': [
            _validSubject(10),
            _missingRatingSubject(11),
            _validSubject(12),
          ],
        };

        final page = await BangumiApi.getBangumiMirrorPopularPage(
          limit: 24,
          offset: 0,
        );

        expect(page, isNotNull);
        expect(page!.items.map((item) => item.id).toList(), [10, 12]);
        expect(page.rawCount, 3);

        adapter.respond = (request) => throw DioException(
          requestOptions: request,
          type: DioExceptionType.receiveTimeout,
        );
        expect(await BangumiApi.getBangumiMirrorPopularPage(), isNull);
      },
    );

    test(
      'bangumiSearch parses server limit/total and CategoryController paginates past 20 in direct mode',
      () async {
        final requestedQuery = <(String? limit, String? offset)>[];
        adapter.respond = (request) async {
          final query = request.uri.queryParameters;
          requestedQuery.add((query['limit'], query['offset']));
          final requestedLimit = int.parse(query['limit'] ?? '20');
          final offset = int.parse(query['offset'] ?? '0');
          const serverCap = 20;
          const total = 45;
          final effectiveLimit = requestedLimit > serverCap
              ? serverCap
              : requestedLimit;
          final count = (total - offset).clamp(0, effectiveLimit);
          return <String, dynamic>{
            'limit': effectiveLimit,
            'offset': offset,
            'total': total,
            'data': List.generate(count, (i) => _validSubject(offset + i + 1)),
          };
        };

        // Direct API call with limit > 20 still records server effectiveLimit & total.
        final directPage = await BangumiApi.bangumiSearch(
          '',
          tags: const ['日常'],
          limit: 24,
          offset: 0,
        );
        expect(directPage, isNotNull);
        expect(directPage!.rawCount, 20);
        expect(directPage.effectiveLimit, 20);
        expect(directPage.total, 45);

        requestedQuery.clear();
        final controller = CategoryController();
        addTearDown(controller.dispose);

        await controller.ensureRowLoaded('日常');
        expect(controller.feedFor('日常').items.length, 20);
        expect(controller.feedFor('日常').isExhausted, isFalse);

        await controller.loadMoreDetail('日常');
        expect(controller.feedFor('日常').items.length, 40);
        expect(controller.feedFor('日常').isExhausted, isFalse);

        await controller.loadMoreDetail('日常');
        expect(controller.feedFor('日常').items.length, 45);
        expect(controller.feedFor('日常').isExhausted, isTrue);

        expect(requestedQuery, [('20', '0'), ('20', '20'), ('20', '40')]);

        adapter.respond = (_) async => <String, dynamic>{'unexpected': true};
        expect(await BangumiApi.bangumiSearch('test'), isNull);
      },
    );
  });
}

Map<String, dynamic> _validSubject(int id) => <String, dynamic>{
  'id': id,
  'type': 2,
  'name': 'Anime $id',
  'nameCN': '番剧 $id',
  'summary': '',
  'date': '2026-01-01',
  'rating': {'rank': id, 'score': 8.5, 'total': 100, 'count': const <int>[]},
  'images': {
    'large': 'https://example.com/$id.jpg',
    'common': '',
    'medium': '',
    'small': '',
    'grid': '',
  },
  'tags': const <dynamic>[],
};

Map<String, dynamic> _missingRatingSubject(int id) => <String, dynamic>{
  'id': id,
  'type': 2,
  'name': 'Broken $id',
  'nameCN': '坏条目 $id',
  'date': '2026-01-01',
  'images': {
    'large': 'https://example.com/$id.jpg',
    'common': '',
    'medium': '',
    'small': '',
    'grid': '',
  },
};

class _StubBangumiAdapter implements HttpClientAdapter {
  Future<Object?> Function(RequestOptions options)? respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = await respond!(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);
  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}
