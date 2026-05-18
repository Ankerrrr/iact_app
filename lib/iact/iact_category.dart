enum IactCategory {
  activities(
    label: '一般活動報名',
    path: '/activities',
  ),
  courses(
    label: '適性學習彈性課程報名',
    path: '/courses',
  ),
  sports(
    label: '體育競賽報名',
    path: '/sports',
  );

  const IactCategory({required this.label, required this.path});

  final String label;
  final String path;
}

