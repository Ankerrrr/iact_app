import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import 'iact_event.dart';
import 'iact_event_detail.dart';
import 'iact_repository.dart';

class IactDetailPage extends StatefulWidget {
  const IactDetailPage({
    super.key,
    required this.url,
    this.seed,
    IactRepository? repository,
  }) : _repository = repository;

  final Uri url;
  final IactEvent? seed;
  final IactRepository? _repository;

  @override
  State<IactDetailPage> createState() => _IactDetailPageState();
}

class _IactDetailPageState extends State<IactDetailPage> {
  late final IactRepository _repo = widget._repository ?? IactRepository();
  final DateFormat _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

  bool _loading = true;
  String? _error;
  IactEventDetail? _detail;
  bool _openedExternalFromButton = false;
  bool _postReturnPromptShown = false;
  late final _LifecycleObserver _lifecycleObserver = _LifecycleObserver(
    onResumed: _handleResumed,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(_lifecycleObserver);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_lifecycleObserver);
    if (widget._repository == null) _repo.dispose();
    super.dispose();
  }

  Future<void> _handleResumed() async {
    if (!mounted) return;
    if (!_openedExternalFromButton || _postReturnPromptShown) return;
    final detail = _detail;
    if (detail == null) return;

    final now = DateTime.now();
    if (!detail.eventStart.isAfter(now)) return;

    _postReturnPromptShown = true;

    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('報名完了嗎？'),
        content: const Text('要不要將活動當日設定到 Google 日曆內呢？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('不用'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('加入'),
          ),
        ],
      ),
    );

    if (!mounted || ok != true) return;
    await _addEventToGoogleCalendar(detail);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      // 依需求：每次進入詳細頁都重新抓一次最新資訊
      final detail = await _repo.fetchEventDetail(
        widget.url,
        forceRefresh: true,
      );
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _openExternal() async {
    await launchUrl(widget.url, mode: LaunchMode.externalApplication);
  }

  Future<void> _addToGoogleCalendar(IactEventDetail detail) async {
    // 依需求：
    // - 標題：報名 : 活動名稱
    // - 通知時間：報名時間前 30 分鐘
    //
    // Google Calendar 的 TEMPLATE URL 無法直接指定提醒(VALARM)；
    // 依需求：事件時間要等於「報名開始時間」本身，但提醒仍希望是前 30 分鐘。
    // 因此此處保留正確時間，並在 details 提示使用者將提醒設為 30 分鐘前。
    final applyStart = detail.applyStart ?? detail.eventStart;
    final startAt = applyStart;
    final endAt = applyStart.add(const Duration(minutes: 15));
    final localFmt = DateFormat("yyyyMMdd'T'HHmmss");
    final start = localFmt.format(startAt);
    final end = localFmt.format(endAt);

    final uri = Uri.https('calendar.google.com', '/calendar/render', <
      String,
      String
    >{
      'action': 'TEMPLATE',
      'text': '報名 : ${detail.title}',
      'dates': '$start/$end',
      'ctz': 'Asia/Taipei',
      'trp': 'true',
      if ((detail.location ?? '').trim().isNotEmpty)
        'location': detail.location!.trim(),
      'details':
          '報名開始：${DateFormat('yyyy-MM-dd HH:mm').format(applyStart)}\n請將提醒設為「前 30 分鐘」\n活動連結：${detail.url}',
    });

    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _addEventToGoogleCalendar(IactEventDetail detail) async {
    final localFmt = DateFormat("yyyyMMdd'T'HHmmss");
    final start = localFmt.format(detail.eventStart);
    final end = localFmt.format(detail.eventEnd);

    final uri =
        Uri.https('calendar.google.com', '/calendar/render', <String, String>{
          'action': 'TEMPLATE',
          'text': '活動 : ${detail.title}',
          'dates': '$start/$end',
          'ctz': 'Asia/Taipei',
          'trp': 'true',
          if ((detail.location ?? '').trim().isNotEmpty)
            'location': detail.location!.trim(),
          'details': '活動連結：${detail.url}',
        });

    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('活動詳情'),
        actions: [
          IconButton(
            tooltip: '重新整理',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _ErrorView(error: _error!, onRetry: _load)
          : _DetailView(
              detail: _detail!,
              dtFmt: _dtFmt,
              onOpenExternal: _openExternal,
              onAddToGoogleCalendar: _addToGoogleCalendar,
              onAddEventToGoogleCalendar: _addEventToGoogleCalendar,
              onMarkOpenedExternal: () {
                _openedExternalFromButton = true;
                _postReturnPromptShown = false;
              },
            ),
    );
  }
}

class _LifecycleObserver with WidgetsBindingObserver {
  _LifecycleObserver({required this.onResumed});

  final Future<void> Function() onResumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(onResumed());
    }
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error, required this.onRetry});

  final String error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          '載入失敗',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(error),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: const Text('再試一次'),
        ),
      ],
    );
  }
}

class _DetailView extends StatelessWidget {
  const _DetailView({
    required this.detail,
    required this.dtFmt,
    required this.onOpenExternal,
    required this.onAddToGoogleCalendar,
    required this.onAddEventToGoogleCalendar,
    required this.onMarkOpenedExternal,
  });

  final IactEventDetail detail;
  final DateFormat dtFmt;
  final Future<void> Function() onOpenExternal;
  final Future<void> Function(IactEventDetail detail) onAddToGoogleCalendar;
  final Future<void> Function(IactEventDetail detail)
  onAddEventToGoogleCalendar;
  final VoidCallback onMarkOpenedExternal;

  @override
  Widget build(BuildContext context) {
    final sections = detail.sections;
    final dateFmt = DateFormat('yyyy-MM-dd');
    final now = DateTime.now();
    // 若解析不到 applyStart，則以「活動尚未開始」作為保守判斷，仍提示加入提醒
    final notOpenYet = detail.applyStart != null
        ? now.isBefore(detail.applyStart!)
        : now.isBefore(detail.eventStart);
    final eventInFuture = detail.eventStart.isAfter(now);
    final applyStartText = detail.applyStart == null
        ? null
        : DateFormat('yyyy-MM-dd HH:mm').format(detail.applyStart!);

    final startDate = DateTime(
      detail.eventStart.year,
      detail.eventStart.month,
      detail.eventStart.day,
    );
    final endDate = DateTime(
      detail.eventEnd.year,
      detail.eventEnd.month,
      detail.eventEnd.day,
    );
    final days = endDate.difference(startDate).inDays + 1;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(detail.title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () async {
                  // 未開放報名：先詢問是否要加入 Google 日曆提醒
                  if (notOpenYet) {
                    final ok = await showDialog<bool>(
                      context: context,
                      barrierDismissible: false,
                      builder: (ctx) => AlertDialog(
                        title: const Text('新增提醒？'),
                        content: Text('此活動尚未開始報名，是否要加入 Google 日曆提醒？'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('不用'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('加入'),
                          ),
                        ],
                      ),
                    );

                    if (ok == true) {
                      await onAddToGoogleCalendar(detail);
                    }
                  }

                  onMarkOpenedExternal();
                  await onOpenExternal();
                },
                icon: const Icon(Icons.open_in_new),
                label: const Text('連結到網頁'),
              ),
            ),
          ],
        ),
        if (eventInFuture) ...[
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: () => onAddEventToGoogleCalendar(detail),
              icon: const Icon(Icons.event_available),
              label: const Text('加入到日曆'),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Text(
          '${dateFmt.format(startDate)} ～ ${dateFmt.format(endDate)}（共 $days 天）',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        _InfoCard(
          title: '舉辦期間',
          child: Text(
            '${dtFmt.format(detail.eventStart)}\n${dtFmt.format(detail.eventEnd)}',
          ),
        ),
        const SizedBox(height: 12),
        _InfoCard(
          title: '報名期間',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                (detail.applyStart == null || detail.applyEnd == null)
                    ? '（無資料）'
                    : '${dtFmt.format(detail.applyStart!)}\n${dtFmt.format(detail.applyEnd!)}',
              ),
              if (notOpenYet) ...[
                const SizedBox(height: 10),
                const Text(
                  '尚未開始報名',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: () => onAddToGoogleCalendar(detail),
                    icon: const Icon(Icons.event_available),
                    label: const Text('加入 Google 日曆'),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _InfoCard(title: '活動地點', child: Text(detail.location ?? '（無資料）')),
        const SizedBox(height: 12),
        _InfoCard(
          title: '報名資訊',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('已報名人數：${detail.appliedCount?.toString() ?? '（無資料）'}'),
              Text('人數上限：${detail.limitCount?.toString() ?? '（無資料）'}'),
              const SizedBox(height: 6),
              if (detail.appliedCount != null && detail.limitCount != null)
                Text(
                  detail.isFull ? '狀態：額滿' : '狀態：尚未額滿',
                  style: TextStyle(
                    color: detail.isFull ? Colors.red : Colors.green,
                  ),
                )
              else if (detail.status != null)
                Text('狀態：${detail.status}'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _InfoCard(
          title: '活動詳情',
          child: sections.isEmpty
              ? const SelectableText('（無資料）')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final s in sections) ...[
                      Text(
                        s.title,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      SelectableText(s.text),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
        ),
        const SizedBox(height: 12),
        Text('來源：${detail.url}', style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }
}
