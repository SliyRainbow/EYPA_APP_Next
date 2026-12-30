import 'package:flutter/material.dart';
import '../../design_system/components/discard_changes_dialog.dart';
import '../../domain/models/user_profile.dart';
import 'profile_view_model.dart';

Future<void> showEditProfileSheet(
  BuildContext context, {
  required ProfileViewModel model,
}) async {
  final current = model.profile;
  if (current == null || !model.isLoggedIn) return;
  final updated = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => EditProfileSheet(model: model, initial: current),
  );
  if (updated == true && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('个人资料已保存')));
  }
}

class EditProfileSheet extends StatefulWidget {
  const EditProfileSheet({
    super.key,
    required this.model,
    required this.initial,
  });

  final ProfileViewModel model;
  final UserProfile initial;

  @override
  State<EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<EditProfileSheet> {
  late final TextEditingController _nickname;
  late final TextEditingController _bio;
  late final TextEditingController _race;
  late final TextEditingController _location;
  late final TextEditingController _birthday;
  late final String _initialNickname;
  late final String _initialBio;
  late final String _initialRace;
  late final String _initialLocation;
  late final String _initialBirthday;
  late final String _initialGender;
  late String _gender;
  bool _dirty = false;
  bool _allowPop = false;
  bool _confirmingDiscard = false;

  static const _genderOptions = [
    (code: 'UNKNOWN', label: '保密'),
    (code: 'MALE', label: '男'),
    (code: 'FEMALE', label: '女'),
    (code: 'OTHER', label: '其他'),
  ];

  static const _racePresets = ['陆马', '独角兽', '飞马', '天角兽', '水晶小马', '幻形灵'];

  bool get _isDirty =>
      _nickname.text != _initialNickname ||
      _bio.text != _initialBio ||
      _race.text != _initialRace ||
      _location.text != _initialLocation ||
      _birthday.text != _initialBirthday ||
      _gender != _initialGender;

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
    final p = widget.initial;
    _initialNickname = p.name;
    _initialBio = p.description;
    _initialRace = p.race;
    _initialLocation = p.location;
    _initialBirthday = p.birthday;
    _nickname = TextEditingController(text: _initialNickname)
      ..addListener(_syncDirty);
    _bio = TextEditingController(text: _initialBio)..addListener(_syncDirty);
    _race = TextEditingController(text: _initialRace)..addListener(_syncDirty);
    _location = TextEditingController(text: _initialLocation)
      ..addListener(_syncDirty);
    _birthday = TextEditingController(text: _initialBirthday)
      ..addListener(_syncDirty);
    final rawGender = p.gender.toUpperCase();
    _initialGender = rawGender == 'SECRET'
        ? 'UNKNOWN'
        : (_genderOptions.any((item) => item.code == rawGender)
              ? rawGender
              : 'UNKNOWN');
    _gender = _initialGender;
  }

  @override
  void dispose() {
    _nickname.removeListener(_syncDirty);
    _bio.removeListener(_syncDirty);
    _race.removeListener(_syncDirty);
    _location.removeListener(_syncDirty);
    _birthday.removeListener(_syncDirty);
    _nickname.dispose();
    _bio.dispose();
    _race.dispose();
    _location.dispose();
    _birthday.dispose();
    super.dispose();
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    final initialDate =
        DateTime.tryParse(_birthday.text.trim()) ??
        DateTime(now.year - 18, 1, 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate.isAfter(now) ? now : initialDate,
      firstDate: DateTime(1950),
      lastDate: now,
    );
    if (picked != null) {
      final formatted =
          '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      setState(() => _birthday.text = formatted);
    }
  }

  Future<void> _save() async {
    final name = _nickname.text.trim();
    if (name.isEmpty) return;
    final ok = await widget.model.updateProfile(
      UserProfilePatch(
        nickname: name,
        bio: _bio.text.trim(),
        gender: _gender,
        race: _race.text.trim(),
        location: _location.text.trim(),
        birthday: _birthday.text.trim().isEmpty ? null : _birthday.text.trim(),
      ),
    );
    if (mounted && ok) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: widget.model,
      builder: (context, _) => PopScope(
        canPop: _allowPop || (!_isDirty && !widget.model.busy),
        onPopInvokedWithResult: (didPop, _) {
          if (didPop || widget.model.busy) return;
          if (_isDirty) {
            _confirmDiscard();
          }
        },
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('编辑个人资料', style: theme.textTheme.titleLarge),
                    ),
                    FilledButton(
                      onPressed: widget.model.busy ? null : _save,
                      child: widget.model.busy
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('保存'),
                    ),
                  ],
                ),
                if (widget.model.actionError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    widget.model.actionError!,
                    style: TextStyle(color: scheme.error),
                  ),
                ],
                const SizedBox(height: 16),
                TextField(
                  controller: _nickname,
                  enabled: !widget.model.busy,
                  maxLength: 32,
                  decoration: const InputDecoration(labelText: '昵称'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _bio,
                  enabled: !widget.model.busy,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    labelText: '个人简介',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 10),
                Text('性别', style: theme.textTheme.labelLarge),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final option in _genderOptions)
                      ChoiceChip(
                        label: Text(option.label),
                        selected: _gender == option.code,
                        onSelected: widget.model.busy
                            ? null
                            : (_) => setState(() {
                                _gender = option.code;
                                _dirty = _isDirty;
                              }),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _race,
                  enabled: !widget.model.busy,
                  decoration: const InputDecoration(
                    labelText: '种族设定',
                    hintText: '如：独角兽、飞马、陆马…',
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final preset in _racePresets)
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(preset),
                        onPressed: widget.model.busy
                            ? null
                            : () => setState(() => _race.text = preset),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _location,
                        enabled: !widget.model.busy,
                        decoration: const InputDecoration(
                          labelText: '所在地',
                          hintText: '如：小马谷 / 坎特洛特',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _birthday,
                        readOnly: true,
                        enabled: !widget.model.busy,
                        onTap: _pickBirthday,
                        decoration: InputDecoration(
                          labelText: '生日',
                          hintText: 'YYYY-MM-DD',
                          suffixIcon: IconButton(
                            tooltip: '选择日期',
                            onPressed: widget.model.busy ? null : _pickBirthday,
                            icon: const Icon(Icons.calendar_today_outlined),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
