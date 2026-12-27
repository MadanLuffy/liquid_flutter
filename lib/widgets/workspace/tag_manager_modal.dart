import 'package:flutter/material.dart';

import '../../models/app_models.dart';
import '../../services/library_service.dart';
import '../../theme/app_theme.dart';

/// Phase 3.3 Tag Manager modal for creating, renaming, recoloring,
/// categorizing, and deleting custom issue tags.
Future<void> showTagManagerModal(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => const _TagManagerDialog(),
  );
}

class _TagManagerDialog extends StatefulWidget {
  const _TagManagerDialog();

  @override
  State<_TagManagerDialog> createState() => _TagManagerDialogState();
}

class _TagManagerDialogState extends State<_TagManagerDialog> {
  final _labelCtrl = TextEditingController();
  final _catCtrl = TextEditingController(text: 'Custom');
  int _selectedColor = 0xFF2563EB;

  static const _palette = [
    0xFF2563EB,
    0xFF0F766E,
    0xFFDC2626,
    0xFFD97706,
    0xFF7C3AED,
    0xFFEC4899,
    0xFF059669,
    0xFF475569,
  ];

  @override
  void dispose() {
    _labelCtrl.dispose();
    _catCtrl.dispose();
    super.dispose();
  }

  void _addTag() {
    final label = _labelCtrl.text.trim();
    if (label.isEmpty) return;
    final id = label
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    LibraryService.instance.updateSettings((s) {
      s.customTags.add(
        CustomTag(
          id: id.isEmpty ? newId('tag_') : id,
          label: label,
          color: _selectedColor,
          category: _catCtrl.text.trim().isEmpty ? 'General' : _catCtrl.text.trim(),
        ),
      );
    });
    _labelCtrl.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tags = LibraryService.instance.settings.customTags;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.label_outline_rounded, size: 18, color: AppTheme.brand),
          SizedBox(width: 8),
          Text('Custom Tags'),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _labelCtrl,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'New tag name (e.g. Damages)',
                    ),
                    onSubmitted: (_) => _addTag(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _catCtrl,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'Category',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final c in _palette)
                  GestureDetector(
                    onTap: () => setState(() => _selectedColor = c),
                    child: Container(
                      width: 20,
                      height: 20,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        color: colorFromInt(c),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _selectedColor == c ? Colors.black : Colors.transparent,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: _addTag,
                  icon: const Icon(Icons.add_rounded, size: 15),
                  label: const Text('Add'),
                  style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: tags.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'No custom tags yet. All ${AppTheme.issueTags.length} built-in legal issue tags remain available.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: context.textMuted),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: tags.length,
                      separatorBuilder: (_, _) => Divider(height: 1, color: context.border),
                      itemBuilder: (_, i) {
                        final t = tags[i];
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                          leading: CircleAvatar(
                            radius: 8,
                            backgroundColor: colorFromInt(t.color),
                          ),
                          title: Text(t.label, style: const TextStyle(fontSize: 13)),
                          subtitle: Text(
                            '${t.category} · ${t.id}',
                            style: TextStyle(fontSize: 11, color: context.textMuted),
                          ),
                          trailing: IconButton(
                            iconSize: 15,
                            tooltip: 'Delete tag',
                            onPressed: () {
                              LibraryService.instance.updateSettings(
                                (s) => s.customTags.removeAt(i),
                              );
                              setState(() {});
                            },
                            icon: const Icon(Icons.delete_outline_rounded),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
      ],
    );
  }
}
