import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/app_models.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/export_service.dart';
import '../services/file_pick_helper.dart';
import '../services/library_service.dart';
import '../theme/app_theme.dart';
import 'app_widgets.dart';

Future<void> showSettingsDialog(BuildContext context) async {
  final lib = LibraryService.instance;
  var serverStatus = 'Check whether the Briefly API is running on port 3002.';
  var serverOk = false;
  var checking = false;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final s = lib.settings;
        return Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580, maxHeight: 680),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 20, 16, 12),
                  child: Row(
                    children: [
                      Text('Settings', style: Theme.of(ctx).dialogTheme.titleTextStyle),
                      const Spacer(),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, size: 19),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionTitle(ctx, 'Workspace'),
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: s.showWorkspaceGrid,
                          title: const Text('Show workspace grid', style: TextStyle(fontSize: 13.5)),
                          onChanged: (v) async {
                            await lib.updateSettings((x) => x.showWorkspaceGrid = v ?? true);
                            setS(() {});
                          },
                        ),
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: s.snapToGrid,
                          title: const Text('Snap cards to grid', style: TextStyle(fontSize: 13.5)),
                          onChanged: (v) async {
                            await lib.updateSettings((x) => x.snapToGrid = v ?? false);
                            setS(() {});
                          },
                        ),
                        const Divider(height: 24),
                        _sectionTitle(ctx, 'Matters'),
                        const SizedBox(height: 8),
                        Text('Default issue tag', style: TextStyle(fontSize: 12, color: ctx.textSoft)),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<String>(
                          initialValue: s.defaultIssueTag,
                          items: [
                            for (final t in AppTheme.issueTags)
                              DropdownMenuItem(
                                value: t.id,
                                child: Row(
                                  children: [
                                    Container(
                                      width: 9,
                                      height: 9,
                                      decoration: BoxDecoration(color: t.color, shape: BoxShape.circle),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(t.label, style: const TextStyle(fontSize: 13.5)),
                                  ],
                                ),
                              ),
                          ],
                          onChanged: (v) async {
                            if (v == null) return;
                            await lib.updateSettings((x) => x.defaultIssueTag = v);
                            setS(() {});
                          },
                        ),
                        const Divider(height: 24),
                        _sectionTitle(ctx, 'Citations'),
                        const SizedBox(height: 8),
                        Text('Pin cite format', style: TextStyle(fontSize: 12, color: ctx.textSoft)),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<String>(
                          initialValue: s.citationStyle,
                          items: const [
                            DropdownMenuItem(value: 'page', child: Text('Document & page (Doc, p. 12)')),
                            DropdownMenuItem(value: 'pageLine', child: Text('Short name & page')),
                            DropdownMenuItem(value: 'custom', child: Text('Custom template')),
                          ],
                          onChanged: (v) async {
                            if (v == null) return;
                            await lib.updateSettings((x) => x.citationStyle = v);
                            setS(() {});
                          },
                        ),
                        if (s.citationStyle == 'custom') ...[
                          const SizedBox(height: 10),
                          TextFormField(
                            initialValue: s.citationTemplate,
                            decoration: const InputDecoration(
                              labelText: 'Template',
                              hintText: '{short}, p. {page}',
                            ),
                            onChanged: (v) => lib.updateSettings((x) => x.citationTemplate = v),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Text(
                          'Example: ${lib.formatCitation(null, 12, fallbackDocName: "Smith Deposition.pdf")}',
                          style: TextStyle(fontSize: 12, color: ctx.textMuted),
                        ),
                        const Divider(height: 24),
                        _sectionTitle(ctx, 'Counsel chat'),
                        const SizedBox(height: 6),
                        Text(
                          'Counsel answers from your PDFs, clippings, and notes. When an OpenAI key is configured on the Briefly server, answers come from the server; otherwise they are built on this device.',
                          style: TextStyle(fontSize: 12.5, height: 1.45, color: ctx.textSoft),
                        ),
                        const Divider(height: 24),
                        _sectionTitle(ctx, 'Briefly server'),
                        const SizedBox(height: 6),
                        Text(
                          AuthService.instance.signedIn
                              ? 'Signed in as ${AuthService.instance.user!.email}. Accounts, community, and sharing are stored by the API.'
                              : 'Guest mode keeps everything on this device. Sign in to use the API.',
                          style: TextStyle(fontSize: 12.5, height: 1.45, color: ctx.textSoft),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: ctx.surface2,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: serverOk
                                  ? const Color(0xFF16A34A).withValues(alpha: 0.45)
                                  : ctx.border,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                serverOk ? Icons.cloud_done_outlined : Icons.cloud_queue_rounded,
                                size: 16,
                                color: serverOk ? const Color(0xFF16A34A) : ctx.textMuted,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  serverStatus,
                                  style: TextStyle(fontSize: 12, height: 1.4, color: ctx.textSoft),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: checking
                              ? null
                              : () async {
                                  setS(() {
                                    checking = true;
                                    serverStatus = 'Checking ${ApiService.baseUrl}…';
                                  });
                                  try {
                                    final health = await ApiService.health();
                                    setS(() {
                                      checking = false;
                                      serverOk = health.ok;
                                      serverStatus =
                                          'Connected - ${health.driver} - ${ApiService.baseUrl}';
                                    });
                                  } on ApiException catch (e) {
                                    setS(() {
                                      checking = false;
                                      serverOk = false;
                                      serverStatus = e.message;
                                    });
                                  }
                                },
                          icon: const Icon(Icons.wifi_tethering_rounded, size: 16),
                          label: Text(checking ? 'Checking…' : 'Check connection'),
                        ),
                        const Divider(height: 24),
                        _sectionTitle(ctx, 'Your data'),
                        const SizedBox(height: 6),
                        Text(
                          'Everything you create — matters, documents, highlights, and notes — is saved locally on this device.',
                          style: TextStyle(fontSize: 12.5, height: 1.45, color: ctx.textSoft),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () async {
                                try {
                                  final files = await pickDocumentFiles(
                                    dialogTitle: 'Restore .briefly backup',
                                    extensions: ['briefly', 'json'],
                                    allowMultiple: false,
                                  );
                                  if (files.isEmpty) return;
                                  final imported = await lib.importBackupJson(utf8.decode(files.first.bytes));
                                  if (ctx.mounted) {
                                    showAppToast(
                                      ctx,
                                      imported != null
                                          ? 'Restored "${imported.name}"'
                                          : 'Could not read that backup file.',
                                      error: imported == null,
                                    );
                                  }
                                } catch (e) {
                                  if (ctx.mounted) showAppToast(ctx, 'Import failed: $e', error: true);
                                }
                              },
                              icon: const Icon(Icons.restore_page_outlined, size: 16),
                              label: const Text('Restore .briefly backup'),
                            ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppTheme.error,
                                side: BorderSide(color: AppTheme.error.withValues(alpha: 0.35)),
                              ),
                              onPressed: () async {
                                final ok = await confirmDialog(
                                  ctx,
                                  title: 'Reset workspace?',
                                  message:
                                      'This replaces all matters and notebooks for the current account with the seeded sample matter.',
                                  confirmLabel: 'Reset workspace',
                                );
                                if (!ok) return;
                                await lib.resetCurrentLibrary();
                                if (ctx.mounted) {
                                  Navigator.pop(ctx);
                                  showAppToast(ctx, 'Workspace reset to sample data');
                                }
                              },
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('Reset workspace'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 12, 22, 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      ElevatedButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Widget _sectionTitle(BuildContext context, String text) => Text(
      text,
      style: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
        color: context.textPrimary,
      ),
    );

Future<void> showHelpDialog(BuildContext context) async {
  const shortcuts = [
    ('Ctrl + J', 'Counsel chat — ask about the matter or brief a page'),
    ('Ctrl + K', 'Command palette'),
    ('Ctrl + Z / Shift + Z', 'Undo / redo'),
    ('Ctrl + F', 'Search matter'),
    ('Ctrl + 0', 'Fit workspace'),
    ('Ctrl + P', 'Print or export notes'),
    ('N', 'New note on the workspace'),
    ('Document / Files / Workspace', 'Toggle panes in the top bar'),
    ('Port dot → Card', 'Click a card side port, then another card, to ink-link'),
    ('Double-click canvas', 'Create a new counsel note anywhere on the workpad'),
    ('Notebooks: P / B / M / H / E / S / L / T / N / K / V', 'Pen, Pencil, Marker, Highlighter, Eraser, Shapes, Lasso, Text, Note, Sticker, Select'),
  ];
  await showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 16, 12),
              child: Row(
                children: [
                  Text('Keyboard shortcuts', style: Theme.of(ctx).dialogTheme.titleTextStyle),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded, size: 19),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.separated(
                padding: const EdgeInsets.all(20),
                itemCount: shortcuts.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) => Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: ctx.surface2,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: ctx.borderStrong),
                      ),
                      child: Text(
                        shortcuts[i].$1,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: ctx.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        shortcuts[i].$2,
                        style: TextStyle(fontSize: 13, height: 1.4, color: ctx.textSoft),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  ElevatedButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> showShareMatterDialog(
  BuildContext context, {
  Matter? matter,
  String initialEmail = '',
  List<String> community = const [],
  VoidCallback? onRequireLogin,
}) async {
  final lib = LibraryService.instance;
  final auth = AuthService.instance;
  final matters = lib.visibleMatters;
  Matter? selected = matter ?? (matters.length == 1 ? matters.first : null);
  final emailCtrl = TextEditingController(text: initialEmail);
  String role = 'edit';
  bool busy = false;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => ResponsiveDialog(
        title: 'Share matter',
        maxWidth: 440,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: ctx.surface2,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: ctx.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'MATTER',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: ctx.textSoft,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        selected!.name,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: ctx.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              Text(
                'Sends PDFs, notes, and workspace layout to someone in your community.',
                style: TextStyle(fontSize: 13, height: 1.45, color: ctx.textSoft),
              ),
              if (!auth.signedIn) ...[
                const SizedBox(height: 8),
                Text(
                  'Sign in to send matters to colleagues.',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: ctx.accent),
                ),
              ],
              if (matter == null) ...[
                const SizedBox(height: 12),
                Text('Matter', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: ctx.textSoft)),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: selected?.id,
                  hint: const Text('Select a matter'),
                  items: [
                    for (final m in matters)
                      DropdownMenuItem(
                        value: m.id,
                        child: Text(
                          m.client.isNotEmpty ? '${m.name} — ${m.client}' : m.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: auth.signedIn
                      ? (v) => setS(() => selected = matters.where((m) => m.id == v).firstOrNull)
                      : null,
                ),
              ],
              if (auth.signedIn && community.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Choose from community',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: ctx.textSoft),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final email in community)
                      ChoiceChip(
                        label: Text(email, style: const TextStyle(fontSize: 12.5)),
                        selected: emailCtrl.text.trim().toLowerCase() == email.toLowerCase(),
                        onSelected: (_) => setS(() => emailCtrl.text = email),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Text('Recipient email', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: ctx.textSoft)),
              const SizedBox(height: 6),
              TextField(
                controller: emailCtrl,
                enabled: auth.signedIn && selected != null,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(hintText: 'colleague@firm.com'),
              ),
              if (auth.signedIn) ...[
                const SizedBox(height: 12),
                Text('Access', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: ctx.textSoft)),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  items: const [
                    DropdownMenuItem(value: 'edit', child: Text('Can edit')),
                    DropdownMenuItem(value: 'comment', child: Text('Can comment')),
                    DropdownMenuItem(value: 'view', child: Text('View only')),
                  ],
                  onChanged: (v) => setS(() => role = v ?? 'edit'),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                  const SizedBox(width: 8),
                  if (!auth.signedIn)
                    ElevatedButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        onRequireLogin?.call();
                      },
                      child: const Text('Sign in'),
                    )
                  else
                    ElevatedButton(
                      onPressed: busy || selected == null
                          ? null
                          : () async {
                              setS(() => busy = true);
                              final share = await lib.shareMatter(selected!, emailCtrl.text, role: role);
                              if (!ctx.mounted) return;
                              setS(() => busy = false);
                              if (share == null) {
                                showAppToast(
                                  ctx,
                                  lib.lastShareError ?? 'Enter a valid colleague email.',
                                  error: true,
                                );
                              } else {
                                Navigator.pop(ctx);
                                showAppToast(context, 'Sent “${selected!.name}” to ${share.toEmail}');
                              }
                            },
                      child: Text(busy ? 'Sending…' : 'Send'),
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

class PaletteCommand {
  final String id;
  final String label;
  final String? hint;
  final IconData icon;
  final VoidCallback run;

  const PaletteCommand({
    required this.id,
    required this.label,
    this.hint,
    required this.icon,
    required this.run,
  });
}

Future<void> showCommandPaletteDialog(
  BuildContext context, {
  required List<PaletteCommand> commands,
  Matter? activeMatter,
}) async {
  final all = [
    ...commands,
    if (activeMatter != null)
      PaletteCommand(
        id: 'backup',
        label: 'Save backup — keep a .briefly copy of this matter',
        icon: Icons.save_alt_rounded,
        run: () => ExportService.instance.exportBackup(activeMatter),
      ),
    PaletteCommand(
      id: 'settings',
      label: 'Settings',
      hint: 'Ctrl+,',
      icon: Icons.settings_outlined,
      run: () => showSettingsDialog(context),
    ),
    PaletteCommand(
      id: 'help',
      label: 'Keyboard shortcuts',
      hint: '?',
      icon: Icons.keyboard_outlined,
      run: () => showHelpDialog(context),
    ),
  ];

  final ctrl = TextEditingController();
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final q = ctrl.text.trim().toLowerCase();
        final filtered = all.where((c) => c.label.toLowerCase().contains(q)).toList();
        return Dialog(
          alignment: Alignment.topCenter,
          insetPadding: const EdgeInsets.only(top: 72, left: 16, right: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 18, color: ctx.textMuted),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: ctrl,
                          autofocus: true,
                          onChanged: (_) => setS(() {}),
                          onSubmitted: (_) {
                            if (filtered.isNotEmpty) {
                              Navigator.pop(ctx);
                              filtered.first.run();
                            }
                          },
                          decoration: const InputDecoration(
                            hintText: 'Run a command…',
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: ctx.surface2,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: ctx.borderStrong),
                        ),
                        child: Text('Esc', style: TextStyle(fontSize: 11, color: ctx.textSoft)),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 380),
                  child: filtered.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text('No matching commands', style: TextStyle(color: ctx.textSoft)),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          padding: const EdgeInsets.all(8),
                          itemCount: filtered.length,
                          itemBuilder: (_, i) {
                            final cmd = filtered[i];
                            final first = i == 0 && q.isNotEmpty;
                            return InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () {
                                Navigator.pop(ctx);
                                cmd.run();
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                decoration: BoxDecoration(
                                  color: first ? ctx.activeBg : null,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 30,
                                      height: 30,
                                      decoration: BoxDecoration(
                                        color: first ? null : ctx.surfaceHover,
                                        gradient: first ? AppTheme.brandGradient : null,
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      child: Icon(
                                        cmd.icon,
                                        size: 15,
                                        color: first ? Colors.white : ctx.textSoft,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        cmd.label,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 13.5, color: ctx.textPrimary),
                                      ),
                                    ),
                                    if (cmd.hint != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: ctx.surface2,
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: ctx.borderStrong),
                                        ),
                                        child: Text(
                                          cmd.hint!,
                                          style: TextStyle(fontSize: 11, color: ctx.textSoft),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
