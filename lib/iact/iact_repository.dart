import 'dart:async';

import 'package:http/http.dart' as http;

import 'iact_cache_store.dart';
import 'iact_category.dart';
import 'iact_event.dart';
import 'iact_event_detail.dart';
import 'iact_fetch_progress.dart';
import 'iact_parser.dart';

class IactRepository {
  IactRepository({
    http.Client? client,
    Uri? baseUrl,
    IactCacheStore? cacheStore,
  })  : _client = client ?? http.Client(),
        _baseUrl = baseUrl ?? Uri.parse('https://iact.nfu.edu.tw/'),
        _cacheStore = cacheStore ?? IactCacheStore();

  final http.Client _client;
  final Uri _baseUrl;
  final IactParser _parser = IactParser();
  final IactCacheStore _cacheStore;

  List<IactEvent>? _cache;
  DateTime? _cacheAt;

  final Map<Uri, IactEventDetail> _detailCache = <Uri, IactEventDetail>{};

  Future<List<IactEvent>> fetchHomePageEvents({bool forceRefresh = false}) async {
    if (!forceRefresh && _cache != null && _cacheAt != null) {
      final age = DateTime.now().difference(_cacheAt!);
      if (age < const Duration(minutes: 10)) return _cache!;
    }

    final res = await _client.get(_baseUrl);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}');
    }

    final events = _parser.parseHomePage(res.body, baseUrl: _baseUrl);
    _cache = events;
    _cacheAt = DateTime.now();
    return events;
  }

  Future<List<IactEvent>> fetchCategoryEvents(
    IactCategory category, {
    bool forceRefresh = false,
    int maxPages = 50,
    int expiredLimit = 0,
    void Function(IactFetchProgress progress)? onProgress,
  }) async {
    if (!forceRefresh) {
      final cached = await _cacheStore.loadCategoryEvents(category);
      if (cached != null && cached.isNotEmpty) return cached;
    }

    final base = _baseUrl;
    Uri? pageUrl = base.resolve(category.path);

    final out = <IactEvent>[];
    final seen = <Uri>{};
    var stop = false;
    var expiredCount = 0;
    final recentTitles = <String>[];

    for (var i = 0; i < maxPages && pageUrl != null; i++) {
      final currentUrl = pageUrl;
      if (!seen.add(currentUrl)) break;

      final res = await _getWithRetry(currentUrl);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}');
      }

      final events = _parser.parseListPage(res.body, baseUrl: base);
      if (events.isEmpty) break;

      // 依需求：爬到報名時間外（已逾時/報名已逾時）就停止往後爬。
      var sawExpiredOnThisPage = false;
      for (final e in events) {
        final s = e.status ?? '';
        if (s.contains('已逾時') || s.contains('報名已逾時')) {
          // 若允許顯示逾時報名，最多收集 expiredLimit 筆後停止
          if (expiredLimit > 0) {
            sawExpiredOnThisPage = true;
            if (expiredCount < expiredLimit) {
              out.add(e);
              expiredCount++;
              recentTitles.add(e.title);
              if (recentTitles.length > 10) recentTitles.removeAt(0);
              // 同頁面繼續收集更多逾時，直到達到上限
              if (expiredCount >= expiredLimit) {
                stop = true;
                break;
              }
              continue;
            }
            stop = true;
            break;
          } else {
            stop = true;
            break;
          }
        }
        out.add(e);
        recentTitles.add(e.title);
        if (recentTitles.length > 10) recentTitles.removeAt(0);
      }

      if (stop) break;

      // 若允許逾時資料：繼續翻頁直到收滿 expiredLimit 或沒有下一頁。
      // 若不允許逾時資料：遇到逾時就已停止（上面 stop=true）。
      if (expiredLimit > 0 && expiredCount >= expiredLimit) break;

      // 防呆：如果整頁都是逾時且不需要再蒐集更多，就停止。
      final allExpired = events.every((e) {
        final s = e.status ?? '';
        return s.contains('已逾時') || s.contains('報名已逾時');
      });
      if (expiredLimit == 0 && allExpired) break;
      if (expiredLimit > 0 && allExpired && expiredCount >= expiredLimit) break;

      onProgress?.call(
        IactFetchProgress(
          pageIndex: i + 1,
          pageUrl: currentUrl.toString(),
          totalEvents: out.length,
          expiredEvents: expiredCount,
          recentTitles: List<String>.unmodifiable(recentTitles),
        ),
      );

      pageUrl = _parser.parseNextPageUrl(res.body, baseUrl: base);

      // Avoid hammering the server; also reduces chance of connection resets.
      if (pageUrl != null) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }

    // Sort by event start time (earlier first).
    out.sort((a, b) => a.start.compareTo(b.start));

    // 如果有舊資料，針對「相同名字」保留舊資料（避免重新讀取造成跳動）。
    final previous = await _cacheStore.loadCategoryEvents(category) ?? const <IactEvent>[];
    if (previous.isNotEmpty) {
      final byTitle = <String, IactEvent>{for (final e in previous) e.title: e};
      final merged = <IactEvent>[];
      for (final e in out) {
        merged.add(byTitle[e.title] ?? e);
      }
      await _cacheStore.saveCategoryEvents(category, merged);
      return merged;
    }

    await _cacheStore.saveCategoryEvents(category, out);
    return out;
  }

  Future<IactEventDetail> fetchEventDetail(Uri url, {bool forceRefresh = false}) async {
    if (!forceRefresh) {
      final cached = _detailCache[url];
      if (cached != null) return cached;
    }

    final res = await _getWithRetry(url);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}');
    }

    final parsed = _parser.parseDetailPage(res.body, url: url);
    if (parsed == null) {
      throw Exception('無法解析活動詳細頁');
    }

    _detailCache[url] = parsed;
    return parsed;
  }

  Future<http.Response> _getWithRetry(Uri url) async {
    const maxAttempts = 3;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        return await _client
            .get(
              url,
              headers: const <String, String>{
                'User-Agent': 'Mozilla/5.0 (Flutter; iActCalendar)',
                'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
                'Accept-Language': 'zh-TW,zh;q=0.9,en;q=0.8',
                'Connection': 'keep-alive',
              },
            )
            .timeout(const Duration(seconds: 20));
      } on TimeoutException catch (_) {
        if (attempt == maxAttempts) rethrow;
      } on http.ClientException catch (_) {
        if (attempt == maxAttempts) rethrow;
      }

      await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
    }

    // Unreachable, but required for analysis.
    throw StateError('unreachable');
  }

  void dispose() {
    _client.close();
  }
}
