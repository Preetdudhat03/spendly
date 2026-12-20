import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:spendly/core/repositories/expense_repository.dart';
import 'package:spendly/core/repositories/family_repository.dart';
import 'package:spendly/core/services/hive_service.dart';
import 'package:spendly/features/notifications/models/notification_model.dart';
import 'package:spendly/features/notifications/repositories/notification_repository.dart';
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

  const userA = '11111111-aaaa-4444-8888-aaaaaaaaaaaa';
  const userB = '22222222-bbbb-4444-8888-bbbbbbbbbbbb';

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('spendly_iso_test_');
    Hive.init(tempDir.path);

    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(ExpenseModelAdapter());
    if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(FamilyModelAdapter());
    if (!Hive.isAdapterRegistered(2)) Hive.registerAdapter(FamilyMemberModelAdapter());
    if (!Hive.isAdapterRegistered(3)) Hive.registerAdapter(BudgetModelAdapter());
    if (!Hive.isAdapterRegistered(4)) Hive.registerAdapter(ProfileModelAdapter());
    if (!Hive.isAdapterRegistered(5)) Hive.registerAdapter(PendingOperationModelAdapter());
    if (!Hive.isAdapterRegistered(6)) Hive.registerAdapter(SyncMetadataModelAdapter());

    await Hive.openBox<dynamic>(HiveService.settingsBox);
    await HiveService.settings.put('device_id', 'test-device-1');
  });

  tearDown(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('Strict Account Isolation: Family, Expenses, Notifications, PendingOps, and Settings remain isolated across A <-> B switches', () async {
    final familyRepo = FamilyRepository();
    final expenseRepo = ExpenseRepository();
    final notifRepo = NotificationRepository();

    // 1. Activate Account A
    await HiveService.openUserBoxes(userA);
    await HiveService.setUserSetting('avatar_color', '#4F46E5', userA);
    final familyA = await familyRepo.createFamily('Family A', userA, 'Preet');
    await expenseRepo.addExpense(
      familyId: familyA.id,
      createdBy: userA,
      amount: 120.0,
      category: 'Food',
      description: 'Account A Lunch',
      paymentMethod: 'UPI',
      expenseDate: DateTime(2026, 5, 1),
      createdByName: 'Preet',
    );
    await notifRepo.saveLocalNotification(
      SpendlyNotification(
        id: 'notif_a_1',
        userId: userA,
        familyId: familyA.id,
        type: NotificationType.budgetWarning,
        title: 'Alert A',
        body: 'Budget alert for A',
        createdBy: userA,
        createdAt: DateTime(2026, 5, 1),
      ),
    );

    expect(expenseRepo.getExpenses(familyA.id).length, 1);
    expect(HiveService.pendingOperations.values.every((op) => op.userId == userA), isTrue);

    // 2. Switch to Account B
    await HiveService.openUserBoxes(userB);
    await HiveService.setUserSetting('avatar_color', '#10B981', userB);

    // Verify A's data is NOT visible in B's boxes
    expect(familyRepo.getCurrentFamily(userB), isNull);
    expect(expenseRepo.getExpenses(familyA.id), isEmpty);
    expect(notifRepo.getLocalNotifications(familyA.id, userB), isEmpty);
    expect(HiveService.pendingOperations.values, isEmpty);

    // Add data under Account B
    final familyB = await familyRepo.createFamily('Family B', userB, 'Work');
    await expenseRepo.addExpense(
      familyId: familyB.id,
      createdBy: userB,
      amount: 550.0,
      category: 'Travel',
      description: 'Account B Flight',
      paymentMethod: 'Card',
      expenseDate: DateTime(2026, 5, 2),
      createdByName: 'Work',
    );
    await notifRepo.saveLocalNotification(
      SpendlyNotification(
        id: 'notif_b_1',
        userId: userB,
        familyId: familyB.id,
        type: NotificationType.budgetWarning,
        title: 'Alert B',
        body: 'Budget alert for B',
        createdBy: userB,
        createdAt: DateTime(2026, 5, 2),
      ),
    );

    expect(expenseRepo.getExpenses(familyB.id).length, 1);
    expect(HiveService.pendingOperations.values.every((op) => op.userId == userB), isTrue);

    // 3. Switch back to Account A
    await HiveService.openUserBoxes(userA);
    final restoredFamilyA = familyRepo.getCurrentFamily(userA);
    expect(restoredFamilyA?.id, familyA.id);
    expect(restoredFamilyA?.name, 'Family A');
    expect(familyRepo.getFamilyMembers(familyA.id).length, 1);
    expect(familyRepo.getFamilyMembers(familyA.id).first.userId, userA);

    final expensesA = expenseRepo.getExpenses(familyA.id);
    expect(expensesA.length, 1);
    expect(expensesA.first.description, 'Account A Lunch');
    expect(expensesA.first.createdBy, userA);

    final notifsA = notifRepo.getLocalNotifications(familyA.id, userA);
    expect(notifsA.length, 1);
    expect(notifsA.first.title, 'Alert A');

    // Pending ops under A belong strictly to A
    expect(
      HiveService.pendingOperations.values.every((op) => op.userId == userA),
      isTrue,
    );

    // Avatar colors remain isolated per account
    expect(HiveService.getUserSetting('avatar_color', userA), '#4F46E5');
    expect(HiveService.getUserSetting('avatar_color', userB), '#10B981');
  });
}
