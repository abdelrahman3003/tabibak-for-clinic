import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tabibak_for_clinic/core/constant/app_string.dart';
import 'package:tabibak_for_clinic/feature/auth/presentation/view/widget/auth_dropdown.dart';
import 'package:tabibak_for_clinic/feature/clinic/domain/entities/city_entity.dart';
import 'package:tabibak_for_clinic/feature/clinic/presentation/manager/clinic_address/clinic_address_bloc.dart';

class CityDropDown extends StatefulWidget {
  const CityDropDown({
    super.key,
    this.onChangedAddress,
    this.initialValue,
  });

  final Function(CityEntity?)? onChangedAddress;
  final CityEntity? initialValue;

  @override
  State<CityDropDown> createState() => _CityDropDownState();
}

class _CityDropDownState extends State<CityDropDown> {
  CityEntity? selectedCity;

  @override
  void initState() {
    super.initState();
    selectedCity = widget.initialValue;
  }

  @override
  void didUpdateWidget(covariant CityDropDown oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.initialValue != oldWidget.initialValue) {
      selectedCity = widget.initialValue;
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ClinicAddressBloc, ClinicAddressState>(
      buildWhen: (previous, current) => current is GetCitiesSuccess,
      builder: (context, state) {
        final List<CityEntity> items =
            state is GetCitiesSuccess ? state.cities : [];

        return AppDropdown<CityEntity>(
          items: items,
          value: selectedCity,
          hint: AppString.city,
          labelBuilder: (item) =>
              Localizations.localeOf(context).languageCode == 'ar'
                  ? (item.nameAr ?? '')
                  : (item.nameEn ?? ''),
          validator: (value) =>
              value == null ? AppString.selectAddressValidator : null,
          onChanged: (value) {
            setState(() {
              selectedCity = value;
            });

            widget.onChangedAddress?.call(value);
          },
        );
      },
    );
  }
}
