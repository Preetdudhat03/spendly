import 'package:flutter/foundation.dart';

enum SavedAccountStatus {
  active,
  signedOut,
  requiresReauthentication,
  disabled,
}

@immutable
class SavedAccount {
  final String userId;
  final String email;
  final String displayName;
  final String? avatarUrl;
  final String? avatarColor;
  final DateTime lastActiveAt;
  final DateTime? createdAt;
  final SavedAccountStatus status;
  final bool isActive;

  const SavedAccount({
    required this.userId,
    required this.email,
    required this.displayName,
    this.avatarUrl,
    this.avatarColor,
    required this.lastActiveAt,
    this.createdAt,
    this.status = SavedAccountStatus.active,
    this.isActive = false,
  });

  String get initials {
    final trimmed = displayName.trim();
    if (trimmed.isNotEmpty) {
      final parts = trimmed.split(RegExp(r'\s+'));
      if (parts.length >= 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
        return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
      }
      return trimmed[0].toUpperCase();
    }
    if (email.isNotEmpty) {
      return email[0].toUpperCase();
    }
    return 'U';
  }

  bool get needsReauthentication =>
      status == SavedAccountStatus.requiresReauthentication ||
      status == SavedAccountStatus.signedOut;

  SavedAccount copyWith({
    String? userId,
    String? email,
    String? displayName,
    String? avatarUrl,
    bool clearAvatarUrl = false,
    String? avatarColor,
    bool clearAvatarColor = false,
    DateTime? lastActiveAt,
    DateTime? createdAt,
    SavedAccountStatus? status,
    bool? isActive,
  }) {
    return SavedAccount(
      userId: userId ?? this.userId,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      avatarUrl: clearAvatarUrl ? null : (avatarUrl ?? this.avatarUrl),
      avatarColor: clearAvatarColor ? null : (avatarColor ?? this.avatarColor),
      lastActiveAt: lastActiveAt ?? this.lastActiveAt,
      createdAt: createdAt ?? this.createdAt,
      status: status ?? this.status,
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'userId': userId,
      'email': email,
      'displayName': displayName,
      if (avatarUrl != null) 'avatarUrl': avatarUrl,
      if (avatarColor != null) 'avatarColor': avatarColor,
      'lastActiveAt': lastActiveAt.toIso8601String(),
      if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
      'status': status.name,
      'isActive': isActive,
    };
  }

  factory SavedAccount.fromJson(Map<String, dynamic> json) {
    final statusName = json['status'] as String?;
    final parsedStatus = SavedAccountStatus.values.firstWhere(
      (s) => s.name == statusName,
      orElse: () => SavedAccountStatus.active,
    );

    return SavedAccount(
      userId: json['userId'] as String? ?? '',
      email: json['email'] as String? ?? '',
      displayName: json['displayName'] as String? ?? 'User',
      avatarUrl: json['avatarUrl'] as String?,
      avatarColor: json['avatarColor'] as String?,
      lastActiveAt: DateTime.tryParse(json['lastActiveAt'] as String? ?? '') ??
          DateTime.now(),
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'] as String)
          : null,
      status: parsedStatus,
      isActive: json['isActive'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SavedAccount &&
        other.userId == userId &&
        other.email == email &&
        other.displayName == displayName &&
        other.avatarUrl == avatarUrl &&
        other.avatarColor == avatarColor &&
        other.lastActiveAt == lastActiveAt &&
        other.createdAt == createdAt &&
        other.status == status &&
        other.isActive == isActive;
  }

  @override
  int get hashCode => Object.hash(
        userId,
        email,
        displayName,
        avatarUrl,
        avatarColor,
        lastActiveAt,
        createdAt,
        status,
        isActive,
      );
}
