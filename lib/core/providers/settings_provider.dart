import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:spendly/core/services/hive_service.dart';

class SettingsState {
  final bool isDarkMode;
  final String currencySymbol;

  SettingsState({
    required this.isDarkMode,
    required this.currencySymbol,
  });

  SettingsState copyWith({
    bool? isDarkMode,
    String? currencySymbol,
  }) {
    return SettingsState(
      isDarkMode: isDarkMode ?? this.isDarkMode,
      currencySymbol: currencySymbol ?? this.currencySymbol,
    );
  }
}

class SettingsNotifier extends StateNotifier<SettingsState> {
  static const _keyDarkMode = 'is_dark_mode';
  static const _keyCurrency = 'currency_symbol';

  static bool _readDarkMode() {
    try {
      if (Hive.isBoxOpen(HiveService.settingsBox)) {
        return HiveService.settings.get(_keyDarkMode, defaultValue: false) as bool;
      }
    } catch (_) {}
    return false;
  }

  static String _readCurrency() {
    try {
      if (Hive.isBoxOpen(HiveService.settingsBox)) {
        return HiveService.settings.get(_keyCurrency, defaultValue: '₹') as String;
      }
    } catch (_) {}
    return '₹';
  }

  SettingsNotifier()
      : super(SettingsState(
          isDarkMode: _readDarkMode(),
          currencySymbol: _readCurrency(),
        ));

  void toggleDarkMode(bool isDark) {
    if (Hive.isBoxOpen(HiveService.settingsBox)) {
      HiveService.settings.put(_keyDarkMode, isDark);
    }
    state = state.copyWith(isDarkMode: isDark);
  }

  void updateCurrency(String symbol) {
    if (Hive.isBoxOpen(HiveService.settingsBox)) {
      HiveService.settings.put(_keyCurrency, symbol);
    }
    state = state.copyWith(currencySymbol: symbol);
  }
}

final settingsProvider = StateNotifierProvider<SettingsNotifier, SettingsState>((ref) {
  return SettingsNotifier();
});
