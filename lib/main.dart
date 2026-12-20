import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:spendly/core/constants/config.dart';
import 'package:spendly/core/services/db_provider.dart';
import 'package:spendly/core/services/router_service.dart';
import 'package:spendly/core/theme/app_theme.dart';
import 'package:spendly/core/providers/account_switch_provider.dart';
import 'package:spendly/core/providers/auth_providers.dart';
import 'package:spendly/core/providers/settings_provider.dart';
import 'package:spendly/core/services/account_switch_service.dart';
import 'package:spendly/core/services/hive_service.dart';
import 'package:spendly/core/services/migration_service.dart';
import 'package:spendly/core/services/sync_service.dart';
import 'package:spendly/features/notifications/services/notification_service.dart';
import 'package:spendly/features/security/widgets/app_lock_gate.dart';

final syncServiceProvider = Provider<SyncService>((ref) {
  final service = SyncService(ref);
  service.initialize();
  
  // Listen to currentUserProvider changes
  ref.listen(currentUserProvider, (previous, next) {
    if (next != null) {
      debugPrint('SyncService: User authenticated. Triggering sync.');
      service.syncNow();
    }
  });

  ref.onDispose(() => service.dispose());
  return service;
});

class LoggerObserver extends ProviderObserver {
  @override
  void didUpdateProvider(
    ProviderBase<Object?> provider,
    Object? previousValue,
    Object? newValue,
    ProviderContainer container,
  ) {
    if (kDebugMode && previousValue != newValue) {
      final typeName = provider.runtimeType.toString();
      if (typeName.contains('Auth') || 
          typeName.contains('Family') || 
          typeName.contains('Expense') || 
          typeName.contains('Budget') ||
          typeName.contains('Profile')) {
        debugPrint('Riverpod Logger: [$typeName] updated');
      }
    }
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize SharedPreferences
  final sharedPreferences = await SharedPreferences.getInstance();

  // Restrict to portrait orientation on mobile platforms
  if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS)) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
    ]);
  }

  // Initialize Hive
  await HiveService.init();

  // Run Migration
  await MigrationService.runMigration(sharedPreferences);

  // Initialize Firebase only on supported mobile/web platforms
  try {
    await Firebase.initializeApp();
    debugPrint('Firebase initialized successfully!');
  } catch (e) {
    debugPrint('Firebase initialization warning: $e');
  }

  // Initialize Supabase only if it is configured
  if (AppConfig.isSupabaseConfigured) {
    try {
      await Supabase.initialize(
        url: AppConfig.supabaseUrl,
        anonKey: AppConfig.supabaseAnonKey,
      );
      AppConfig.isSupabaseInitialized = true;
      debugPrint('Supabase initialized successfully!');
    } catch (e) {
      AppConfig.isSupabaseInitialized = false;
      debugPrint('Error initializing Supabase: $e');
    }
  }

  runApp(
    ProviderScope(
      observers: [LoggerObserver()],
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sharedPreferences),
      ],
      child: const SpendlyApp(),
    ),
  );
}

class SpendlyApp extends ConsumerWidget {
  const SpendlyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'Spendly',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ref.watch(settingsProvider).isDarkMode ? ThemeMode.dark : ThemeMode.light,
      routerConfig: router,
      builder: (context, child) {
        return ConnectionListenerWidget(
          child: AppLockGate(child: child!),
        );
      },
    );
  }
}

class ConnectionListenerWidget extends ConsumerWidget {
  final Widget child;

  const ConnectionListenerWidget({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Force SyncService, NotificationService, and AccountSwitchNotifier to initialize and stay alive
    ref.watch(syncServiceProvider);
    ref.watch(notificationServiceProvider);
    final accountSwitchState = ref.watch(accountSwitchProvider);

    if (!accountSwitchState.isBusy) {
      return child;
    }

    final statusText = switch (accountSwitchState.status) {
      AccountSwitchStatus.restoringSession => 'Restoring secure session...',
      AccountSwitchStatus.initializingData => 'Loading account workspace...',
      _ => 'Switching account...',
    };

    return Stack(
      children: [
        child,
        Positioned.fill(
          child: AbsorbPointer(
            child: ColoredBox(
              color: Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 0.94),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 32,
                      height: 32,
                      child: CircularProgressIndicator(strokeWidth: 2.8),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      statusText,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
