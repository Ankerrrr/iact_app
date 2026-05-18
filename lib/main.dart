import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:table_calendar/table_calendar.dart';

import 'iact/iact_category.dart';
import 'iact/iact_event.dart';
import 'iact/iact_detail_page.dart';
import 'iact/iact_event_detail.dart';
import 'iact/iact_fetch_progress.dart';
import 'iact/iact_filters.dart';
import 'iact/iact_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Intl.defaultLocale = 'zh_TW';
  await initializeDateFormatting('zh_TW');
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF7C4DFF); // modern purple accent
    final lightScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.light,
    );
    final darkScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.dark,
    );

    return MaterialApp(
      title: 'iAct 活動日曆',
      themeMode: ThemeMode.dark,
      locale: const Locale('zh', 'TW'),
      supportedLocales: const [
        Locale('zh', 'TW'),
        Locale('zh', 'HK'),
        Locale('zh', 'CN'),
        Locale('en'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true, colorScheme: lightScheme),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: darkScheme,
        scaffoldBackgroundColor: const Color(0xFF0E1116),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0E1116),
          foregroundColor: Colors.white,
          centerTitle: false,
        ),
        cardTheme: const CardThemeData(
          color: Color(0xFF141A22),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
          ),
        ),
        dividerColor: const Color(0xFF232C3A),
      ),
      home: const IactCalendarPage(),
    );
  }
}

class IactCalendarPage extends StatefulWidget {
  const IactCalendarPage({super.key});

  @override
  State<IactCalendarPage> createState() => _IactCalendarPageState();
}

class _IactCalendarPageState extends State<IactCalendarPage> {
  final IactRepository _repo = IactRepository();
  final DateFormat _dayFmt = DateFormat('yyyy-MM-dd', 'zh_TW');
  final DateFormat _timeFmt = DateFormat('HH:mm', 'zh_TW');

  late DateTime _focusedDay;
  DateTime? _selectedDay;

  bool _loading = true;
  String? _error;
  IactCategory _category = IactCategory.activities;
  IactFilters _filters = IactFilters.defaults;
  List<IactEvent> _events = const [];
  Map<DateTime, List<IactEvent>> _eventsByDay = const {};
  Uri? _selectedEventUrl;
  final GlobalKey _calendarKey = GlobalKey();
  final MenuController _filterMenuController = MenuController();
  IactFetchProgress? _fetchProgress;

  @override
  void initState() {
    super.initState();
    _focusedDay = DateTime.now();
    _selectedDay = DateTime(
      _focusedDay.year,
      _focusedDay.month,
      _focusedDay.day,
    );
    unawaited(_load());
  }

  @override
  void dispose() {
    _repo.dispose();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    setState(() {
      _loading = true;
      _error = null;
      _fetchProgress = null;
    });

    try {
      final events = await _repo.fetchCategoryEvents(
        _category,
        forceRefresh: force,
        expiredLimit: _filters.onlyInApplyTime ? 0 : 30,
        onProgress: (p) {
          if (!mounted) return;
          setState(() {
            _fetchProgress = p;
          });
        },
      );
      final visible = _applyFilters(events, _filters);
      final byDay = _buildEventsByDay(visible);
      setState(() {
        _events = visible;
        _eventsByDay = byDay;
        _loading = false;
      });

      unawaited(_prefetchDetailsAndUpdate(events));
    } catch (e) {
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  String _friendlyLoadErrorMessage(String raw) {
    if (raw.contains('Failed host lookup') ||
        raw.contains('No address associated with hostname') ||
        raw.contains('SocketException')) {
      return ['網路連線失敗!'].join('\n');
    }

    return raw;
  }

  Future<void> _prefetchDetailsAndUpdate(List<IactEvent> seed) async {
    final updated = <IactEvent>[];
    var changed = false;

    for (final e in seed) {
      try {
        final d = await _repo.fetchEventDetail(e.url);
        final merged = _mergeSummaryWithDetail(e, d);
        changed =
            changed ||
            merged.start != e.start ||
            merged.end != e.end ||
            merged.applyStart != e.applyStart ||
            merged.applyEnd != e.applyEnd ||
            merged.appliedCount != e.appliedCount ||
            merged.limitCount != e.limitCount;
        updated.add(merged);
      } catch (_) {
        updated.add(e);
      }
    }

    if (!mounted) return;
    if (!changed) return;

    final visible = _applyFilters(updated, _filters);
    setState(() {
      _events = visible;
      _eventsByDay = _buildEventsByDay(visible);
    });
  }

  IactEvent _mergeSummaryWithDetail(IactEvent summary, IactEventDetail detail) {
    return IactEvent(
      title: summary.title,
      start: detail.eventStart,
      end: detail.eventEnd,
      url: summary.url,
      category: summary.category,
      audience: summary.audience,
      status: summary.status ?? detail.status,
      applyStart: detail.applyStart,
      applyEnd: detail.applyEnd,
      appliedCount: detail.appliedCount,
      limitCount: detail.limitCount,
    );
  }

  List<IactEvent> _applyFilters(List<IactEvent> events, IactFilters filters) {
    final now = DateTime.now();

    bool isExpiredApply(IactEvent e) {
      final s = (e.status ?? '');
      if (s.contains('已逾時') || s.contains('報名已逾時')) return true;
      final applyEnd = e.applyEnd;
      if (applyEnd != null && now.isAfter(applyEnd)) return true;
      return false;
    }

    final active = <IactEvent>[];
    final expired = <IactEvent>[];

    for (final e in events) {
      if (filters.onlyNotFull) {
        final applied = e.appliedCount;
        final limit = e.limitCount;
        if (applied != null && limit != null && applied >= limit) continue;
      }

      if (filters.onlyInEventTime) {
        // 活動時間內：舉辦結束日期在目前時間之後（尚未結束）
        if (e.end.isBefore(now)) continue;
      }

      if (filters.onlyInApplyTime) {
        // 尚未截止的報名：只要沒有「已逾時」，且截止時間在現在之後
        if (isExpiredApply(e)) continue;
        active.add(e);
      } else {
        // 未勾選：允許已截止的報名，但最多顯示 30 筆逾時
        if (isExpiredApply(e)) {
          expired.add(e);
        } else {
          active.add(e);
        }
      }
    }

    active.sort((a, b) => a.start.compareTo(b.start));
    expired.sort((a, b) => a.start.compareTo(b.start));

    if (filters.onlyInApplyTime) return active;
    return <IactEvent>[...active, ...expired.take(30)];
  }

  Future<void> _showFilterDialog() async {
    final next = await showDialog<IactFilters>(
      context: context,
      builder: (ctx) {
        var local = _filters;
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return AlertDialog(
              title: const Text('篩選條件'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CheckboxListTile(
                    value: local.onlyNotFull,
                    onChanged: (v) => setLocal(
                      () => local = local.copyWith(onlyNotFull: v ?? true),
                    ),
                    title: const Text('報名人數未滿'),
                  ),
                  CheckboxListTile(
                    value: local.onlyInApplyTime,
                    onChanged: (v) => setLocal(
                      () => local = local.copyWith(onlyInApplyTime: v ?? true),
                    ),
                    title: const Text('尚未截止的報名'),
                  ),
                  CheckboxListTile(
                    value: local.onlyInEventTime,
                    onChanged: (v) => setLocal(
                      () => local = local.copyWith(onlyInEventTime: v ?? true),
                    ),
                    title: const Text('活動時間內'),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => setLocal(() => local = IactFilters.defaults),
                  child: const Text('重製'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, local),
                  child: const Text('套用'),
                ),
              ],
            );
          },
        );
      },
    );

    if (!mounted || next == null) return;
    if (next.onlyNotFull == _filters.onlyNotFull &&
        next.onlyInApplyTime == _filters.onlyInApplyTime &&
        next.onlyInEventTime == _filters.onlyInEventTime) {
      return;
    }

    // 漏斗改回全部勾選（預設）不需要跳出「載入較慢」確認視窗
    if (next.onlyNotFull == IactFilters.defaults.onlyNotFull &&
        next.onlyInApplyTime == IactFilters.defaults.onlyInApplyTime &&
        next.onlyInEventTime == IactFilters.defaults.onlyInEventTime) {
      setState(() {
        _filters = next;
      });
      unawaited(_load(force: true));
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('確認變更篩選'),
        content: const Text('調整篩選條件後，會花費較久時間。是否繼續？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('繼續'),
          ),
        ],
      ),
    );

    if (!mounted || ok != true) return;

    setState(() {
      _filters = next;
    });
    unawaited(_load(force: true));
  }

  Future<void> _applyFiltersFromMenu(IactFilters next) async {
    if (!mounted) return;

    if (next.onlyNotFull == _filters.onlyNotFull &&
        next.onlyInApplyTime == _filters.onlyInApplyTime &&
        next.onlyInEventTime == _filters.onlyInEventTime) {
      return;
    }

    // 全部勾選（預設）不需要跳出「載入較慢」確認視窗
    if (next.onlyNotFull == IactFilters.defaults.onlyNotFull &&
        next.onlyInApplyTime == IactFilters.defaults.onlyInApplyTime &&
        next.onlyInEventTime == IactFilters.defaults.onlyInEventTime) {
      setState(() {
        _filters = next;
      });
      unawaited(_load(force: true));
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('確認變更篩選'),
        content: const Text('調整篩選條件後，可能需要重新抓取/整理資料，會花費較久時間。是否繼續？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('繼續'),
          ),
        ],
      ),
    );

    if (!mounted || ok != true) return;

    setState(() {
      _filters = next;
    });
    unawaited(_load(force: true));
  }

  Map<DateTime, List<IactEvent>> _buildEventsByDay(List<IactEvent> events) {
    final map = <DateTime, List<IactEvent>>{};

    for (final e in events) {
      // 只顯示舉辦時間的第一天
      final d = DateTime(e.start.year, e.start.month, e.start.day);
      (map[d] ??= <IactEvent>[]).add(e);
    }

    for (final entry in map.entries) {
      entry.value.sort((a, b) => a.start.compareTo(b.start));
    }

    return map;
  }

  List<IactEvent> _eventsForDay(DateTime day) {
    final key = DateTime(day.year, day.month, day.day);
    return _eventsByDay[key] ?? const [];
  }

  Future<void> _openEvent(IactEvent e) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => IactDetailPage(url: e.url, seed: e, repository: _repo),
      ),
    );
  }

  void _selectEvent(IactEvent e) {
    setState(() {
      _selectedEventUrl = e.url;
      _selectedDay = DateTime(e.start.year, e.start.month, e.start.day);
      _focusedDay = _selectedDay!;
    });
  }

  void _clearSelectedEvent() {
    if (_selectedEventUrl == null) return;
    setState(() {
      _selectedEventUrl = null;
    });
  }

  bool _isPointInsideCalendar(Offset globalPosition) {
    final ctx = _calendarKey.currentContext;
    if (ctx == null) return false;
    final ro = ctx.findRenderObject();
    if (ro is! RenderBox) return false;
    final rect = ro.localToGlobal(Offset.zero) & ro.size;
    return rect.contains(globalPosition);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final filtersModified =
        _filters.onlyNotFull != IactFilters.defaults.onlyNotFull ||
        _filters.onlyInApplyTime != IactFilters.defaults.onlyInApplyTime ||
        _filters.onlyInEventTime != IactFilters.defaults.onlyInEventTime;
    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: _showTeamDialog,
          child: const Text('iAct 虎科人真愛演'),
        ),
        actions: [
          IconButton(
            tooltip: '回到今日',
            onPressed: () {
              final now = DateTime.now();
              final today = DateTime(now.year, now.month, now.day);
              setState(() {
                _selectedDay = today;
                _focusedDay = today;
                _selectedEventUrl = null;
              });
            },
            icon: const Icon(Icons.today),
          ),
          IconButton(
            tooltip: '活動排行',
            onPressed: _loading ? null : _showRankDialog,
            icon: const Icon(Icons.leaderboard),
          ),
          MenuAnchor(
            controller: _filterMenuController,
            alignmentOffset: const Offset(0, 10),
            style: MenuStyle(
              backgroundColor: WidgetStatePropertyAll(
                Color.lerp(
                  scheme.surface,
                  scheme.surfaceContainerHighest,
                  0.7,
                )!,
              ),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              elevation: const WidgetStatePropertyAll(10),
              padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            ),
            menuChildren: [
              _FilterMenu(
                initial: _filters,
                onReset: () async {
                  _filterMenuController.close();
                  await _applyFiltersFromMenu(IactFilters.defaults);
                },
                onApply: (next) async {
                  _filterMenuController.close();
                  await _applyFiltersFromMenu(next);
                },
              ),
            ],
            builder: (context, controller, child) {
              return IconButton(
                tooltip: '篩選',
                onPressed: _loading
                    ? null
                    : () {
                        if (controller.isOpen) {
                          controller.close();
                        } else {
                          controller.open();
                        }
                      },
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(Icons.filter_alt),
                    if (filtersModified)
                      Positioned(
                        right: -1,
                        top: -1,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: scheme.tertiary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(force: true),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapDown: (d) {
            // 點擊其他區域取消反白/螢光框選；但點擊日曆（含上/下月按鈕）不取消
            if (_isPointInsideCalendar(d.globalPosition)) return;
            _clearSelectedEvent();
          },
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: DropdownMenu<IactCategory>(
                    initialSelection: _category,
                    expandedInsets: EdgeInsets.zero,
                    menuHeight: 360,
                    enableSearch: false,
                    enabled: !_loading,
                    label: const Text('活動分類'),
                    leadingIcon: const Icon(Icons.category),
                    inputDecorationTheme: InputDecorationTheme(
                      filled: true,
                      fillColor: scheme.surfaceContainerHighest.withValues(
                        alpha: 0.35,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    dropdownMenuEntries: [
                      for (final c in IactCategory.values)
                        DropdownMenuEntry<IactCategory>(
                          value: c,
                          label: c.label,
                          leadingIcon: Icon(switch (c) {
                            IactCategory.activities => Icons.groups,
                            IactCategory.courses => Icons.school,
                            IactCategory.sports => Icons.sports_basketball,
                          }, color: scheme.primary),
                          labelWidget: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  c.label,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  c.path,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurface.withValues(
                                      alpha: 0.6,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                    onSelected: (v) {
                      if (v == null) return;
                      if (v == _category) return;
                      setState(() {
                        _category = v;
                      });
                      unawaited(_load(force: true));
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                key: _calendarKey,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: TableCalendar<IactEvent>(
                    locale: 'zh_TW',
                    firstDay: DateTime(2020, 1, 1),
                    lastDay: DateTime(2035, 12, 31),
                    focusedDay: _focusedDay,
                    daysOfWeekHeight: 24,
                    daysOfWeekStyle: DaysOfWeekStyle(
                      dowTextFormatter: (date, locale) {
                        const labels = ['一', '二', '三', '四', '五', '六', '日'];
                        // DateTime.weekday: Mon=1..Sun=7
                        return labels[(date.weekday - 1) % 7];
                      },
                    ),
                    selectedDayPredicate: (day) => isSameDay(_selectedDay, day),
                    rangeStartDay: _selectedEventRangeStart(),
                    rangeEndDay: _selectedEventRangeEnd(),
                    rangeSelectionMode: RangeSelectionMode.toggledOn,
                    onDaySelected: (selectedDay, focusedDay) {
                      setState(() {
                        _selectedDay = selectedDay;
                        _focusedDay = focusedDay;
                      });
                    },
                    onPageChanged: (focusedDay) {
                      _focusedDay = focusedDay;
                    },
                    eventLoader: _eventsForDay,
                    calendarStyle: CalendarStyle(
                      markersMaxCount: 3,
                      todayDecoration: BoxDecoration(
                        color: Color.lerp(scheme.tertiary, Colors.black, 0.35)!,
                        shape: BoxShape.circle,
                      ),
                      selectedDecoration: BoxDecoration(
                        color: Color.lerp(scheme.primary, Colors.black, 0.25)!,
                        shape: BoxShape.circle,
                      ),
                      markerDecoration: const BoxDecoration(
                        color: Color.fromARGB(242, 255, 153, 0),
                        shape: BoxShape.circle,
                      ),
                      rangeHighlightColor: scheme.primary.withValues(
                        alpha: 0.22,
                      ),
                      withinRangeDecoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.22),
                        shape: BoxShape.circle,
                      ),
                    ),
                    headerStyle: const HeaderStyle(
                      formatButtonVisible: false,
                      titleCentered: true,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (_loading) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '載入中…',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 10),
                        const LinearProgressIndicator(),
                        const SizedBox(height: 12),
                        if (_fetchProgress != null) ...[
                          Text('頁數：第 ${_fetchProgress!.pageIndex} 頁'),
                          Text(
                            '已讀取：${_fetchProgress!.totalEvents} 筆（逾時：${_fetchProgress!.expiredEvents}）',
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            '讀取：',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          ..._fetchProgress!.recentTitles.reversed
                              .take(5)
                              .map(
                                (t) => Text(
                                  '• $t',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                        ] else ...[
                          const Text('正在連線並解析活動資料…'),
                        ],
                      ],
                    ),
                  ),
                ),
              ] else if (_error != null) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '載入失敗',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(_friendlyLoadErrorMessage(_error!)),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: () => _load(force: true),
                          icon: const Icon(Icons.refresh),
                          label: const Text('再試一次'),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else ...[
                _buildSelectedDaySection(),
              ],
              const SizedBox(height: 12),
              Text(
                '資料來源：iact.nfu.edu.tw\n目前共解析到 ${_events.length} 筆活動',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showTeamDialog() async {
    const members = <({String name, String id})>[
      (name: '吳彥徵', id: '41043115'),
      (name: '吳佩儒', id: '41143201'),
      (name: '黃安可', id: '41243243'),
      (name: '劉綜騏', id: '41330247'),
    ];

    await showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('組別：永和豆漿'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text('組員', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                for (final m in members)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.person),
                    title: Text(m.name),
                    subtitle: Text(m.id),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('關閉'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showRankDialog() async {
    final now = DateTime.now();

    final byApplied = _events.where((e) => e.appliedCount != null).toList()
      ..sort((a, b) => (b.appliedCount ?? 0).compareTo(a.appliedCount ?? 0));
    final topApplied = byApplied.take(5).toList();

    bool canApply(IactEvent e) {
      final status = (e.status ?? '').trim();
      if (status.contains('已逾時') || status.contains('報名已逾時')) return false;

      final applied = e.appliedCount;
      final limit = e.limitCount;
      if (applied != null && limit != null && applied >= limit) return false;

      final applyStart = e.applyStart;
      final applyEnd = e.applyEnd;
      if (applyEnd != null && !applyEnd.isAfter(now)) return false;
      if (applyStart != null && applyStart.isAfter(now)) return false;
      return true;
    }

    final nearestApplyable = _events.where(canApply).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    final nearest = nearestApplyable.take(5).toList();

    final byApplyRate =
        _events
            .where(
              (e) =>
                  canApply(e) &&
                  (e.appliedCount != null) &&
                  (e.limitCount != null) &&
                  e.limitCount! > 0,
            )
            .toList()
          ..sort((a, b) {
            final ar = (a.appliedCount! / a.limitCount!);
            final br = (b.appliedCount! / b.limitCount!);
            final c = br.compareTo(ar);
            if (c != 0) return c;
            return a.start.compareTo(b.start);
          });
    final topRate = byApplyRate.take(5).toList();

    await showDialog<void>(
      context: context,
      builder: (context) {
        Widget sectionTitle(String text) => Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 6),
          child: Text(
            text,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        );

        Widget eventTile(IactEvent e, {String? trailing}) {
          return ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              '${_dayFmt.format(e.start)} ${_timeFmt.format(e.start)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: trailing == null ? null : Text(trailing),
            onTap: () async {
              Navigator.of(context).pop();
              if (!mounted) return;
              await _openEvent(e);
            },
          );
        }

        return AlertDialog(
          title: const Text('活動排行'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  sectionTitle('最多人報名（前 5 名）'),
                  if (topApplied.isEmpty)
                    const Text('目前沒有可用的報名人數資料。')
                  else
                    for (var i = 0; i < topApplied.length; i++)
                      eventTile(
                        topApplied[i],
                        trailing: '#${i + 1}  ${topApplied[i].appliedCount} 人',
                      ),
                  const Divider(height: 22),
                  sectionTitle('報名率最高且還可以報名（前 5 名）'),
                  if (topRate.isEmpty)
                    const Text('目前沒有符合條件的活動。')
                  else
                    for (var i = 0; i < topRate.length; i++)
                      eventTile(
                        topRate[i],
                        trailing:
                            '${(((topRate[i].appliedCount! / topRate[i].limitCount!) * 100).clamp(0, 9999)).toStringAsFixed(0)}%  (${topRate[i].appliedCount}/${topRate[i].limitCount})',
                      ),
                  const Divider(height: 22),
                  sectionTitle('最近期且還可以報名（前 5 名）'),
                  if (nearest.isEmpty)
                    const Text('目前沒有符合條件的活動。')
                  else
                    for (final e in nearest) eventTile(e),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('關閉'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSelectedDaySection() {
    final selected = _selectedDay ?? DateTime.now();
    final events = _eventsForDay(selected);
    final scheme = Theme.of(context).colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_dayFmt.format(selected)} 活動 -${events.length}',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            if (events.isEmpty)
              const Text('這一天看起來沒有活動喔')
            else
              ...events.map((e) {
                final selected = _selectedEventUrl == e.url;
                return Card(
                  margin: const EdgeInsets.only(top: 10),
                  color: selected
                      ? scheme.primaryContainer.withValues(alpha: 0.22)
                      : null,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    selected: selected,
                    title: Text(
                      e.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? scheme.onPrimaryContainer
                            : scheme.onSurface,
                      ),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: _EventMetaView(event: e),
                    ),
                    trailing: IconButton.filledTonal(
                      onPressed: () => _openEvent(e),
                      icon: const Icon(Icons.more_horiz),
                      tooltip: '更多',
                    ),
                    onTap: () => _selectEvent(e),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  String _eventSubtitle(IactEvent e) {
    final parts = <String>[];

    final startDate = DateTime(e.start.year, e.start.month, e.start.day);
    final endDate = DateTime(e.end.year, e.end.month, e.end.day);
    final days = endDate.difference(startDate).inDays + 1;

    parts.add('日期：${_dayFmt.format(startDate)} ～ ${_dayFmt.format(endDate)}');
    parts.add('時間：${_timeFmt.format(e.start)} ～ ${_timeFmt.format(e.end)}');
    parts.add('天數：$days 天');
    // if (e.category != null) parts.add(e.category!);
    if (e.audience != null) parts.add('對象：${e.audience}');
    if (e.status != null) parts.add('狀態：${e.status}');

    // 每段說明用換行顯示
    return parts.join('\n');
  }

  IactEvent? _selectedEvent() {
    final url = _selectedEventUrl;
    if (url == null) return null;
    for (final e in _events) {
      if (e.url == url) return e;
    }
    return null;
  }

  DateTime? _selectedEventRangeStart() {
    final e = _selectedEvent();
    if (e == null) return null;
    return DateTime(e.start.year, e.start.month, e.start.day);
  }

  DateTime? _selectedEventRangeEnd() {
    final e = _selectedEvent();
    if (e == null) return null;
    return DateTime(e.end.year, e.end.month, e.end.day);
  }
}

class _FilterMenu extends StatefulWidget {
  const _FilterMenu({
    required this.initial,
    required this.onReset,
    required this.onApply,
  });

  final IactFilters initial;
  final VoidCallback onReset;
  final ValueChanged<IactFilters> onApply;

  @override
  State<_FilterMenu> createState() => _FilterMenuState();
}

class _FilterMenuState extends State<_FilterMenu> {
  late IactFilters _local = widget.initial;

  @override
  void didUpdateWidget(covariant _FilterMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initial != widget.initial) {
      _local = widget.initial;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    Widget tile({
      required bool value,
      required ValueChanged<bool?> onChanged,
      required String title,
      required String subtitle,
    }) {
      return CheckboxListTile(
        dense: true,
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        value: value,
        onChanged: onChanged,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle),
      );
    }

    return ConstrainedBox(
      constraints: const BoxConstraints.tightFor(width: 320),
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(Icons.tune, size: 18),
                  const SizedBox(width: 8),
                  const Text(
                    '篩選',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () {
                      setState(() => _local = IactFilters.defaults);
                      widget.onReset();
                    },
                    child: const Text('重製'),
                  ),
                ],
              ),
              const Divider(height: 8),
              tile(
                value: _local.onlyNotFull,
                onChanged: (v) => setState(
                  () => _local = _local.copyWith(onlyNotFull: v ?? true),
                ),
                title: '報名人數未滿',
                subtitle: '只顯示未額滿的活動',
              ),
              tile(
                value: _local.onlyInApplyTime,
                onChanged: (v) => setState(
                  () => _local = _local.copyWith(onlyInApplyTime: v ?? true),
                ),
                title: '尚未截止的報名',
                subtitle: '取消勾選可顯示最多 30 筆逾時',
              ),
              tile(
                value: _local.onlyInEventTime,
                onChanged: (v) => setState(
                  () => _local = _local.copyWith(onlyInEventTime: v ?? true),
                ),
                title: '活動時間內',
                subtitle: '活動尚未結束（結束時間在現在之後）',
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () => widget.onApply(_local),
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.primary,
                        foregroundColor: scheme.onPrimary,
                      ),
                      child: const Text('套用'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EventMetaView extends StatelessWidget {
  const _EventMetaView({required this.event});

  final IactEvent event;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dayFmt = DateFormat('yyyy-MM-dd');
    final timeFmt = DateFormat('HH:mm');
    final now = DateTime.now();

    final startDate = DateTime(
      event.start.year,
      event.start.month,
      event.start.day,
    );
    final endDate = DateTime(event.end.year, event.end.month, event.end.day);
    final days = endDate.difference(startDate).inDays + 1;

    final applyEnd = event.applyEnd;
    final applied = event.appliedCount;
    final limit = event.limitCount;
    final remaining = (applied != null && limit != null)
        ? (limit - applied)
        : null;

    Color statusColor() {
      final s = (event.status ?? '').trim();
      if (s.contains('熱烈報名中')) return Colors.green;
      if (s.contains('已逾時') || s.contains('報名已逾時')) return Colors.red;
      return scheme.secondary;
    }

    Widget pill({
      required String text,
      required Color fg,
      Color? bg,
      Color? border,
    }) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg ?? scheme.surfaceContainerHighest.withValues(alpha: 0.55),
          border: border == null ? null : Border.all(color: border),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(text, style: TextStyle(fontSize: 12.5, color: fg)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            pill(
              text:
                  '日期：${dayFmt.format(startDate)} ～ ${dayFmt.format(endDate)}（共 $days 天）',
              fg: scheme.onSurface.withValues(alpha: 0.92),
            ),
            pill(
              text:
                  '時間：${timeFmt.format(event.start)} ～ ${timeFmt.format(event.end)}',
              fg: scheme.onSurface.withValues(alpha: 0.92),
            ),
            if ((event.audience ?? '').trim().isNotEmpty)
              pill(
                text: '對象：${event.audience}',
                fg: scheme.onSurface.withValues(alpha: 0.92),
              ),

            // 警示：報名快截止（< 2 天）或快額滿
            if (applyEnd != null)
              () {
                final d = applyEnd.difference(now);
                if (d.isNegative) return const SizedBox.shrink();
                if (d <= const Duration(days: 2)) {
                  final hours = d.inHours;
                  final text = hours <= 48 ? '報名即將截止：剩餘 ${hours} 小時' : '報名即將截止';
                  return pill(
                    text: text,
                    fg: Colors.amberAccent,
                    bg: Colors.amber.withValues(alpha: 0.14),
                    border: Colors.amber.withValues(alpha: 0.55),
                  );
                }
                return const SizedBox.shrink();
              }(),
            if (remaining != null && limit != null)
              () {
                final threshold = (limit * 0.1).ceil().clamp(1, 9999);
                final nearFull = remaining <= (threshold < 3 ? 3 : threshold);
                if (!nearFull) return const SizedBox.shrink();
                return pill(
                  text: remaining <= 0 ? '即將額滿' : '快額滿：剩餘 $remaining 名',
                  fg: Colors.orangeAccent,
                  bg: Colors.orange.withValues(alpha: 0.14),
                  border: Colors.orange.withValues(alpha: 0.55),
                );
              }(),
            if ((event.status ?? '').trim().isNotEmpty) ...[
              pill(
                text: '狀態：${event.status}',
                fg: statusColor(),
                bg: statusColor().withValues(alpha: 0.16),
                border: statusColor().withValues(alpha: 0.55),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
