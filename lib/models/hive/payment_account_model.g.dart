// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'payment_account_model.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class PaymentAccountModelAdapter extends TypeAdapter<PaymentAccountModel> {
  @override
  final int typeId = 7;

  @override
  PaymentAccountModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return PaymentAccountModel(
      id: fields[0] as String,
      userId: fields[1] as String,
      familyId: fields[2] as String?,
      scope: (fields[3] as String?) ?? 'personal',
      name: fields[4] as String,
      accountType: fields[5] as String,
      institution: fields[6] as String?,
      last4: fields[7] as String?,
      openingBalance: (fields[8] as num?)?.toDouble() ?? 0.0,
      isDefault: (fields[9] as bool?) ?? false,
      isArchived: (fields[10] as bool?) ?? false,
      clientMutationId: fields[11] as String?,
      createdAt: fields[12] as DateTime,
      updatedAt: fields[13] as DateTime,
    );
  }

  @override
  void write(BinaryWriter writer, PaymentAccountModel obj) {
    writer
      ..writeByte(14)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.userId)
      ..writeByte(2)
      ..write(obj.familyId)
      ..writeByte(3)
      ..write(obj.scope)
      ..writeByte(4)
      ..write(obj.name)
      ..writeByte(5)
      ..write(obj.accountType)
      ..writeByte(6)
      ..write(obj.institution)
      ..writeByte(7)
      ..write(obj.last4)
      ..writeByte(8)
      ..write(obj.openingBalance)
      ..writeByte(9)
      ..write(obj.isDefault)
      ..writeByte(10)
      ..write(obj.isArchived)
      ..writeByte(11)
      ..write(obj.clientMutationId)
      ..writeByte(12)
      ..write(obj.createdAt)
      ..writeByte(13)
      ..write(obj.updatedAt);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PaymentAccountModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
