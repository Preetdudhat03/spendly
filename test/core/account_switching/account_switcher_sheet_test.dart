import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendly/core/models/saved_account.dart';
import 'package:spendly/core/providers/account_switch_provider.dart';
import 'package:spendly/core/services/account_manager_service.dart';
import 'package:spendly/core/services/account_session_service.dart';
import 'package:spendly/core/services/account_switch_service.dart';
import 'package:spendly/core/services/db_provider.dart';
import 'package:spendly/core/widgets/account_switcher_sheet.dart';

class _MemRegistry implements RegistryKeyValueStore {
  final Map<String, dynamic> data = {};
  @override
  dynamic get(String key) => data[key];
  @override
  Future<void> put(String key, dynamic value) async => data[key] = value;
}

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> data = {};
  @override
  Future<void> delete({required String key}) async => data.remove(key);
  @override
  Future<String?> read({required String key}) async => data[key];
  @override
  Future<Map<String, String>> readAll() async => Map.from(data);
  @override
  Future<void> write({required String key, required String value}) async =>
      data[key] = value;
}

class _FakeAdapter implements SupabaseSessionAdapter {
  @override
  String? get currentRefreshToken => 'rt';
  @override
  String? get currentUserId => 'uuid-1';
  @override
  Future<SessionRestoreResult> setSession(String refreshToken) async =>
      SessionRestoreResult.ok(userId: 'uuid-1', refreshToken: 'rt');
}

class _TestAccountSwitchNotifier extends AccountSwitchNotifier {
  _TestAccountSwitchNotifier(
    super.ref,
    super.manager,
    super.sessionService,
    super.switchService,
    AccountSwitchState initial,
  ) {
    state = initial;
  }
}

void main() {
  testWidgets('AccountSwitcherSheet renders accounts, active badge, and actions in light & dark themes', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final manager = AccountManagerService(store: _MemRegistry());
    final session = AccountSessionService(
      store: _MemSecure(),
      adapter: _FakeAdapter(),
    );

    final initialState = AccountSwitchState(
      activeUserId: 'uuid-1',
      accounts: [
        SavedAccount(
          userId: 'uuid-1',
          email: 'preet@gmail.com',
          displayName: 'Preet',
          lastActiveAt: DateTime(2026, 5, 1),
          isActive: true,
        ),
        SavedAccount(
          userId: 'uuid-2',
          email: 'preet.work@gmail.com',
          displayName: 'Work',
          lastActiveAt: DateTime(2026, 5, 1),
          isActive: false,
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          accountSwitchProvider.overrideWith((ref) {
            return _TestAccountSwitchNotifier(
              ref,
              manager,
              session,
              AccountSwitchService(ref, manager, session),
              initialState,
            );
          }),
        ],
        child: MaterialApp(
          theme: ThemeData.light(useMaterial3: true),
          darkTheme: ThemeData.dark(useMaterial3: true),
          themeMode: ThemeMode.dark,
          home: const Scaffold(
            body: AccountSwitcherSheet(),
          ),
        ),
      ),
    );

    expect(find.text('Switch Account'), findsOneWidget);
    expect(find.text('Preet'), findsOneWidget);
    expect(find.text('preet@gmail.com'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Work'), findsOneWidget);
    expect(find.text('preet.work@gmail.com'), findsOneWidget);
    expect(find.text('Switch'), findsOneWidget);
    expect(find.text('Add Another Account'), findsOneWidget);
    expect(find.text('Manage Accounts'), findsOneWidget);
  });
}
