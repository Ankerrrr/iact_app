class IactDetailSection {
  const IactDetailSection({required this.title, required this.text});

  final String title;
  final String text;
}

class IactEventDetail {
  const IactEventDetail({
    required this.title,
    required this.url,
    required this.eventStart,
    required this.eventEnd,
    this.applyStart,
    this.applyEnd,
    this.location,
    this.appliedCount,
    this.limitCount,
    this.status,
    this.sections = const [],
  });

  final String title;
  final Uri url;

  /// 舉辦期間
  final DateTime eventStart;
  final DateTime eventEnd;

  /// 報名期間
  final DateTime? applyStart;
  final DateTime? applyEnd;

  final String? location;

  final int? appliedCount;
  final int? limitCount;

  final String? status;
  final List<IactDetailSection> sections;

  bool get isFull {
    final applied = appliedCount;
    final limit = limitCount;
    if (applied == null || limit == null) return false;
    return applied >= limit;
  }
}
