import 'package:flutter/material.dart';

import '../../core/utils/error_formatter.dart';
import '../../domain/models/recommendation_preferences.dart';

class InterestOnboardingSheet extends StatefulWidget {
  const InterestOnboardingSheet({
    super.key,
    required this.overview,
    required this.onSave,
    required this.onSkip,
  });

  final InterestOverview overview;
  final Future<void> Function(List<int> tagIds) onSave;
  final Future<void> Function() onSkip;

  @override
  State<InterestOnboardingSheet> createState() =>
      _InterestOnboardingSheetState();
}

class _InterestOnboardingSheetState extends State<InterestOnboardingSheet> {
  late final Set<int> _selectedIds;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedIds = {
      for (final option in widget.overview.options)
        if (option.selected) option.tagId,
    };
  }

  Future<void> _submitSave() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final ordered = [
        for (final option in widget.overview.options)
          if (_selectedIds.contains(option.tagId)) option.tagId,
      ];
      await widget.onSave(ordered);
      if (mounted) Navigator.of(context).pop(true);
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = formatUserError(exception, fallback: '保存兴趣偏好失败，请稍后重试');
      });
    }
  }

  Future<void> _submitSkip() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.onSkip();
      if (mounted) Navigator.of(context).pop(false);
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = formatUserError(exception, fallback: '操作失败，请稍后重试');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return PopScope(
      canPop: !_submitting,
      child: Padding(
        key: const ValueKey('interest-onboarding-sheet'),
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.auto_awesome_outlined, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('选择你感兴趣的内容', style: theme.textTheme.titleLarge),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '挑选几个感兴趣的标签，我们会据此优化你的推荐内容，随时可在设置中调整。',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in widget.overview.options)
                    FilterChip(
                      key: ValueKey('onboarding-interest-chip-${option.tagId}'),
                      label: Text(option.name),
                      selected: _selectedIds.contains(option.tagId),
                      onSelected: _submitting
                          ? null
                          : (selected) {
                              setState(() {
                                if (selected) {
                                  _selectedIds.add(option.tagId);
                                } else {
                                  _selectedIds.remove(option.tagId);
                                }
                              });
                            },
                    ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.error,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('onboarding-skip-button'),
                      onPressed: _submitting ? null : _submitSkip,
                      child: const Text('跳过'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('onboarding-save-button'),
                      onPressed: _submitting ? null : _submitSave,
                      child: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              _selectedIds.isEmpty
                                  ? '保存'
                                  : '保存 (${_selectedIds.length})',
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
