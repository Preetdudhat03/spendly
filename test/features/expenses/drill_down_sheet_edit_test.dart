import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendly/core/constants/config.dart';
import 'package:spendly/core/services/db_provider.dart';
import 'package:spendly/core/services/hive_service.dart';
import 'package:spendly/core/services/mock_db_service.dart';
import 'package:spendly/core/theme/app_theme.dart';
import 'package:spendly/features/analytics/presentation/widgets/drill_down_sheet.dart';
import 'package:spendly/models/expense.dart';
import 'package:spendly/models/hive/budget_model.dart';
import 'package:spendly/models/hive/expense_model.dart';
import 'package:spendly/models/hive/family_member_model.dart';
import 'package:spendly/models/hive/family_model.dart';
import 'package:spendly/models/hive/pending_operation_model.dart';
import 'package:spendly/models/hive/profile_model.dart';
import 'package:spendly/models/hive/sync_metadata_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late SharedPreferences prefs;

  setUp(() async {
    AppConfig.isSupabaseInitialized = false;
    tempDir = await Directory.systemTemp.createTemp('spendly_drill_down_edit_');
    Hive.init(tempDir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(ExpenseModelAdapter());
    if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(FamilyModelAdapter());
    if (!Hive.isAdapterRegistered(2)) Hive.registerAdapter(FamilyMemberModelAdapter());
    if (!Hive.isAdapterRegistered(3)) Hive.registerAdapter(BudgetModelAdapter());
    if (!Hive.isAdapterRegistered(4)) Hive.registerAdapter(ProfileModelAdapter());
    if (!Hive.isAdapterRegistered(5)) Hive.registerAdapter(PendingOperationModelAdapter());
    if (!Hive.isAdapterRegistered(6)) Hive.registerAdapter(SyncMetadataModelAdapter());
    await Hive.openBox<dynamic>(HiveService.settingsBox);
    await HiveService.openUserBoxes(HiveService.guestNamespace);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  tearDown(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  testWidgets('Tapping an expense in DrillDownSheet opens detail & edit modal', (tester) async {
    final exp = Expense(
      id: 'exp-1',
      familyId: 'fam-1',
      createdBy: 'u1',
      amount: 350.0,
      category: 'Petrol',
      description: 'Petrol Z Activa',
      paymentMethod: 'UPI',
      expenseDate: DateTime(2026, 12, 3, 21, 30),
      createdAt: DateTime(2026, 12, 3, 21, 30),
      createdByName: 'Meeta',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          dbServiceProvider.overrideWithValue(MockDbService(prefs)),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    DrillDownSheet.show(
                      context,
                      title: 'Thursday, 3 December 2026',
                      subtitle: '1 transaction',
                      icon: Icons.calendar_today,
                      color: Colors.indigo,
                      totalAmount: 350.0,
                      expenses: [exp],
                    );
                  },
                  child: const Text('Open Sheet'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Sheet'));
    await tester.pumpAndSettle();

    expect(find.byType(DrillDownSheet), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Petrol Z Activa'),
      200,
      scrollable: find.descendant(
        of: find.byType(DrillDownSheet),
        matching: find.byType(Scrollable),
      ).first,
    );
    expect(find.text('Petrol Z Activa'), findsOneWidget);

    await tester.tap(find.text('Petrol Z Activa'));
    await tester.pumpAndSettle();

    // Detail modal should appear with EDIT and DELETE buttons
    expect(find.text('EDIT'), findsOneWidget);
    expect(find.text('DELETE'), findsOneWidget);

    await tester.tap(find.text('EDIT'));
    await tester.pumpAndSettle();

    // Edit Expense sheet should now be open
    expect(find.text('Edit Expense'), findsOneWidget);
    expect(find.text('SAVE CHANGES'), findsOneWidget);
  });
}
