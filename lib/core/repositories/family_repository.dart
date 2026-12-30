import 'package:flutter_riverpod/flutter_riverpod.dart' hide Family;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:spendly/core/services/hive_service.dart';
import 'package:spendly/core/utils/connectivity_helper.dart';
import 'package:spendly/models/family.dart';
import 'package:spendly/models/family_member.dart';
import 'package:spendly/models/hive/family_model.dart';
import 'package:spendly/models/hive/family_member_model.dart';
import 'package:spendly/models/hive/pending_operation_model.dart';

final familyRepositoryProvider = Provider<FamilyRepository>((ref) {
  return FamilyRepository();
});

class FamilyRepository {
  final _uuid = const Uuid();

  Family? getCurrentFamily(String userId) {
    if (userId.isEmpty) return null;
    try {
      final memberModel = HiveService.familyMembers.values.firstWhere(
        (m) => m.userId == userId,
      );
      final familyModel = HiveService.families.get(memberModel.familyId);
      return familyModel?.toDomain();
    } catch (_) {
      return null;
    }
  }

  List<FamilyMember> getFamilyMembers(String familyId) {
    final members = HiveService.familyMembers.values
        .where((m) => m.familyId == familyId)
        .map((m) => m.toDomain())
        .toList();

    final Map<String, FamilyMember> uniqueMembers = {};
    for (var member in members) {
      uniqueMembers[member.userId] = member;
    }
    return uniqueMembers.values.toList();
  }

  Future<Family> createFamily(String name, String userId, String displayName) async {
    final familyId = 'local_${_uuid.v4()}';
    final randCode = 'FAMILY-${DateTime.now().millisecondsSinceEpoch % 9000 + 1000}';
    final now = DateTime.now();

    final family = Family(
      id: familyId,
      name: name,
      familyCode: randCode,
      createdBy: userId,
      createdAt: now,
    );

    await HiveService.families.put(familyId, FamilyModel.fromDomain(family));

    final memberId = 'local_${_uuid.v4()}';
    final member = FamilyMember(
      id: memberId,
      familyId: familyId,
      userId: userId,
      role: 'admin',
      joinedAt: now,
      displayName: displayName,
    );
    await HiveService.familyMembers.put(memberId, FamilyMemberModel.fromDomain(member));

    final pendingOp = PendingOperationModel(
      id: _uuid.v4(),
      type: 'CREATE_FAMILY',
      payload: {
        'family': family.toJson(),
        'member': member.toJson(),
      },
      userId: userId,
      timestamp: now,
      deviceId: HiveService.deviceId,
    );
    await HiveService.pendingOperations.put(pendingOp.id, pendingOp);

    return family;
  }

  Future<Family?> joinFamily(String familyCode, String userId, String displayName) async {
    if (!await ConnectivityHelper.hasConnection()) {
      throw Exception('You must be online to join a family by code.');
    }

    final client = Supabase.instance.client;
    final normalizedCode = familyCode.trim().toUpperCase();

    // Prefer secure lookup RPC when deployed; fallback to direct select for older DBs
    Map<String, dynamic>? familyData;
    try {
      final rpcRes = await client.rpc(
        'lookup_family_by_code',
        params: {'p_code': normalizedCode},
      );
      if (rpcRes is List && rpcRes.isNotEmpty) {
        familyData = Map<String, dynamic>.from(rpcRes.first as Map);
      } else if (rpcRes is Map) {
        familyData = Map<String, dynamic>.from(rpcRes);
      }
    } catch (_) {
      final familyList = await client.from('families').select().eq('family_code', normalizedCode);
      if (familyList.isNotEmpty) {
        familyData = Map<String, dynamic>.from(familyList.first);
      }
    }

    if (familyData == null) {
      throw Exception('Family code not found.');
    }

    final family = Family(
      id: familyData['id'] as String,
      name: familyData['name'] as String,
      familyCode: familyData['family_code'] as String,
      createdBy: familyData['created_by'] as String?,
      createdAt: DateTime.parse(familyData['created_at'] as String),
    );

    final memberList = await client
        .from('family_members')
        .select()
        .eq('family_id', family.id)
        .eq('user_id', userId);

    if (memberList.isEmpty) {
      await client.from('family_members').insert({
        'family_id': family.id,
        'user_id': userId,
        'role': 'member',
      });
    }

    final localFamily = FamilyModel(
      id: family.id,
      name: family.name,
      familyCode: family.familyCode,
      createdBy: family.createdBy,
      createdAt: family.createdAt,
    );
    await HiveService.families.put(family.id, localFamily);

    final localMember = FamilyMemberModel(
      id: memberList.isNotEmpty ? memberList.first['id'] as String : _uuid.v4(),
      familyId: family.id,
      userId: userId,
      role: memberList.isNotEmpty ? (memberList.first['role'] as String? ?? 'member') : 'member',
      joinedAt: DateTime.now(),
      displayName: displayName,
    );
    await HiveService.familyMembers.put('${family.id}_$userId', localMember);

    return family;
  }

  Future<void> removeMember(String targetUserId) async {
    final client = Supabase.instance.client;

    try {
      await client.from('family_members').delete().eq('user_id', targetUserId);
    } catch (_) {}

    final memberKeys = HiveService.familyMembers.keys.toList();
    for (var key in memberKeys) {
      final member = HiveService.familyMembers.get(key);
      if (member?.userId == targetUserId) {
        await HiveService.familyMembers.delete(key);
        break;
      }
    }
  }

  /// Safely deletes a family only after verifying admin/creator authorization
  /// and confirming no other active members remain in the family.
  /// Preserves all strictly personal records (`scope == 'personal'`).
  Future<void> deleteFamily({
    required String familyId,
    required String actingUserId,
    required Future<void> Function(String familyId) remoteDelete,
    bool requireOnline = true,
  }) async {
    final family = HiveService.families.get(familyId)?.toDomain();
    final members = getFamilyMembers(familyId);

    final isAdminOrCreator = (family?.createdBy == actingUserId) ||
        members.any((m) => m.userId == actingUserId && m.role == 'admin');
    if (!isAdminOrCreator) {
      throw Exception('Only the family admin can delete this family.');
    }

    final otherMembers = members.where((m) => m.userId != actingUserId).toList();
    if (otherMembers.isNotEmpty) {
      throw Exception(
        'Cannot delete family while other members are still active.',
      );
    }

    if (requireOnline && !familyId.startsWith('local_')) {
      if (!await ConnectivityHelper.hasConnection()) {
        throw Exception('Connect to the internet to delete your family group.');
      }
      await remoteDelete(familyId);
    }

    // Clear family-scoped Hive records while preserving personal records
    await HiveService.families.delete(familyId);

    final memberKeysToDelete = HiveService.familyMembers.keys.where((k) {
      final m = HiveService.familyMembers.get(k);
      return m != null && m.familyId == familyId;
    }).toList();
    await HiveService.familyMembers.deleteAll(memberKeysToDelete);

    final budgetKeysToDelete = HiveService.budgets.keys.where((k) {
      final b = HiveService.budgets.get(k);
      return b != null && b.familyId == familyId;
    }).toList();
    await HiveService.budgets.deleteAll(budgetKeysToDelete);

    final expenseKeysToDelete = HiveService.expenses.keys.where((k) {
      final e = HiveService.expenses.get(k);
      return e != null &&
          e.familyId == familyId &&
          (e.scope == null || e.scope == 'family');
    }).toList();
    await HiveService.expenses.deleteAll(expenseKeysToDelete);

    final accountKeysToDelete = HiveService.paymentAccounts.keys.where((k) {
      final a = HiveService.paymentAccounts.get(k);
      return a != null && a.familyId == familyId && a.scope == 'family';
    }).toList();
    await HiveService.paymentAccounts.deleteAll(accountKeysToDelete);

    final pendingKeysToDelete = HiveService.pendingOperations.keys.where((k) {
      final op = HiveService.pendingOperations.get(k);
      return op != null && op.familyId == familyId;
    }).toList();
    await HiveService.pendingOperations.deleteAll(pendingKeysToDelete);
  }
}
