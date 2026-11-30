import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/pwa_bridge.dart';

class SettingsProvider extends ChangeNotifier {
  static const String _darkModeKey = 'lifecheckpoint_dark_mode_v1';
  static const String _filipinoKey = 'lifecheckpoint_filipino_lang_v1';
  static const String _largeTextKey = 'lifecheckpoint_large_text_v1';

  bool _isDarkMode = false;
  bool _isFilipino = false;
  bool _isLargeText = false;

  SettingsProvider() {
    _loadSettings();
  }

  bool get isDarkMode => _isDarkMode;
  bool get isFilipino => _isFilipino;
  bool get isLargeText => _isLargeText;

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _isDarkMode = prefs.getBool(_darkModeKey) ?? false;
      _isFilipino = prefs.getBool(_filipinoKey) ?? false;
      _isLargeText = prefs.getBool(_largeTextKey) ?? false;
      syncBrowserThemeColor(_isDarkMode);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> toggleDarkMode() async {
    _isDarkMode = !_isDarkMode;
    syncBrowserThemeColor(_isDarkMode);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_darkModeKey, _isDarkMode);
    } catch (_) {}
  }

  Future<void> toggleLanguage() async {
    _isFilipino = !_isFilipino;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_filipinoKey, _isFilipino);
    } catch (_) {}
  }

  Future<void> toggleLargeText() async {
    _isLargeText = !_isLargeText;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_largeTextKey, _isLargeText);
    } catch (_) {}
  }
}
