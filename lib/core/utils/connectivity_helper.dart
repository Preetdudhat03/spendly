import 'package:connectivity_plus/connectivity_plus.dart';

/// Shared connectivity helper compatible with `connectivity_plus` >= 6.x/7.x
/// where `checkConnectivity()` returns `List<ConnectivityResult>`.
class ConnectivityHelper {
  static bool isConnectedResults(List<ConnectivityResult> results) {
    if (results.isEmpty) return false;
    return results.any(
      (r) =>
          r == ConnectivityResult.mobile ||
          r == ConnectivityResult.wifi ||
          r == ConnectivityResult.ethernet ||
          r == ConnectivityResult.vpn ||
          r == ConnectivityResult.other,
    );
  }

  static Future<bool> hasConnection([Connectivity? connectivity]) async {
    try {
      final results = await (connectivity ?? Connectivity()).checkConnectivity();
      return isConnectedResults(results);
    } catch (_) {
      return false;
    }
  }
}
