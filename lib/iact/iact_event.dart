class IactEvent {
  const IactEvent({
    required this.title,
    required this.start,
    required this.end,
    required this.url,
    this.category,
    this.audience,
    this.status,
    this.applyStart,
    this.applyEnd,
    this.appliedCount,
    this.limitCount,
  });

  final String title;
  final DateTime start;
  final DateTime end;
  final Uri url;
  final String? category;
  final String? audience;
  final String? status;
  final DateTime? applyStart;
  final DateTime? applyEnd;
  final int? appliedCount;
  final int? limitCount;

  DateTime get startDate => DateTime(start.year, start.month, start.day);
  DateTime get endDate => DateTime(end.year, end.month, end.day);

  Map<String, Object?> toJson() => <String, Object?>{
        'title': title,
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
        'url': url.toString(),
        'category': category,
        'audience': audience,
        'status': status,
        'applyStart': applyStart?.toIso8601String(),
        'applyEnd': applyEnd?.toIso8601String(),
        'appliedCount': appliedCount,
        'limitCount': limitCount,
      };

  static IactEvent? fromJson(Object? json) {
    if (json is! Map) return null;
    final title = json['title'] as String?;
    final startStr = json['start'] as String?;
    final endStr = json['end'] as String?;
    final urlStr = json['url'] as String?;
    if (title == null || startStr == null || endStr == null || urlStr == null) return null;

    final start = DateTime.tryParse(startStr);
    final end = DateTime.tryParse(endStr);
    final url = Uri.tryParse(urlStr);
    if (start == null || end == null || url == null) return null;

    final applyStartStr = json['applyStart'] as String?;
    final applyEndStr = json['applyEnd'] as String?;
    final applyStart = applyStartStr == null ? null : DateTime.tryParse(applyStartStr);
    final applyEnd = applyEndStr == null ? null : DateTime.tryParse(applyEndStr);

    return IactEvent(
      title: title,
      start: start,
      end: end,
      url: url,
      category: json['category'] as String?,
      audience: json['audience'] as String?,
      status: json['status'] as String?,
      applyStart: applyStart,
      applyEnd: applyEnd,
      appliedCount: json['appliedCount'] is int ? json['appliedCount'] as int : int.tryParse('${json['appliedCount']}'),
      limitCount: json['limitCount'] is int ? json['limitCount'] as int : int.tryParse('${json['limitCount']}'),
    );
  }
}
