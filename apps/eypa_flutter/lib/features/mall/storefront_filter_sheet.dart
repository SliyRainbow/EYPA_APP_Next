import 'package:flutter/material.dart';
import '../../domain/models/commerce.dart';

String? validateStorefrontPriceRange(String rawMin, String rawMax) {
  final minText = rawMin.trim();
  final maxText = rawMax.trim();
  double? minVal;
  double? maxVal;
  if (minText.isNotEmpty) {
    minVal = double.tryParse(minText);
    if (minVal == null || !minVal.isFinite) {
      return '请输入有效的最低价格';
    }
    if (minVal < 0) {
      return '价格不能为负数';
    }
  }
  if (maxText.isNotEmpty) {
    maxVal = double.tryParse(maxText);
    if (maxVal == null || !maxVal.isFinite) {
      return '请输入有效的最高价格';
    }
    if (maxVal < 0) {
      return '价格不能为负数';
    }
  }
  if (minVal != null && maxVal != null && minVal > maxVal) {
    return '最低价不能高于最高价';
  }
  return null;
}

Future<StorefrontFilter?> showStorefrontFilterSheet(
  BuildContext context, {
  required StorefrontFilter initial,
}) => showModalBottomSheet<StorefrontFilter>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => StorefrontFilterSheet(initial: initial),
);

class StorefrontFilterButton extends StatelessWidget {
  const StorefrontFilterButton({
    super.key,
    required this.filter,
    required this.onPressed,
  });

  final StorefrontFilter filter;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = filter.isNotEmpty;
    final label = active ? '筛选(${filter.activeCount})' : '筛选';
    return TextButton(
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        minimumSize: const Size(0, 32),
        foregroundColor: active ? scheme.primary : scheme.onSurfaceVariant,
      ),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.tune_rounded, size: 15),
          const SizedBox(width: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class StorefrontActiveFilterBar extends StatelessWidget {
  const StorefrontActiveFilterBar({
    super.key,
    required this.filter,
    required this.onChanged,
    required this.onReset,
    this.padding = const EdgeInsets.fromLTRB(10, 0, 10, 6),
  });

  final StorefrontFilter filter;
  final ValueChanged<StorefrontFilter> onChanged;
  final VoidCallback onReset;
  final EdgeInsetsGeometry padding;

  String _priceRangeLabel() {
    final min = filter.minPrice?.trim() ?? '';
    final max = filter.maxPrice?.trim() ?? '';
    final isPoints = filter.currencyType == StorefrontCurrencyType.points;
    if (isPoints) {
      if (min.isNotEmpty && max.isNotEmpty) return '$min - $max 积分';
      if (min.isNotEmpty) return '≥ $min 积分';
      return '≤ $max 积分';
    }
    if (min.isNotEmpty && max.isNotEmpty) return '¥$min - ¥$max';
    if (min.isNotEmpty) return '≥ ¥$min';
    return '≤ ¥$max';
  }

  @override
  Widget build(BuildContext context) {
    if (filter.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: padding,
        child: Row(
          children: [
            if (filter.currencyType != null)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InputChip(
                  key: const ValueKey('storefront-chip-currency'),
                  visualDensity: VisualDensity.compact,
                  label: Text(filter.currencyType!.label),
                  onDeleted: () =>
                      onChanged(filter.copyWith(clearCurrencyType: true)),
                ),
              ),
            if (filter.hasPriceRange)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InputChip(
                  key: const ValueKey('storefront-chip-price'),
                  visualDensity: VisualDensity.compact,
                  label: Text(_priceRangeLabel()),
                  onDeleted: () => onChanged(
                    filter.copyWith(clearMinPrice: true, clearMaxPrice: true),
                  ),
                ),
              ),
            if (filter.inStockOnly)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InputChip(
                  key: const ValueKey('storefront-chip-in-stock'),
                  visualDensity: VisualDensity.compact,
                  label: const Text('仅看有货'),
                  onDeleted: () =>
                      onChanged(filter.copyWith(inStockOnly: false)),
                ),
              ),
            TextButton(
              key: const ValueKey('storefront-filter-clear-all'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 30),
                foregroundColor: scheme.primary,
              ),
              onPressed: onReset,
              child: const Text('重置'),
            ),
          ],
        ),
      ),
    );
  }
}

class StorefrontFilterSheet extends StatefulWidget {
  const StorefrontFilterSheet({super.key, required this.initial});

  final StorefrontFilter initial;

  @override
  State<StorefrontFilterSheet> createState() => _StorefrontFilterSheetState();
}

class _StorefrontFilterSheetState extends State<StorefrontFilterSheet> {
  late StorefrontCurrencyType? _currencyType;
  late final TextEditingController _minPriceController;
  late final TextEditingController _maxPriceController;
  late bool _inStockOnly;
  String? _priceError;

  @override
  void initState() {
    super.initState();
    _currencyType = widget.initial.currencyType;
    _minPriceController = TextEditingController(
      text: widget.initial.minPrice ?? '',
    );
    _maxPriceController = TextEditingController(
      text: widget.initial.maxPrice ?? '',
    );
    _inStockOnly = widget.initial.inStockOnly;
  }

  @override
  void dispose() {
    _minPriceController.dispose();
    _maxPriceController.dispose();
    super.dispose();
  }

  void _onPriceChanged(String _) {
    if (_priceError != null) {
      setState(() => _priceError = null);
    }
  }

  void _reset() {
    setState(() {
      _currencyType = null;
      _minPriceController.clear();
      _maxPriceController.clear();
      _inStockOnly = false;
      _priceError = null;
    });
  }

  void _apply() {
    final error = validateStorefrontPriceRange(
      _minPriceController.text,
      _maxPriceController.text,
    );
    if (error != null) {
      setState(() => _priceError = error);
      return;
    }
    final minText = _minPriceController.text.trim();
    final maxText = _maxPriceController.text.trim();
    Navigator.of(context).pop(
      StorefrontFilter(
        currencyType: _currencyType,
        minPrice: minText.isEmpty ? null : minText,
        maxPrice: maxText.isEmpty ? null : maxText,
        inStockOnly: _inStockOnly,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isPoints = _currencyType == StorefrontCurrencyType.points;
    final currencyHint = switch (_currencyType) {
      StorefrontCurrencyType.points => '按积分价格筛选（积分与余额互不换算）',
      StorefrontCurrencyType.cash => '按余额(现金)价格筛选（积分与余额互不换算）',
      null => '未指定币种时默认按余额(现金)价格筛选（积分与余额互不换算）',
    };

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '筛选商品',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '支付币种',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  key: const ValueKey('storefront-filter-currency-all'),
                  label: const Text('全部'),
                  selected: _currencyType == null,
                  onSelected: (_) => setState(() => _currencyType = null),
                ),
                ChoiceChip(
                  key: const ValueKey('storefront-filter-currency-cash'),
                  label: Text(StorefrontCurrencyType.cash.label),
                  selected: _currencyType == StorefrontCurrencyType.cash,
                  onSelected: (_) => setState(
                    () => _currencyType = StorefrontCurrencyType.cash,
                  ),
                ),
                ChoiceChip(
                  key: const ValueKey('storefront-filter-currency-points'),
                  label: Text(StorefrontCurrencyType.points.label),
                  selected: _currencyType == StorefrontCurrencyType.points,
                  onSelected: (_) => setState(
                    () => _currencyType = StorefrontCurrencyType.points,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              '价格区间',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              currencyHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('storefront-filter-min-price'),
                    controller: _minPriceController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: _onPriceChanged,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '最低价',
                      prefixText: isPoints ? null : '¥ ',
                      suffixText: isPoints ? '积分' : null,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    '—',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
                Expanded(
                  child: TextField(
                    key: const ValueKey('storefront-filter-max-price'),
                    controller: _maxPriceController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: _onPriceChanged,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '最高价',
                      prefixText: isPoints ? null : '¥ ',
                      suffixText: isPoints ? '积分' : null,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            if (_priceError != null) ...[
              const SizedBox(height: 8),
              Text(
                _priceError!,
                key: const ValueKey('storefront-filter-price-error'),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
            const SizedBox(height: 12),
            SwitchListTile(
              key: const ValueKey('storefront-filter-in-stock'),
              contentPadding: EdgeInsets.zero,
              title: const Text('仅看有货'),
              subtitle: const Text('隐藏已售罄商品'),
              value: _inStockOnly,
              onChanged: (value) => setState(() => _inStockOnly = value),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('storefront-filter-reset'),
                    onPressed: _reset,
                    child: const Text('重置'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    key: const ValueKey('storefront-filter-apply'),
                    onPressed: _apply,
                    child: const Text('应用'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
