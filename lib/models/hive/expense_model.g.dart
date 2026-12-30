// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'expense_model.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class ExpenseModelAdapter extends TypeAdapter<ExpenseModel> {
  @override
  final int typeId = 0;

  @override
  ExpenseModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return ExpenseModel(
      id: fields[0] as String,
      familyId: fields[1] as String,
      createdBy: fields[2] as String,
      amount: fields[3] as double,
      category: fields[4] as String,
      description: fields[5] as String,
      paymentMethod: fields[6] as String,
      expenseDate: fields[7] as DateTime,
      createdAt: fields[8] as DateTime,
      createdByName: fields[9] as String,
      scope: fields[10] as String?,
      direction: fields[11] as String?,
      merchant: fields[12] as String?,
      paymentAccountId: fields[13] as String?,
      paymentAccountLabel: fields[14] as String?,
      referenceId: fields[15] as String?,
      entrySource: fields[16] as String?,
      confidenceScore: (fields[17] as num?)?.toDouble(),
      clientMutationId: fields[18] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, ExpenseModel obj) {
    writer
      ..writeByte(19)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.familyId)
      ..writeByte(2)
      ..write(obj.createdBy)
      ..writeByte(3)
      ..write(obj.amount)
      ..writeByte(4)
      ..write(obj.category)
      ..writeByte(5)
      ..write(obj.description)
      ..writeByte(6)
      ..write(obj.paymentMethod)
      ..writeByte(7)
      ..write(obj.expenseDate)
      ..writeByte(8)
      ..write(obj.createdAt)
      ..writeByte(9)
      ..write(obj.createdByName)
      ..writeByte(10)
      ..write(obj.scope)
      ..writeByte(11)
      ..write(obj.direction)
      ..writeByte(12)
      ..write(obj.merchant)
      ..writeByte(13)
      ..write(obj.paymentAccountId)
      ..writeByte(14)
      ..write(obj.paymentAccountLabel)
      ..writeByte(15)
      ..write(obj.referenceId)
      ..writeByte(16)
      ..write(obj.entrySource)
      ..writeByte(17)
      ..write(obj.confidenceScore)
      ..writeByte(18)
      ..write(obj.clientMutationId);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExpenseModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
