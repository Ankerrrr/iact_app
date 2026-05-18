import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'iact_category.dart';
import 'iact_event.dart';

class IactCacheStore {
  static const _eventsPrefix = 'iact.events.';

  Future<List<IactEvent>?> loadCategoryEvents(IactCategory category) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_eventsPrefix${category.name}');
    if (raw == null || raw.trim().isEmpty) return null;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final events = <IactEvent>[];
      for (final item in decoded) {
        final e = IactEvent.fromJson(item);
        if (e != null) events.add(e);
      }
      return events;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCategoryEvents(IactCategory category, List<IactEvent> events) async {
    final prefs = await SharedPreferences.getInstance();
    final payload = jsonEncode(events.map((e) => e.toJson()).toList(growable: false));
    await prefs.setString('$_eventsPrefix${category.name}', payload);
  }
}

