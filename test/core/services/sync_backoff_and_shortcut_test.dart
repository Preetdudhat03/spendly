import 'package:flutter_test/flutter_test.dart';
import 'package:spendly/core/services/auth_deep_link_service.dart';
import 'package:spendly/core/services/sync_service.dart';

void main() {
  group('SyncService.computeBackoffDuration', () {
    test('returns exponential backoff capped at 300 seconds', () {
      expect(SyncService.computeBackoffDuration(0), Duration.zero);
      expect(SyncService.computeBackoffDuration(1), const Duration(seconds: 15));
      expect(SyncService.computeBackoffDuration(2), const Duration(seconds: 30));
      expect(SyncService.computeBackoffDuration(3), const Duration(seconds: 60));
      expect(SyncService.computeBackoffDuration(4), const Duration(seconds: 120));
      expect(SyncService.computeBackoffDuration(5), const Duration(seconds: 240));
      expect(SyncService.computeBackoffDuration(6), const Duration(seconds: 300));
      expect(SyncService.computeBackoffDuration(10), const Duration(seconds: 300));
    });
  });

  group('Quick-Add deep link handling', () {
    test('AuthDeepLinkService ignores spendly://add-expense', () {
      final result = AuthDeepLinkService.parseCallbackUri(
        Uri.parse('spendly://add-expense'),
      );
      expect(result.kind, AuthCallbackKind.ignored);
    });
  });
}
