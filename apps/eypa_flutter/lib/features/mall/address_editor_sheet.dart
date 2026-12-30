import 'package:flutter/material.dart';

import '../../core/utils/error_formatter.dart';
import '../../domain/models/commerce.dart';

class AddressEditorSheet extends StatefulWidget {
  const AddressEditorSheet({
    super.key,
    required this.onSave,
    this.initial,
    this.defaultMakeDefault = true,
  });

  final Future<ShippingAddress?> Function(ShippingAddressDraft draft) onSave;
  final ShippingAddress? initial;
  final bool defaultMakeDefault;

  @override
  State<AddressEditorSheet> createState() => _AddressEditorSheetState();
}

class _AddressEditorSheetState extends State<AddressEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _province;
  late final TextEditingController _city;
  late final TextEditingController _district;
  late final TextEditingController _detail;
  late bool _makeDefault;
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _name = TextEditingController(text: initial?.receiverName ?? '');
    _phone = TextEditingController(text: initial?.receiverPhone ?? '');
    _province = TextEditingController(text: initial?.province ?? '');
    _city = TextEditingController(text: initial?.city ?? '');
    _district = TextEditingController(text: initial?.district ?? '');
    _detail = TextEditingController(text: initial?.detail ?? '');
    _makeDefault = initial?.defaultAddress ?? widget.defaultMakeDefault;
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _province.dispose();
    _city.dispose();
    _district.dispose();
    _detail.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_name.text.trim().isEmpty ||
        _phone.text.trim().isEmpty ||
        _province.text.trim().isEmpty ||
        _city.text.trim().isEmpty ||
        _detail.text.trim().isEmpty) {
      setState(() => _error = '请填写完整的收件人、联系电话、省市与详细地址');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.onSave(
        ShippingAddressDraft(
          receiverName: _name.text.trim(),
          receiverPhone: _phone.text.trim(),
          province: _province.text.trim(),
          city: _city.text.trim(),
          district: _district.text.trim(),
          detail: _detail.text.trim(),
          postalCode: widget.initial?.postalCode ?? '',
          makeDefault: _makeDefault,
        ),
      );
      if (mounted && saved != null) {
        Navigator.pop(context, saved);
      } else if (mounted) {
        setState(() => _saving = false);
      }
    } catch (exception) {
      if (mounted) {
        setState(() {
          _error = formatUserError(exception, fallback: '保存收货地址失败，请稍后重试');
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _isEditing ? '编辑收货地址' : '新增收货地址',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              enabled: !_saving,
              decoration: const InputDecoration(labelText: '收货人姓名'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phone,
              enabled: !_saving,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: '手机号码'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _province,
                    enabled: !_saving,
                    decoration: const InputDecoration(labelText: '省份/直辖市'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _city,
                    enabled: !_saving,
                    decoration: const InputDecoration(labelText: '城市'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _district,
                    enabled: !_saving,
                    decoration: const InputDecoration(labelText: '区/县'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _detail,
              enabled: !_saving,
              minLines: 2,
              maxLines: 3,
              decoration: const InputDecoration(labelText: '详细街道门牌地址'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('设为默认收货地址'),
              value: _makeDefault,
              onChanged: _saving
                  ? null
                  : (v) => setState(() => _makeDefault = v),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(_error!, style: TextStyle(color: scheme.error)),
              ),
            const SizedBox(height: 6),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.onPrimary,
                      ),
                    )
                  : const Text('保存地址'),
            ),
          ],
        ),
      ),
    );
  }
}
