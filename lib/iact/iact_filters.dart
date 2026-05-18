class IactFilters {
  const IactFilters({
    required this.onlyNotFull,
    required this.onlyInApplyTime,
    required this.onlyInEventTime,
  });

  final bool onlyNotFull;
  final bool onlyInApplyTime;
  final bool onlyInEventTime;

  static const defaults = IactFilters(
    onlyNotFull: true,
    onlyInApplyTime: true,
    onlyInEventTime: true,
  );

  IactFilters copyWith({
    bool? onlyNotFull,
    bool? onlyInApplyTime,
    bool? onlyInEventTime,
  }) {
    return IactFilters(
      onlyNotFull: onlyNotFull ?? this.onlyNotFull,
      onlyInApplyTime: onlyInApplyTime ?? this.onlyInApplyTime,
      onlyInEventTime: onlyInEventTime ?? this.onlyInEventTime,
    );
  }
}

