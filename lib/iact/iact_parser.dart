import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import 'iact_event.dart';
import 'iact_event_detail.dart';

class IactParser {
  static final RegExp _startRe = RegExp(
    r'活動期間\(起\)\s*:\s*([0-9]{4}-[0-9]{2}-[0-9]{2}\s+[0-9]{2}:[0-9]{2})',
  );
  static final RegExp _endRe = RegExp(
    r'活動期間\(迄\)\s*:\s*([0-9]{4}-[0-9]{2}-[0-9]{2}\s+[0-9]{2}:[0-9]{2})',
  );

  List<IactEvent> parseHomePage(String htmlText, {Uri? baseUrl}) {
    final doc = html.parse(htmlText);
    return _parseFromDocument(doc, baseUrl: baseUrl);
  }

  List<IactEvent> parseListPage(String htmlText, {Uri? baseUrl}) {
    final doc = html.parse(htmlText);
    return _parseFromDocument(doc, baseUrl: baseUrl);
  }

  Uri? parseNextPageUrl(String htmlText, {required Uri baseUrl}) {
    final doc = html.parse(htmlText);

    Element? a = doc.querySelector('a[rel="next"]') ?? doc.querySelector('li.page-item.next a');

    a ??= doc.querySelectorAll('a').cast<Element?>().firstWhere(
          (e) {
            final t = e?.text.trim();
            if (t == null || t.isEmpty) return false;
            return t.contains('下一頁') || t.toLowerCase() == 'next' || t == '>' || t == '»';
          },
          orElse: () => null,
        );

    final href = a?.attributes['href'];
    if (href == null || href.trim().isEmpty) return null;
    return baseUrl.resolve(href.trim());
  }

  IactEventDetail? parseDetailPage(String htmlText, {required Uri url}) {
    final doc = html.parse(htmlText);
    doc.querySelectorAll('script,style,noscript').forEach((e) => e.remove());
    final bodyText = doc.body?.text ?? '';

    final title = _extractDetailTitle(doc);

    final eventPeriodText = _findSectionText(doc, '舉辦期間') ?? bodyText;
    final eventStart = _extractDateTime(eventPeriodText, [
      RegExp(r'起\s*[:：]\s*([0-9]{4}-[0-9]{2}-[0-9]{2}\s+[0-9]{2}:[0-9]{2})'),
      RegExp(r'活動期間\(起\)\s*:\s*([0-9]{4}-[0-9]{2}-[0-9]{2}\s+[0-9]{2}:[0-9]{2})'),
    ]);
    final eventEnd = _extractDateTime(eventPeriodText, [
      RegExp(r'迄\s*[:：]\s*([0-9]{4}-[0-9]{2}-[0-9]{2}\s+[0-9]{2}:[0-9]{2})'),
      RegExp(r'活動期間\(迄\)\s*:\s*([0-9]{4}-[0-9]{2}-[0-9]{2}\s+[0-9]{2}:[0-9]{2})'),
    ]);
    if (eventStart == null || eventEnd == null) return null;

    final applyPeriodText = _findSectionText(doc, '報名期間') ?? bodyText;
    final applyStart = _extractDateTime(applyPeriodText, [
      RegExp(r'起\s*[:：]\s*([0-9]{4}-[0-9]{2}-[0-9]{2}\s+[0-9]{2}:[0-9]{2})'),
      RegExp(r'報名期間\(起\)\s*:\s*([0-9]{4}-[0-9]{2}-[0-9]{2}\s+[0-9]{2}:[0-9]{2})'),
    ]);
    final applyEnd = _extractDateTime(applyPeriodText, [
      RegExp(r'迄\s*[:：]\s*([0-9]{4}-[0-9]{2}-[0-9]{2}\s+[0-9]{2}:[0-9]{2})'),
      RegExp(r'報名期間\(迄\)\s*:\s*([0-9]{4}-[0-9]{2}-[0-9]{2}\s+[0-9]{2}:[0-9]{2})'),
    ]);

    final location = _findSectionText(doc, '活動地點') ?? _extractAfterLabel(bodyText, ['活動地點', '上課地點', '地點']);

    final enrollInfoText = _findSectionText(doc, '報名資訊') ?? bodyText;
    final appliedCount = _extractInt(enrollInfoText, ['已報名人數', '報名人數']);
    final limitCount = _extractInt(enrollInfoText, ['報名人數上限', '人數上限']);

    final status = _extractStatusText(enrollInfoText) ?? _extractStatusText(bodyText);

    final sections = _extractDetailSections(doc);

    return IactEventDetail(
      title: (title == null || title.isEmpty) ? '活動' : title,
      url: url,
      eventStart: eventStart,
      eventEnd: eventEnd,
      applyStart: applyStart,
      applyEnd: applyEnd,
      location: location,
      appliedCount: appliedCount,
      limitCount: limitCount,
      status: status,
      sections: sections,
    );
  }

  List<IactEvent> _parseFromDocument(Document doc, {Uri? baseUrl}) {
    // List pages like /activities use a table instead of .list-group-item.
    final tableRows = doc.querySelectorAll('#content_table tbody tr');
    if (tableRows.isNotEmpty) {
      return _parseFromTableRows(tableRows, baseUrl: baseUrl);
    }

    final items = doc.querySelectorAll('.list-group-item');
    if (items.isNotEmpty) {
      return _parseFromListGroupItems(items, baseUrl: baseUrl);
    }

    return const [];
  }

  List<IactEvent> _parseFromListGroupItems(List<Element> items, {Uri? baseUrl}) {
    final events = <IactEvent>[];
    for (final item in items) {
      final title = item.querySelector('h5.list-group-item-heading b')?.text.trim() ??
          item.querySelector('h5.list-group-item-heading')?.text.trim();
      if (title == null || title.isEmpty) continue;

      final timeText = item.querySelector('.list-group-item-text')?.text ?? item.text;
      final startStr = _startRe.firstMatch(timeText)?.group(1);
      final endStr = _endRe.firstMatch(timeText)?.group(1);
      if (startStr == null || endStr == null) continue;

      final start = _parseTaipeiLocalDateTime(startStr);
      final end = _parseTaipeiLocalDateTime(endStr);
      if (start == null || end == null) continue;

      final category = item.querySelector('.badge.badge-pill.badge-info')?.text.trim();
      final audienceRaw = item.querySelector('.badge.badge-warning')?.text.trim();
      final audience = audienceRaw?.replaceFirst('開放對象：', '').trim();

      final status = _extractStatus(item);

      final href = item.querySelector('a.btn')?.attributes['href'];
      final url = _resolveUrl(href, baseUrl);
      if (url == null) continue;

      events.add(
        IactEvent(
          title: title,
          start: start,
          end: end,
          url: url,
          category: category?.isEmpty == true ? null : category,
          audience: audience?.isEmpty == true ? null : audience,
          status: status,
        ),
      );
    }
    return events;
  }

  List<IactEvent> _parseFromTableRows(List<Element> rows, {Uri? baseUrl}) {
    final events = <IactEvent>[];

    final startRe = RegExp(
      r'起[：:]\s*([0-9]{4}-[0-9]{2}-[0-9]{2}\s+[0-9]{2}:[0-9]{2})',
    );
    final endRe = RegExp(
      r'迄[：:]\s*([0-9]{4}-[0-9]{2}-[0-9]{2}\s+[0-9]{2}:[0-9]{2})',
    );

    for (final row in rows) {
      final titleAnchor = row.querySelector('a[href*="actinfo"] strong') ?? row.querySelector('a[href*="actinfo"]');
      final title = titleAnchor?.text.trim();
      if (title == null || title.isEmpty) continue;

      final href = row.querySelector('a[href*="actinfo"]')?.attributes['href'];
      final url = _resolveUrl(href, baseUrl);
      if (url == null) continue;

      final tds = row.querySelectorAll('td');
      String periodText = row.text;
      if (tds.isNotEmpty) {
        // activities: [主題, 舉辦期間, ...]
        // sports: [類型, 主題, 舉辦期間, ...]
        // find the cell that contains 起：/迄：
        final candidate = tds.map((e) => e.text).firstWhere(
              (t) => t.contains('起：') || t.contains('起:'),
              orElse: () => '',
            );
        if (candidate.isNotEmpty) periodText = candidate;
      }
      final startStr = startRe.firstMatch(periodText)?.group(1);
      final endStr = endRe.firstMatch(periodText)?.group(1);
      if (startStr == null || endStr == null) continue;

      final start = _parseTaipeiLocalDateTime(startStr);
      final end = _parseTaipeiLocalDateTime(endStr);
      if (start == null || end == null) continue;

      final category = row.querySelector('.badge.badge-pill.badge-info')?.text.trim();
      final audienceRaw = row.querySelector('.badge.badge-warning')?.text.trim();
      final audience = audienceRaw
          ?.replaceFirst('參加對象：', '')
          .replaceFirst('開放對象：', '')
          .trim();

      final status = RegExp(r'\(([^)]+)\)').firstMatch(periodText)?.group(1)?.trim();

      events.add(
        IactEvent(
          title: title,
          start: start,
          end: end,
          url: url,
          category: category?.isEmpty == true ? null : category,
          audience: audience?.isEmpty == true ? null : audience,
          status: status,
        ),
      );
    }

    return events;
  }

  String? _extractStatus(Element item) {
    final statusEl = item.querySelector('.list-group-item-text span[style*="color"]');
    final fromSpan = statusEl?.text.trim();
    if (fromSpan != null && fromSpan.isNotEmpty) {
      return fromSpan.replaceAll('(', '').replaceAll(')', '').trim();
    }

    final text = item.querySelector('.list-group-item-text')?.text ?? '';
    final m = RegExp(r'\(([^)]+)\)').firstMatch(text);
    return m?.group(1)?.trim();
  }

  DateTime? _parseTaipeiLocalDateTime(String s) {
    // Format: yyyy-MM-dd HH:mm
    final parts = s.split(' ');
    if (parts.length != 2) return null;
    final date = parts[0].split('-');
    final time = parts[1].split(':');
    if (date.length != 3 || time.length != 2) return null;
    final y = int.tryParse(date[0]);
    final mo = int.tryParse(date[1]);
    final d = int.tryParse(date[2]);
    final h = int.tryParse(time[0]);
    final mi = int.tryParse(time[1]);
    if (y == null || mo == null || d == null || h == null || mi == null) return null;
    return DateTime(y, mo, d, h, mi);
  }

  DateTime? _extractDateTime(String text, List<RegExp> patterns) {
    for (final p in patterns) {
      final m = p.firstMatch(text);
      final dt = m?.group(1);
      if (dt == null) continue;
      final parsed = _parseTaipeiLocalDateTime(dt.trim());
      if (parsed != null) return parsed;
    }
    return null;
  }

  String? _extractAfterLabel(String text, List<String> labels) {
    for (final label in labels) {
      final m = RegExp('$label\\s*[:：]\\s*([^\\n\\r]+)').firstMatch(text);
      final v = m?.group(1)?.trim();
      if (v != null && v.isNotEmpty) return v;
    }
    return null;
  }

  int? _extractInt(String text, List<String> labels) {
    for (final label in labels) {
      final m = RegExp('$label\\s*[:：]?\\s*([0-9]{1,6})').firstMatch(text);
      final v = m?.group(1);
      final i = v == null ? null : int.tryParse(v);
      if (i != null) return i;
    }
    return null;
  }

  String? _extractStatusText(String text) {
    final m = RegExp(r'狀態\s*[:：]\s*([^\n\r]+)').firstMatch(text);
    final v = m?.group(1)?.trim();
    if (v != null && v.isNotEmpty) return v;

    final inParen = RegExp(r'\(([^)]+)\)').firstMatch(text)?.group(1)?.trim();
    return inParen?.isEmpty == true ? null : inParen;
  }

  String? _extractDescription(Document doc) {
    final candidates = <Element>[];
    for (final el in doc.querySelectorAll('h1,h2,h3,h4,div,section,p')) {
      final t = el.text.trim();
      if (t.contains('活動詳情') || t.contains('活動內容') || t == '內容') {
        candidates.add(el);
      }
    }

    for (final anchor in candidates) {
      Element? cur = anchor;
      for (var i = 0; i < 3; i++) {
        cur = cur?.nextElementSibling;
        final txt = cur?.text.trim();
        if (txt != null && txt.replaceAll(RegExp(r'\s+'), '').length >= 30) return txt;
      }
    }

    return null;
  }

  String? _extractDetailTitle(Document doc) {
    final heading = doc.querySelector('.panel-heading')?.text.trim();
    if (heading != null && heading.isNotEmpty) {
      final cleaned = heading.replaceFirst(RegExp(r'^\s*主題\s*[:：]\s*'), '').trim();
      if (cleaned.isNotEmpty) return cleaned;
    }

    final crumb = doc.querySelector('.breadcrumb .active')?.text.trim();
    if (crumb != null && crumb.isNotEmpty) return crumb;

    final t = doc.querySelector('title')?.text.trim();
    return t;
  }

  String? _findSectionText(Document doc, String sectionTitle) {
    for (final strong in doc.querySelectorAll('h4 strong')) {
      final title = strong.text.trim();
      if (title == sectionTitle) {
        final container = strong.parent?.parent;
        final p = container?.querySelector('p');
        final txt = p?.text.trim();
        if (txt != null && txt.isNotEmpty) return txt;
      }
    }
    return null;
  }

  String? _extractDetailDescription(Document doc) {
    for (final row in doc.querySelectorAll('tr')) {
      final label = row.querySelector('td.titlecolor')?.text.trim();
      if (label == null || label.isEmpty) continue;
      if (label.contains('內容說明')) {
        final td = row.querySelectorAll('td').length >= 2 ? row.querySelectorAll('td')[1] : null;
        final txt = td?.text.trim();
        if (txt != null && txt.isNotEmpty) return txt;
      }
    }
    return null;
  }

  List<IactDetailSection> _extractDetailSections(Document doc) {
    final sections = <IactDetailSection>[];

    for (final row in doc.querySelectorAll('tr.font-JH')) {
      final labelTd = row.querySelector('td.titlecolor');
      final tds = row.querySelectorAll('td');
      if (labelTd == null || tds.length < 2) continue;

      final rawTitle = labelTd.text.trim();
      final title = rawTitle.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (title.isEmpty) continue;

      final valueTd = tds[1];
      final text = _normalizeBulletLines(_elementToTextWithNewlines(valueTd)).trim();
      if (text.isEmpty) continue;

      sections.add(IactDetailSection(title: title, text: text));
    }

    if (sections.isEmpty) {
      final fallback = _extractDetailDescription(doc) ??
          _extractDescription(doc) ??
          _extractAfterLabel(doc.body?.text ?? '', ['活動詳情', '內容說明', '內容', '活動內容']);
      if (fallback != null && fallback.trim().isNotEmpty) {
        sections.add(IactDetailSection(title: '內容說明', text: fallback.trim()));
      }
    }

    return sections;
  }

  String _normalizeBulletLines(String input) {
    final lines = input.split('\n');
    final cleaned = <String>[];
    for (var line in lines) {
      line = line.replaceFirst(RegExp(r'^\s*([•\u2022\u25CF\u25E6\-\*]+)\s*'), '');
      cleaned.add(line);
    }
    return cleaned.join('\n');
  }

  String _elementToTextWithNewlines(Element element) {
    final out = StringBuffer();

    void writeText(String s) {
      if (s.isEmpty) return;
      out.write(s);
    }

    void ensureNewline() {
      final v = out.toString();
      if (v.isEmpty) return;
      if (!v.endsWith('\n')) out.write('\n');
    }

    void walk(Node node) {
      if (node is Text) {
        final t = node.text;
        final normalized = t.replaceAll(RegExp(r'[ \t\r\f\v]+'), ' ');
        writeText(normalized);
        return;
      }

      if (node is! Element) return;
      final name = node.localName;
      if (name == 'br') {
        ensureNewline();
        return;
      }
      final isBlock = <String>{
        'p',
        'div',
        'section',
        'article',
        'header',
        'footer',
        'table',
        'tr',
        'td',
        'th',
        'ul',
        'ol',
        'li',
        'h1',
        'h2',
        'h3',
        'h4',
        'h5',
        'h6',
      }.contains(name);

      if (isBlock) ensureNewline();
      for (final c in node.nodes) {
        walk(c);
      }
      if (name == 'li') ensureNewline();
      if (isBlock) ensureNewline();
    }

    walk(element);

    // Cleanup: remove excessive blank lines/spaces.
    return out
        .toString()
        .replaceAll(RegExp(r'\n[ \t]+\n'), '\n\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .replaceAll(RegExp(r'[ \t]+\n'), '\n');
  }

  Uri? _resolveUrl(String? href, Uri? baseUrl) {
    if (href == null || href.trim().isEmpty) return null;
    final raw = href.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null) return null;

    if (uri.hasScheme) return uri;
    final base = baseUrl ?? Uri.parse('https://iact.nfu.edu.tw/');
    return base.resolve(raw);
  }
}
