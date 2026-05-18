import 'package:flutter_test/flutter_test.dart';
import 'package:system_design/iact/iact_parser.dart';

void main() {
  test('IactParser parses a list-group-item event', () {
    const sample = r'''
<!DOCTYPE html>
<html lang="zh-Hant-TW">
<body>
  <div class="list-group-item">
    <h5 class="list-group-item-heading"><b>【智慧學苑】安卓手機程式設計速成 </b></h5>
    <p class="list-group-item-text">
      <span>活動期間(起):</span>2026-05-23 09:00<br>
      <span>活動期間(迄):</span>2026-05-24 16:00<br>
      <span style="font-size:small;color:green;">(熱烈報名中)</span>
    </p>
    <a class="btn btn-secondary mt-2" href="activities/actinfo/6e94412924bc31e94efec08019f08286">報名</a>
  </div>
</body>
</html>
''';

    final parser = IactParser();
    final events = parser.parseHomePage(sample);
    expect(events, hasLength(1));
    expect(events.single.title, contains('安卓手機程式設計速成'));
    expect(events.single.start.year, 2026);
    expect(events.single.start.month, 5);
    expect(events.single.start.day, 23);
    expect(events.single.url.toString(), startsWith('https://iact.nfu.edu.tw/activities/actinfo/'));
  });

  test('IactParser parses detail page fields', () {
    const detailHtml = r'''
<!DOCTYPE html>
<html lang="zh-Hant-TW">
<head><title>【智慧學苑】安卓手機程式設計速成</title></head>
<body>
  <div class="panel-heading">主題：【智慧學苑】安卓手機程式設計速成</div>
  <div class="text"><h4><strong>舉辦期間</strong></h4>
    <p>起: 2026-05-23 09:00<br>迄: 2026-05-24 16:00</p>
  </div>
  <div class="text"><h4><strong>報名期間</strong></h4>
    <p>起: 2026-05-14 16:00<br>迄: 2026-05-21 12:00</p>
  </div>
  <div class="text"><h4><strong>活動地點</strong></h4>
    <p>智慧學苑 綜合二館B1</p>
  </div>
  <div class="text"><h4><strong>報名資訊</strong></h4>
    <p>已報名人數 : 4 人<br>報名人數上限 : 15人</p>
  </div>
  <table>
    <tr>
      <td class="titlecolor"><h5><b class="arial">內容說明</b></h5></td>
      <td>這是一段活動詳細內容，用來測試 parser 能抓到描述文字。</td>
    </tr>
  </table>
  <div>footer...</div>
</body>
</html>
''';

    final parser = IactParser();
    final detail = parser.parseDetailPage(
      detailHtml,
      url: Uri.parse('https://iact.nfu.edu.tw/activities/actinfo/xxx'),
    );
    expect(detail, isNotNull);
    expect(detail!.eventStart.year, 2026);
    expect(detail.eventStart.month, 5);
    expect(detail.eventStart.day, 23);
    expect(detail.applyStart, isNotNull);
    expect(detail.location, contains('智慧學苑'));
    expect(detail.appliedCount, 4);
    expect(detail.limitCount, 15);
    expect(detail.sections.map((e) => e.title).join(','), contains('內容說明'));
    expect(detail.sections.map((e) => e.text).join('\n'), contains('活動詳細內容'));
  });
}
