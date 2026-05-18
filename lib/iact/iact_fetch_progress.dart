class IactFetchProgress {
  const IactFetchProgress({
    required this.pageIndex,
    required this.pageUrl,
    required this.totalEvents,
    required this.expiredEvents,
    required this.recentTitles,
  });

  final int pageIndex;
  final String pageUrl;
  final int totalEvents;
  final int expiredEvents;
  final List<String> recentTitles;
}

