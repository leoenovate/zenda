import 'package:flutter/material.dart';

class AddressInfoStep extends StatefulWidget {
  final Map<String, dynamic> formData;
  final Function(String, dynamic) onChanged;

  const AddressInfoStep({
    super.key,
    required this.formData,
    required this.onChanged,
  });

  @override
  State<AddressInfoStep> createState() => _AddressInfoStepState();
}

class _AddressInfoStepState extends State<AddressInfoStep> {
  late TextEditingController _countryController;
  late TextEditingController _provinceController;
  late TextEditingController _districtController;
  late TextEditingController _sectorController;
  late TextEditingController _cellController;

  @override
  void initState() {
    super.initState();
    _countryController = TextEditingController(text: widget.formData['country']);
    _provinceController = TextEditingController(text: widget.formData['province']);
    _districtController = TextEditingController(text: widget.formData['district']);
    _sectorController = TextEditingController(text: widget.formData['sector']);
    _cellController = TextEditingController(text: widget.formData['cell']);
  }

  @override
  void dispose() {
    _countryController.dispose();
    _provinceController.dispose();
    _districtController.dispose();
    _sectorController.dispose();
    _cellController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(AddressInfoStep oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.formData['country'] != _countryController.text) {
      _countryController.text = widget.formData['country'] ?? '';
    }
    if (widget.formData['province'] != _provinceController.text) {
      _provinceController.text = widget.formData['province'] ?? '';
    }
    if (widget.formData['district'] != _districtController.text) {
      _districtController.text = widget.formData['district'] ?? '';
    }
    if (widget.formData['sector'] != _sectorController.text) {
      _sectorController.text = widget.formData['sector'] ?? '';
    }
    if (widget.formData['cell'] != _cellController.text) {
      _cellController.text = widget.formData['cell'] ?? '';
    }
  }

  @override
  Widget build(BuildContext context) {
    TextField field(
      String label,
      IconData icon,
      TextEditingController controller,
      String key,
    ) {
      return TextField(
        decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
        controller: controller,
        textCapitalization: TextCapitalization.words,
        onChanged: (value) => widget.onChanged(key, value),
      );
    }

    final country = field('Country', Icons.public_rounded, _countryController, 'country');
    final province = field('Province', Icons.map_outlined, _provinceController, 'province');
    final district = field('District', Icons.location_city_outlined, _districtController, 'district');
    final sector = field('Sector', Icons.place_outlined, _sectorController, 'sector');
    final cell = field('Cell', Icons.home_outlined, _cellController, 'cell');

    return LayoutBuilder(
      builder: (context, c) {
        Widget pair(Widget a, Widget b) {
          // Short place names: two per line down to small phones.
          if (c.maxWidth < 300) {
            return Column(children: [a, const SizedBox(height: 10), b]);
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: a),
              const SizedBox(width: 10),
              Expanded(child: b),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            pair(country, province),
            const SizedBox(height: 12),
            pair(district, sector),
            const SizedBox(height: 12),
            cell,
          ],
        );
      },
    );
  }
}
