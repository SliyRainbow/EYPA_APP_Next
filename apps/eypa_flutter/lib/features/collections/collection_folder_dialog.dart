import 'package:flutter/material.dart';
import '../../design_system/components/discard_changes_dialog.dart';
import '../../domain/models/collection_folder.dart';

typedef CollectionFolderFormResult = ({
  String name,
  String description,
  CollectionVisibility visibility,
});

Future<CollectionFolderFormResult?> showCollectionFolderDialog(
  BuildContext context, {
  CollectionFolder? existing,
}) => showDialog<CollectionFolderFormResult>(
  context: context,
  builder: (_) => _CollectionFolderDialog(existing: existing),
);

class _CollectionFolderDialog extends StatefulWidget {
  const _CollectionFolderDialog({this.existing});

  final CollectionFolder? existing;

  @override
  State<_CollectionFolderDialog> createState() =>
      _CollectionFolderDialogState();
}

class _CollectionFolderDialogState extends State<_CollectionFolderDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  late final String _initialName;
  late final String _initialDesc;
  late final CollectionVisibility _initialVisibility;
  late CollectionVisibility _visibility;
  bool _dirty = false;
  bool _allowPop = false;
  bool _confirmingDiscard = false;
  String? _nameError;

  bool get _isDirty =>
      _nameController.text != _initialName ||
      _descController.text != _initialDesc ||
      _visibility != _initialVisibility;

  void _syncDirty() {
    final next = _isDirty;
    if (next != _dirty && mounted) {
      setState(() => _dirty = next);
    }
  }

  Future<void> _confirmDiscard() async {
    if (_confirmingDiscard || !mounted) return;
    _confirmingDiscard = true;
    try {
      final discard = await showDiscardChangesDialog(context);
      if (discard && mounted) {
        setState(() => _allowPop = true);
        Navigator.of(context).pop();
      }
    } finally {
      _confirmingDiscard = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _initialName = widget.existing?.name ?? '';
    _initialDesc = widget.existing?.description ?? '';
    _initialVisibility =
        widget.existing?.visibility ?? CollectionVisibility.publicCollection;
    _nameController = TextEditingController(text: _initialName)
      ..addListener(_syncDirty);
    _descController = TextEditingController(text: _initialDesc)
      ..addListener(_syncDirty);
    _visibility = _initialVisibility;
  }

  @override
  void dispose() {
    _nameController.removeListener(_syncDirty);
    _descController.removeListener(_syncDirty);
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = '请输入收藏夹名称');
      return;
    }
    Navigator.of(context).pop((
      name: name,
      description: _descController.text.trim(),
      visibility: _visibility,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return PopScope(
      canPop: _allowPop || !_isDirty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_isDirty) {
          _confirmDiscard();
        }
      },
      child: AlertDialog(
        title: Text(isEdit ? '编辑收藏夹' : '新建收藏夹'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('folder-dialog-name-input'),
                controller: _nameController,
                maxLength: 100,
                autofocus: !isEdit,
                textInputAction: TextInputAction.next,
                onChanged: (_) {
                  if (_nameError != null) setState(() => _nameError = null);
                },
                decoration: InputDecoration(
                  labelText: '收藏夹名称',
                  hintText: '例如：精选动画、参考画集',
                  errorText: _nameError,
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('folder-dialog-desc-input'),
                controller: _descController,
                maxLength: 500,
                maxLines: 3,
                minLines: 1,
                decoration: const InputDecoration(
                  labelText: '简介（选填）',
                  hintText: '写一句关于这个收藏夹的说明',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                key: const ValueKey('folder-dialog-visibility-switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('公开收藏夹'),
                subtitle: Text(
                  _visibility == CollectionVisibility.publicCollection
                      ? '其他人可以在你的主页浏览此收藏夹'
                      : '仅自己可见，不会对其他用户展示',
                ),
                value: _visibility == CollectionVisibility.publicCollection,
                onChanged: (isPublic) => setState(() {
                  _visibility = isPublic
                      ? CollectionVisibility.publicCollection
                      : CollectionVisibility.privateCollection;
                  _dirty = _isDirty;
                }),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('folder-dialog-submit'),
            onPressed: _submit,
            child: Text(isEdit ? '保存' : '创建'),
          ),
        ],
      ),
    );
  }
}
