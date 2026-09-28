import 'package:equatable/equatable.dart';

class CityEntity extends Equatable {
  final int? id;
  final String? nameAr;
  final String? nameEn;
  final int? governorateId;
  final int? parentId;
  final String? type;

  const CityEntity({
    this.id,
    this.nameAr,
    this.nameEn,
    this.governorateId,
    this.parentId,
    this.type,
  });

  @override
  List<Object?> get props => [
        id,
        nameAr,
        nameEn,
        governorateId,
        parentId,
        type,
      ];
}
