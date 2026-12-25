import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

class HistoryEntry {
  final String toolId;
  final String toolName;
  final String detail;
  final int at;
  HistoryEntry(this.toolId, this.toolName, this.detail, this.at);
  Map<String, dynamic> toJson() => {
    'id': toolId,
    'name': toolName,
    'detail': detail,
    'at': at,
  };
  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
    j['id'] is String ? j['id'] as String : '',
    j['name'] is String ? j['name'] as String : 'Tool',
    j['detail'] is String ? j['detail'] as String : '',
    j['at'] is num ? (j['at'] as num).toInt() : 0,
  );
}

class Store extends ChangeNotifier {
  SharedPreferences? _p;
  ThemeMode themeMode = ThemeMode.system; // default: follow system
  bool haptics = true;
  bool reducedMotion = false;
  bool onboarded = false;
  String language = 'en'; // 'en' | 'ur' | 'ar' (chrome only; see i18n.dart)
  bool uiSounds = false;
  List<String> categoryOrder = []; // empty = registry default order
  Set<String> hiddenCategories = {};
  Set<String> packNotify = {}; // pack ids the user asked to be told about
  Set<String> favorites = {};
  List<String> recents = [];
  List<HistoryEntry> history = [];
  List<String> scanHistory = [];

  // Type-safe readers: a corrupted/older prefs value of the wrong type
  // must fall back to defaults, not crash app start.
  String? _str(String k) {
    final v = _p?.get(k);
    return v is String ? v : null;
  }

  bool? _bool(String k) {
    final v = _p?.get(k);
    return v is bool ? v : null;
  }

  List<String> _strList(String k) {
    final v = _p?.get(k);
    return v is List ? v.whereType<String>().toList() : <String>[];
  }

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    final tm = _str('themeMode');
    themeMode = switch (tm) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      // Migrate legacy dark/light bool; fresh installs follow system.
      _ =>
        _bool('dark') != null
            ? (_bool('dark')! ? ThemeMode.dark : ThemeMode.light)
            : ThemeMode.system,
    };
    haptics = _bool('haptics') ?? true;
    reducedMotion = _bool('reducedMotion') ?? false;
    onboarded = _bool('onboarded') ?? false;
    final lang = _str('language');
    language = const {'en', 'ur', 'ar'}.contains(lang) ? lang! : 'en';
    uiSounds = _bool('uiSounds') ?? false;
    categoryOrder = _strList('categoryOrder');
    hiddenCategories = _strList('hiddenCategories').toSet();
    packNotify = _strList('packNotify').toSet();
    favorites = _strList('favorites').toSet();
    recents = _strList('recents');
    scanHistory = _strList('scanHistory');
    final h = _strList('history');
    history = h
        .map((e) {
          try {
            return HistoryEntry.fromJson(
              Map<String, dynamic>.from(jsonDecode(e) as Map),
            );
          } catch (_) {
            return null;
          }
        })
        .whereType<HistoryEntry>()
        .toList();
    notifyListeners();
  }

  Future<void> _saveChain = Future.value();

  /// Saves are serialized so rapid changes can't interleave writes and
  /// resurrect stale values.
  Future<void> _save() {
    _saveChain = _saveChain.then((_) async {
      try {
        await _saveNow();
      } catch (_) {}
    });
    return _saveChain;
  }

  Future<void> _saveNow() async {
    final p = _p;
    if (p == null) return;
    await p.setString('themeMode', themeMode.name);
    await p.setBool('haptics', haptics);
    await p.setBool('reducedMotion', reducedMotion);
    await p.setBool('onboarded', onboarded);
    await p.setString('language', language);
    await p.setBool('uiSounds', uiSounds);
    await p.setStringList('categoryOrder', categoryOrder);
    await p.setStringList('hiddenCategories', hiddenCategories.toList());
    await p.setStringList('packNotify', packNotify.toList());
    await p.setStringList('favorites', favorites.toList());
    await p.setStringList('recents', recents);
    await p.setStringList('scanHistory', scanHistory);
    await p.setStringList(
      'history',
      history.map((e) => jsonEncode(e.toJson())).toList(),
    );
  }

  void setThemeMode(ThemeMode v) {
    themeMode = v;
    _save();
    notifyListeners();
  }

  void completeOnboarding() {
    onboarded = true;
    _save();
    notifyListeners();
  }

  void setHaptics(bool v) {
    haptics = v;
    _save();
    notifyListeners();
  }

  void setReducedMotion(bool v) {
    reducedMotion = v;
    _save();
    notifyListeners();
  }

  void setLanguage(String v) {
    if (!const {'en', 'ur', 'ar'}.contains(v)) return;
    language = v;
    _save();
    notifyListeners();
  }

  void setUiSounds(bool v) {
    uiSounds = v;
    _save();
    notifyListeners();
  }

  /// [all] in the user's saved order; unknown ids dropped, categories
  /// added by a future build appended in their default position order.
  List<String> orderedCategories(List<String> all) {
    final seen = <String>{};
    return [
      for (final c in categoryOrder)
        if (all.contains(c) && seen.add(c)) c,
      for (final c in all)
        if (seen.add(c)) c,
    ];
  }

  List<String> visibleCategories(List<String> all) =>
      orderedCategories(all)
          .where((c) => !hiddenCategories.contains(c))
          .toList();

  void setCategoryOrder(List<String> v) {
    categoryOrder = List.of(v);
    _save();
    notifyListeners();
  }

  void toggleHiddenCategory(String c) {
    hiddenCategories.contains(c)
        ? hiddenCategories.remove(c)
        : hiddenCategories.add(c);
    _save();
    notifyListeners();
  }

  void resetCategories() {
    categoryOrder = [];
    hiddenCategories = {};
    _save();
    notifyListeners();
  }

  bool packNotifyFor(String packId) => packNotify.contains(packId);
  void setPackNotify(String packId, bool v) {
    v ? packNotify.add(packId) : packNotify.remove(packId);
    _save();
    notifyListeners();
  }

  bool isFav(String id) => favorites.contains(id);
  void toggleFav(String id) {
    favorites.contains(id) ? favorites.remove(id) : favorites.add(id);
    _save();
    notifyListeners();
  }

  void touchRecent(String id) {
    recents.remove(id);
    recents.insert(0, id);
    if (recents.length > 30) recents = recents.sublist(0, 30);
    _save();
    notifyListeners();
  }

  void addHistory(String toolId, String toolName, String detail) {
    history.insert(
      0,
      HistoryEntry(
        toolId,
        toolName,
        detail,
        DateTime.now().millisecondsSinceEpoch,
      ),
    );
    if (history.length > 200) history = history.sublist(0, 200);
    _save();
    notifyListeners();
  }

  void clearHistory() {
    history = [];
    _save();
    notifyListeners();
  }

  void deleteHistory(int index) {
    if (index < 0 || index >= history.length) return;
    history.removeAt(index);
    _save();
    notifyListeners();
  }

  void addScan(String value) {
    scanHistory.insert(0, value);
    if (scanHistory.length > 100) scanHistory = scanHistory.sublist(0, 100);
    _save();
    notifyListeners();
  }

  void deleteScan(int index) {
    if (index < 0 || index >= scanHistory.length) return;
    scanHistory.removeAt(index);
    _save();
    notifyListeners();
  }

  void clearScans() {
    scanHistory = [];
    _save();
    notifyListeners();
  }
}
