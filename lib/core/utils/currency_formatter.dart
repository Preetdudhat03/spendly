import 'package:intl/intl.dart';
import 'package:spendly/core/services/hive_service.dart';

class CurrencyFormatter {
  static const String defaultSymbol = '₹';

  /// Reads the active currency symbol from settings when Hive is initialized,
  /// safely falling back to `₹` in isolated unit tests.
  static String get activeSymbol {
    try {
      final stored = HiveService.settings.get('currency_symbol');
      if (stored is String && stored.trim().isNotEmpty) {
        return stored;
      }
    } catch (_) {}
    return defaultSymbol;
  }

  static String localeForSymbol(String symbol) {
    switch (symbol) {
      case '₹':
        return 'en_IN';
      case '\$':
        return 'en_US';
      case '€':
        return 'de_DE';
      case '£':
        return 'en_GB';
      default:
        return 'en_IN';
    }
  }

  static NumberFormat numberFormat({
    String? symbol,
    String? locale,
    int decimalDigits = 2,
  }) {
    final effectiveSymbol = symbol ?? activeSymbol;
    final effectiveLocale = locale ?? localeForSymbol(effectiveSymbol);
    return NumberFormat.currency(
      locale: effectiveLocale,
      symbol: effectiveSymbol,
      decimalDigits: decimalDigits,
    );
  }

  /// Formats currency amounts dynamically:
  /// - Whole numbers (e.g. 1500.0) format cleanly as ₹1,500
  /// - Fractional amounts (e.g. 10.7, 10.75) format with 2 decimals as ₹10.70 / ₹10.75
  static String format(
    double amount, {
    String? symbol,
    String? locale,
    bool forceDecimals = false,
  }) {
    final hasDecimals = (amount % 1 != 0);
    final decimalDigits = (hasDecimals || forceDecimals) ? 2 : 0;
    return numberFormat(
      symbol: symbol,
      locale: locale,
      decimalDigits: decimalDigits,
    ).format(amount);
  }

  /// Compact representation for charts/calendar cells (e.g. ₹1.2L or ₹12.4k).
  static String compact(double amount, {String? symbol}) {
    final effectiveSymbol = symbol ?? activeSymbol;
    if (effectiveSymbol == '₹' && amount.abs() >= 100000) {
      return '$effectiveSymbol${(amount / 100000).toStringAsFixed(1)}L';
    }
    if (amount.abs() >= 1000) {
      return '$effectiveSymbol${(amount / 1000).toStringAsFixed(1)}k';
    }
    return format(amount, symbol: effectiveSymbol);
  }

  /// Converts a numeric amount to a text representation for form fields.
  /// E.g. 10.0 -> "10", 10.7 -> "10.70", 10.75 -> "10.75"
  static String toEditString(double amount) {
    if (amount % 1 == 0) {
      return amount.toStringAsFixed(0);
    }
    return amount.toStringAsFixed(2);
  }
}
