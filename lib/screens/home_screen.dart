import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/app_models.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/export_service.dart';
import '../services/file_pick_helper.dart';
import '../services/library_service.dart';
import '../services/storage_service.dart';
import '../services/theme_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/app_modals.dart';
import '../widgets/app_widgets.dart';
import '../widgets/brand_mark.dart';
import '../widgets/download_app_modal.dart';
import '../widgets/workspace/global_search_modal.dart';
import 'auth_screen.dart';
import 'notebook_screen.dart';
import 'workspace_screen.dart';

enum HomeView { library, shared, sent, community, notebooks }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _nbTitleCtrl = TextEditingController();
  final TextEditingController _communityEmailCtrl = TextEditingController();

  HomeView _view = HomeView.library;
  String _query = '';
  String? _activeFolderId;
  bool _busy = false;
  final Set<String> _selectedMatterIds = {};
  List<String> _communityMembers = [];

  // Notebooks create card state (matches NotebooksPage.tsx)
  NotebookMode _nbMode = NotebookMode.pages;
  int _nbCoverColor = AppTheme.notebookCovers.first.toARGB32();

  LibraryService get _lib => LibraryService.instance;
  AuthService get _auth => AuthService.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCommunity());
    unawaited(_lib.refreshSharesFromServer());
    _lib.addListener(_onChanged);
  }

  @override
  void dispose() {
    _lib.removeListener(_onChanged);
    _searchCtrl.dispose();
    _nbTitleCtrl.dispose();
    _communityEmailCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  String get _communityStorageKey => 'community_list_${_auth.ownerKey}';

  Future<void> _loadCommunity() async {
    final raw = StorageService.instance.getString(_communityStorageKey);
    if (raw != null) {
      try {
        final list = jsonDecode(raw) as List;
        if (mounted)
          setState(() => _communityMembers = list.whereType<String>().toList());
      } catch (_) {}
    }
    if (!_auth.signedIn || !_auth.online) return;
    try {
      final contacts = await ApiService.contacts();
      if (!mounted) return;
      setState(() => _communityMembers = contacts.map((c) => c.email).toList());
      await _saveCommunity();
    } on ApiException catch (e) {
      debugPrint('Could not load community: ${e.message}');
    }
  }

  Future<void> _saveCommunity() async {
    await StorageService.instance.setString(
      _communityStorageKey,
      jsonEncode(_communityMembers),
    );
  }

  Future<void> _addCommunityPerson() async {
    final email = _communityEmailCtrl.text.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _toast('Enter a valid colleague email address.', error: true);
      return;
    }
    if (_communityMembers.contains(email)) {
      _toast('That person is already in your community.');
      return;
    }
    if (_auth.signedIn) {
      if (!_auth.online) {
        _toast(
          'The Briefly server is not connected. Start it on port 3002.',
          error: true,
        );
        return;
      }
      try {
        await ApiService.addContact(email);
      } on ApiException catch (e) {
        _toast(e.message, error: true);
        return;
      }
    }
    if (!mounted) return;
    setState(() => _communityMembers.add(email));
    _communityEmailCtrl.clear();
    await _saveCommunity();
    _toast('Added $email to your community');
  }

  Future<void> _removeCommunityPerson(String email) async {
    if (_auth.signedIn && _auth.online) {
      try {
        await ApiService.removeContact(email);
      } on ApiException catch (e) {
        _toast(e.message, error: true);
        return;
      }
    }
    if (!mounted) return;
    setState(() => _communityMembers.remove(email));
    await _saveCommunity();
  }

  void _toast(String message, {bool error = false}) =>
      showAppToast(context, message, error: error);

  Future<void> _openMatter(Matter matter) async {
    await _lib.touchMatter(matter);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => WorkspaceScreen(matter: matter)),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openNotebook(Notebook notebook) async {
    notebook.lastOpenedAt = nowMs();
    await _lib.saveNotebook(notebook, notify: false);
    if (!mounted) return;
    if (notebook.mode == NotebookMode.freehand) {
      final virtualMatter =
          _lib.visibleMatters
              .where((m) => m.id == 'nb_ws_${notebook.id}')
              .firstOrNull ??
          await _lib.createMatter(name: notebook.title);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              WorkspaceScreen(matter: virtualMatter, isFreehandNotebook: true),
        ),
      );
    } else {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => NotebookScreen(notebook: notebook)),
      );
    }
    if (mounted) setState(() {});
  }

  Future<List<PdfInput>> _pickPdfs() async {
    try {
      final files = await pickDocumentFiles(
        dialogTitle: 'Open PDFs',
        extensions: const ['pdf'],
        allowMultiple: true,
      );
      return [
        for (final f in files)
          if (f.bytes.isNotEmpty) PdfInput(f.name, f.bytes),
      ];
    } catch (e) {
      _toast('Could not pick PDFs: $e', error: true);
      return [];
    }
  }

  Future<void> _importBackupDirectly() async {
    try {
      final files = await pickDocumentFiles(
        dialogTitle: 'Import .briefly backup',
        extensions: const ['briefly', 'json'],
        allowMultiple: false,
      );
      if (files.isEmpty) return;
      final matter = await _lib.importBackupJson(
        utf8.decode(files.first.bytes),
      );
      if (!mounted) return;
      if (matter == null) {
        _toast('Could not read that backup file.', error: true);
      } else {
        _toast('Imported "${matter.name}"');
        await _openMatter(matter);
      }
    } catch (e) {
      if (mounted) _toast('Backup import failed: $e', error: true);
    }
  }

  Future<void> _moveMatterToFolderDialog(Matter matter) async {
    final folders = _lib.visibleFolders;
    await showDialog<void>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: 'Move to folder',
        maxWidth: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              dense: true,
              leading: const Icon(Icons.home_outlined, size: 18),
              title: const Text('Library root (No folder)'),
              selected: matter.folderId == null,
              onTap: () async {
                await _lib.moveMatterToFolder(matter, null);
                if (ctx.mounted) Navigator.pop(ctx);
              },
            ),
            for (final f in folders)
              ListTile(
                dense: true,
                leading: const Icon(Icons.folder_outlined, size: 18),
                title: Text(f.name),
                selected: matter.folderId == f.id,
                onTap: () async {
                  await _lib.moveMatterToFolder(matter, f.id);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
            if (folders.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No folders yet. Create one first.',
                  style: TextStyle(fontSize: 12.5, color: ctx.textSoft),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openPdfsDirectly() async {
    final files = await _pickPdfs();
    if (files.isEmpty) return;
    final name = files.length == 1
        ? files.first.name.replaceAll(RegExp(r'\.[^.]+$'), '')
        : '${files.length} documents';
    final matter = await _lib.createMatter(
      name: name,
      folderId: _activeFolderId,
      pdfs: files,
    );
    if (!mounted) return;
    setState(() => _view = HomeView.library);
    await _openMatter(matter);
  }

  Future<void> _showNewMatterModal() async {
    final nameCtrl = TextEditingController();
    final clientCtrl = TextEditingController();
    final docketCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: 'New matter',
        maxWidth: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Caption',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: ctx.textSoft,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'Smith v. Apex'),
            ),
            const SizedBox(height: 12),
            Text(
              'Client',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: ctx.textSoft,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: clientCtrl,
              decoration: const InputDecoration(hintText: 'Apex Holdings LLC'),
            ),
            const SizedBox(height: 12),
            Text(
              'Docket / matter no.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: ctx.textSoft,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: docketCtrl,
              decoration: const InputDecoration(hintText: '1:24-cv-01842'),
              onSubmitted: (_) async {
                Navigator.pop(ctx);
                final m = await _lib.createMatter(
                  name: nameCtrl.text,
                  client: clientCtrl.text,
                  docket: docketCtrl.text,
                  folderId: _activeFolderId,
                );
                if (mounted) await _openMatter(m);
              },
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    final m = await _lib.createMatter(
                      name: nameCtrl.text,
                      client: clientCtrl.text,
                      docket: docketCtrl.text,
                      folderId: _activeFolderId,
                    );
                    if (mounted) await _openMatter(m);
                  },
                  child: const Text('Create'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showNewFolderModal() async {
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: 'New folder',
        maxWidth: 400,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Name',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: ctx.textSoft,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Commercial Litigation',
              ),
              onSubmitted: (_) async {
                if (ctrl.text.trim().isEmpty) return;
                Navigator.pop(ctx);
                await _lib.createFolder(ctrl.text, parentId: _activeFolderId);
              },
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: () async {
                    if (ctrl.text.trim().isEmpty) return;
                    Navigator.pop(ctx);
                    await _lib.createFolder(
                      ctrl.text,
                      parentId: _activeFolderId,
                    );
                  },
                  child: const Text('Create'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showNewNotebookModal() async {
    final titleCtrl = TextEditingController();
    NotebookMode mode = NotebookMode.pages;
    int cover = AppTheme.notebookCovers.first.toARGB32();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => ResponsiveDialog(
          title: 'New notebook',
          maxWidth: 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Title',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: ctx.textSoft,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: titleCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: mode == NotebookMode.freehand
                      ? 'Freehand notes & sketchboard'
                      : 'Biology revision',
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Workspace',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: ctx.textSoft,
                ),
              ),
              const SizedBox(height: 6),
              _notebookModePicker(
                mode,
                (m) => setS(() => mode = m),
                Color(cover),
              ),
              const SizedBox(height: 14),
              Text(
                'Cover',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: ctx.textSoft,
                ),
              ),
              const SizedBox(height: 8),
              _coverPicker(cover, (c) => setS(() => cover = c)),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      final nb = await _lib.createNotebook(
                        titleCtrl.text,
                        mode: mode,
                        coverColor: cover,
                      );
                      if (mounted) await _openNotebook(nb);
                    },
                    child: const Text('Create'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openShare({Matter? matter, String initialEmail = ''}) {
    final target =
        matter ??
        (_selectedMatterIds.length == 1
            ? _lib.matterById(_selectedMatterIds.first)
            : null);
    showShareMatterDialog(
      context,
      matter: target,
      initialEmail: initialEmail,
      community: _communityMembers,
      onRequireLogin: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const AuthScreen()),
        );
      },
    );
  }

  void _openCommandPalette() {
    showCommandPaletteDialog(
      context,
      commands: [
        PaletteCommand(
          id: 'new-matter',
          label: 'New matter',
          icon: Icons.add_box_outlined,
          run: _showNewMatterModal,
        ),
        PaletteCommand(
          id: 'new-nb',
          label: 'New notebook',
          icon: Icons.menu_book_outlined,
          run: _showNewNotebookModal,
        ),
        PaletteCommand(
          id: 'open-pdfs',
          label: 'Open PDFs as a new matter',
          icon: Icons.upload_file_outlined,
          run: _openPdfsDirectly,
        ),
        PaletteCommand(
          id: 'theme',
          label: context.isDark
              ? 'Switch to light mode'
              : 'Switch to dark mode',
          icon: context.isDark
              ? Icons.light_mode_outlined
              : Icons.dark_mode_outlined,
          run: () => ThemeController.instance.toggle(),
        ),
      ],
    );
  }

  List<Matter> get _visibleMatters {
    final q = _query.trim().toLowerCase();
    final list = _lib.visibleMatters.where((m) {
      if (q.isEmpty && _activeFolderId != null && m.folderId != _activeFolderId) {
        return false;
      }
      if (q.isEmpty) return true;
      return m.name.toLowerCase().contains(q) ||
          m.client.toLowerCase().contains(q) ||
          m.docket.toLowerCase().contains(q) ||
          m.docs.any((d) => d.name.toLowerCase().contains(q));
    });
    return _lib.sortedMatters(list);
  }

  List<Folder> get _currentFolders =>
      _lib.visibleFolders.where((f) => f.parentId == _activeFolderId).toList();

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 920;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _openCommandPalette,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            _openCommandPalette,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          key: _scaffoldKey,
          backgroundColor: context.dashBg,
          drawer: wide ? null : _buildSidebar(asDrawer: true),
          body: Row(
            children: [
              if (wide)
                SizedBox(width: 248, child: _buildSidebar(asDrawer: false)),
              Expanded(
                child: SafeArea(
                  bottom: false,
                  child: Column(
                    children: [
                      _buildNavbar(wide),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: EdgeInsets.fromLTRB(
                            wide ? 28 : 16,
                            22,
                            wide ? 28 : 16,
                            40,
                          ),
                          child: _buildContent(wide),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Sidebar (matches liquidtt Home.tsx dash-sidebar)
  // -------------------------------------------------------------------------

  Widget _buildSidebar({required bool asDrawer}) {
    final notebookCount = _lib.visibleNotebooks.length;
    final unread = _lib.unreadShareCount;
    final sentCount = _lib.sentShares.length;
    final user = _auth.user;

    final content = Container(
      decoration: BoxDecoration(
        color: context.surface,
        border: asDrawer
            ? null
            : Border(right: BorderSide(color: context.border)),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 16, 18),
              child: Row(
                children: [
                  const BrandMark(size: 30),
                  const SizedBox(width: 10),
                  Text(
                    'Briefly',
                    style: TextStyle(
                      fontFamily: 'Plus Jakarta Sans',
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.6,
                      color: context.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(
                  children: [
                    _dashNavItem(
                      icon: Icons.grid_view_rounded,
                      label: 'Library',
                      active: _view == HomeView.library && _activeFolderId == null,
                      onTap: () {
                        setState(() {
                          _view = HomeView.library;
                          _activeFolderId = null;
                        });
                        if (asDrawer) Navigator.pop(context);
                      },
                    ),
                    _dashNavItem(
                      icon: Icons.inbox_outlined,
                      label: 'Shared with you',
                      active: _view == HomeView.shared,
                      badge: unread,
                      onTap: () {
                        setState(() => _view = HomeView.shared);
                        if (asDrawer) Navigator.pop(context);
                      },
                    ),
                    _dashNavItem(
                      icon: Icons.send_outlined,
                      label: 'Sent',
                      active: _view == HomeView.sent,
                      badge: sentCount,
                      onTap: () {
                        setState(() => _view = HomeView.sent);
                        if (asDrawer) Navigator.pop(context);
                      },
                    ),
                    _dashNavItem(
                      icon: Icons.people_outline_rounded,
                      label: 'Community',
                      active: _view == HomeView.community,
                      onTap: () {
                        setState(() => _view = HomeView.community);
                        if (asDrawer) Navigator.pop(context);
                      },
                    ),
                    _dashNavItem(
                      icon: Icons.ios_share_rounded,
                      label: 'Share a matter',
                      active: false,
                      onTap: () {
                        if (asDrawer) Navigator.pop(context);
                        _openShare();
                      },
                    ),
                    _dashNavItem(
                      icon: Icons.edit_note_rounded,
                      label: 'Notebooks',
                      iconColor: const Color(0xFFD97706),
                      active: _view == HomeView.notebooks,
                      badge: notebookCount,
                      onTap: () {
                        setState(() => _view = HomeView.notebooks);
                        if (asDrawer) Navigator.pop(context);
                      },
                    ),
                    const SizedBox(height: 12),
                    Divider(height: 1, color: context.border),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        children: [
                          Text(
                            'FOLDERS',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.7,
                              color: context.textMuted,
                            ),
                          ),
                          const Spacer(),
                          Tooltip(
                            message: 'New folder',
                            child: InkWell(
                              onTap: () {
                                if (asDrawer) Navigator.pop(context);
                                _showNewFolderModal();
                              },
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  Icons.create_new_folder_outlined,
                                  size: 15,
                                  color: context.accent,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    _dashNavItem(
                      icon: Icons.folder_open_outlined,
                      label: 'All matters',
                      active:
                          _view == HomeView.library && _activeFolderId == null,
                      badge: _lib.visibleMatters.length,
                      onTap: () {
                        setState(() {
                          _view = HomeView.library;
                          _activeFolderId = null;
                        });
                        if (asDrawer) Navigator.pop(context);
                      },
                    ),
                    for (final folder in _lib.visibleFolders)
                      _dashNavItem(
                        icon: Icons.folder_outlined,
                        label: folder.name,
                        active:
                            _view == HomeView.library &&
                            _activeFolderId == folder.id,
                        badge: _lib.visibleMatters
                            .where((m) => m.folderId == folder.id)
                            .length,
                        onTap: () {
                          setState(() {
                            _view = HomeView.library;
                            _activeFolderId = folder.id;
                          });
                          if (asDrawer) Navigator.pop(context);
                        },
                      ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: context.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (user != null)
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 6),
                      decoration: BoxDecoration(
                        color: context.isDark
                            ? const Color(0xFF1B2739)
                            : const Color(0xFFF6F8FB),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          AvatarCircle(label: _auth.displayName, size: 34),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _auth.displayName,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: context.textPrimary,
                                  ),
                                ),
                                Text(
                                  user.email,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: context.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    _sidebarFooterBtn(
                      icon: Icons.person_outline_rounded,
                      label: 'Sign in to share',
                      accent: true,
                      onTap: () {
                        if (asDrawer) Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const AuthScreen()),
                        );
                      },
                    ),
                  _sidebarFooterBtn(
                    icon: Icons.settings_outlined,
                    label: 'Settings',
                    onTap: () {
                      if (asDrawer) Navigator.pop(context);
                      showSettingsDialog(context);
                    },
                  ),
                  _sidebarFooterBtn(
                    icon: Icons.help_outline_rounded,
                    label: 'Help',
                    onTap: () {
                      if (asDrawer) Navigator.pop(context);
                      showHelpDialog(context);
                    },
                  ),
                  if (user != null)
                    _sidebarFooterBtn(
                      icon: Icons.logout_rounded,
                      label: 'Log out',
                      danger: true,
                      onTap: () => _auth.signOut(),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (asDrawer) return Drawer(width: 260, child: content);
    return content;
  }

  Widget _dashNavItem({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
    int badge = 0,
    Color? iconColor,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (active)
            Positioned(
              left: -14,
              top: 8,
              bottom: 8,
              width: 4,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: AppTheme.brandGradient,
                  borderRadius: BorderRadius.horizontal(
                    right: Radius.circular(4),
                  ),
                ),
              ),
            ),
          Material(
            color: active
                ? (context.isDark
                      ? const Color(0x332F7DE1)
                      : AppTheme.brandSoft)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(
                      icon,
                      size: 17,
                      color:
                          iconColor ??
                          (active ? context.accent : context.textSoft),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: active ? context.accent : context.textSoft,
                        ),
                      ),
                    ),
                    if (badge > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.brand,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$badge',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sidebarFooterBtn({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool accent = false,
    bool danger = false,
  }) {
    final fg = danger
        ? AppTheme.error
        : accent
        ? context.accent
        : context.textSoft;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: accent ? FontWeight.w600 : FontWeight.w500,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Navbar (matches liquidtt dash-navbar)
  // -------------------------------------------------------------------------

  Widget _buildNavbar(bool wide) {
    final parentFolder = _lib.folders
        .where((f) => f.id == _activeFolderId)
        .firstOrNull;
    final visibleMatters = _visibleMatters;
    final currentFolders = _currentFolders;
    final notebookCount = _lib.visibleNotebooks.length;

    final String title;
    final String subtitle;
    switch (_view) {
      case HomeView.notebooks:
        title = 'Notebooks';
        subtitle = '$notebookCount notebook${notebookCount == 1 ? '' : 's'}';
        break;
      case HomeView.shared:
        title = 'Shared with you';
        final unread = _lib.unreadShareCount;
        subtitle =
            '${_lib.receivedShares.length} received${unread > 0 ? ' · $unread new' : ''}';
        break;
      case HomeView.sent:
        title = 'Sent';
        subtitle = '${_lib.sentShares.length} sent';
        break;
      case HomeView.community:
        title = 'Community';
        subtitle =
            '${_communityMembers.length} ${_communityMembers.length == 1 ? 'person' : 'people'}';
        break;
      case HomeView.library:
        title = parentFolder?.name ?? 'Library';
        subtitle =
            '${visibleMatters.length} matter${visibleMatters.length == 1 ? '' : 's'}${currentFolders.isNotEmpty ? ' · ${currentFolders.length} folder${currentFolders.length == 1 ? '' : 's'}' : ''}';
        break;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // The navbar shares one row with the title, so labels collapse to icon
        // buttons as soon as the content area gets tight. This keeps the title
        // readable on 1024-wide laptops instead of wrapping it character by
        // character.
        final roomy = constraints.maxWidth >= 1040;
        final searchWidth = roomy
            ? 220.0
            : (constraints.maxWidth >= 560 ? 170.0 : 120.0);

        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: wide ? 28 : 16,
            vertical: 14,
          ),
          decoration: BoxDecoration(
            color: context.surface.withValues(alpha: 0.94),
            border: Border(bottom: BorderSide(color: context.border)),
          ),
          child: Row(
            children: [
              if (!wide)
                IconButton(
                  onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                  icon: const Icon(Icons.menu_rounded),
                ),
              if (_view == HomeView.library && _activeFolderId != null)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: InkWell(
                    onTap: () => setState(
                      () => _activeFolderId = parentFolder?.parentId,
                    ),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: context.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: context.border),
                      ),
                      child: Icon(
                        Icons.chevron_left_rounded,
                        size: 20,
                        color: context.textSoft,
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Plus Jakarta Sans',
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                        color: context.textPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, color: context.textSoft),
                    ),
                  ],
                ),
              ),
              if (_view == HomeView.library || _view == HomeView.notebooks) ...[
                if (wide)
                  SizedBox(
                    width: searchWidth,
                    height: 36,
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (v) => setState(() => _query = v),
                      style: TextStyle(
                        fontSize: 13.5,
                        color: context.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText: _view == HomeView.notebooks
                            ? 'Search notebooks'
                            : 'Search matters',
                        hintStyle: TextStyle(fontSize: 12.5),
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          size: 16,
                          color: context.textSoft,
                        ),
                        contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                  ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Search all matters, docs & notes',
                  onPressed: () => showGlobalSearchModal(
                    context,
                    matters: _lib.visibleMatters,
                    onOpenResult: (matter, docId, page) {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => WorkspaceScreen(matter: matter),
                        ),
                      );
                    },
                  ),
                  icon: const Icon(Icons.travel_explore_rounded, size: 19),
                  visualDensity: VisualDensity.compact,
                ),
                const DownloadAppButton(iconOnly: true),
                const SizedBox(width: 6),
              ],
              if (_view == HomeView.notebooks) ...[
                _primaryGradientBtn(
                  icon: Icons.edit_note_rounded,
                  label: roomy ? 'New notebook' : 'New',
                  onTap: _showNewNotebookModal,
                ),
                const SizedBox(width: 8),
              ] else if (_view == HomeView.library) ...[
                if (roomy) ...[
                  OutlinedButton.icon(
                    onPressed: _showNewFolderModal,
                    icon: const Icon(
                      Icons.create_new_folder_outlined,
                      size: 15,
                    ),
                    label: const Text('Folder'),
                  ),
                  const SizedBox(width: 6),
                  PopupMenuButton<String>(
                    tooltip: 'Import PDFs or backup',
                    onSelected: (v) {
                      if (v == 'pdf') _openPdfsDirectly();
                      if (v == 'backup') _importBackupDirectly();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'pdf', child: Text('Import PDFs')),
                      PopupMenuItem(
                        value: 'backup',
                        child: Text('Import .briefly backup'),
                      ),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: context.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: context.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.upload_rounded,
                            size: 15,
                            color: context.textPrimary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Import',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: context.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: () => _openShare(),
                    icon: const Icon(Icons.ios_share_rounded, size: 15),
                    label: const Text('Share'),
                  ),
                ] else ...[
                  _navIconBtn(
                    tooltip: 'New folder',
                    icon: Icons.create_new_folder_outlined,
                    onTap: _showNewFolderModal,
                  ),
                  const SizedBox(width: 6),
                  PopupMenuButton<String>(
                    tooltip: 'Import PDFs or backup',
                    onSelected: (v) {
                      if (v == 'pdf') _openPdfsDirectly();
                      if (v == 'backup') _importBackupDirectly();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'pdf', child: Text('Import PDFs')),
                      PopupMenuItem(
                        value: 'backup',
                        child: Text('Import .briefly backup'),
                      ),
                    ],
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: context.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: context.borderStrong),
                      ),
                      child: Icon(
                        Icons.upload_rounded,
                        size: 17,
                        color: context.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                const SizedBox(width: 8),
                _primaryGradientBtn(
                  label: roomy ? 'New matter' : 'New',
                  onTap: _showNewMatterModal,
                ),
                const SizedBox(width: 8),
              ],
              InkWell(
                onTap: () => ThemeController.instance.toggle(),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: context.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: context.borderStrong),
                  ),
                  child: Icon(
                    context.isDark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    size: 17,
                    color: context.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _navIconBtn({
    required String tooltip,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: context.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: context.border),
          ),
          child: Icon(icon, size: 16, color: context.textPrimary),
        ),
      ),
    );
  }

  /// Full-width search used below the navbar on phones and narrow windows.
  Widget _mobileSearchField(String hint) {
    return SizedBox(
      height: 40,
      child: TextField(
        controller: _searchCtrl,
        onChanged: (v) => setState(() => _query = v),
        style: TextStyle(fontSize: 13.5, color: context.textPrimary),
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 18,
            color: context.textSoft,
          ),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close_rounded, size: 16),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _query = '');
                  },
                ),
        ),
      ),
    );
  }

  Widget _primaryGradientBtn({
    IconData? icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            gradient: AppTheme.brandGradient,
            borderRadius: BorderRadius.circular(10),
            boxShadow: [
              BoxShadow(
                color: AppTheme.brand.withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: Colors.white),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Content Switching
  // -------------------------------------------------------------------------

  Widget _buildContent(bool wide) {
    switch (_view) {
      case HomeView.notebooks:
        return _buildNotebooksView(wide);
      case HomeView.shared:
        return _buildSharedView();
      case HomeView.sent:
        return _buildSentView();
      case HomeView.community:
        return _buildCommunityView();
      case HomeView.library:
        return _buildLibraryView(wide);
    }
  }

  // -------------------------------------------------------------------------
  // Library View (5 KPIs + Guest Banner + Selection Bar + Folders + Matters)
  // -------------------------------------------------------------------------

  Widget _buildLibraryView(bool wide) {
    final matters = _visibleMatters;
    final folders = _currentFolders;
    final searching = _query.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!wide) ...[
          _mobileSearchField('Search matters'),
          const SizedBox(height: 14),
        ],
        _buildKpiRow(),
        const SizedBox(height: 16),
        if (_auth.guestMode && !_auth.signedIn) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              gradient: context.isDark
                  ? const LinearGradient(
                      colors: [Color(0xFF1B2739), Color(0xFF16233A)],
                    )
                  : AppTheme.softGradient,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: context.isDark
                    ? const Color(0xFF263449)
                    : const Color(0xFFC7DFF5),
              ),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  "You're working locally. Create an account to send matters to colleagues.",
                  style: TextStyle(
                    fontSize: 13,
                    color: context.isDark
                        ? const Color(0xFFCDD8E6)
                        : const Color(0xFF35608F),
                  ),
                ),
                _primaryGradientBtn(
                  label: 'Create account',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const AuthScreen(initialRegister: true),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (_selectedMatterIds.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: context.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: context.isDark
                    ? const Color(0xFF263449)
                    : const Color(0xFFC7DFF5),
              ),
            ),
            child: Row(
              children: [
                Text(
                  '${_selectedMatterIds.length} selected',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.textPrimary,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _selectedMatterIds.length == 1
                      ? () => _openShare(
                          matter: _lib.matterById(_selectedMatterIds.first),
                        )
                      : null,
                  icon: const Icon(Icons.ios_share_rounded, size: 15),
                  label: const Text('Share'),
                ),
                const SizedBox(width: 6),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: AppTheme.error),
                  onPressed: () async {
                    final ok = await confirmDialog(
                      context,
                      title: 'Delete ${_selectedMatterIds.length} matter(s)?',
                      message:
                          'Selected matters and their PDFs will be removed.',
                    );
                    if (!ok) return;
                    for (final id in _selectedMatterIds.toList()) {
                      final m = _lib.matterById(id);
                      if (m != null) await _lib.deleteMatter(m);
                    }
                    setState(() => _selectedMatterIds.clear());
                  },
                  icon: const Icon(Icons.delete_outline_rounded, size: 15),
                  label: const Text('Delete'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (folders.isNotEmpty) ...[
          _panelContainer(
            title: 'FOLDERS',
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final cols = (constraints.maxWidth / 210).floor().clamp(1, 5);
                  final w = (constraints.maxWidth - (cols - 1) * 10) / cols;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final folder in folders)
                        SizedBox(
                          width: w,
                          child: InkWell(
                            onTap: () =>
                                setState(() => _activeFolderId = folder.id),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: context.isDark
                                    ? const Color(0xFF18233A)
                                    : const Color(0xFFFAFBFC),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: context.border),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.folder_outlined,
                                    size: 18,
                                    color: context.textSoft,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      folder.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: context.textPrimary,
                                      ),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => _lib.deleteFolder(folder),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 15,
                                      color: context.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        _panelContainer(
          title: 'Matters',
          uppercaseHeader: false,
          countBadge: matters.length,
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            decoration: BoxDecoration(
              color: context.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: context.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _lib.sortBy,
                    isDense: true,
                    style: TextStyle(fontSize: 13, color: context.textPrimary),
                    items: const [
                      DropdownMenuItem(value: 'name', child: Text('Name')),
                      DropdownMenuItem(
                        value: 'modified',
                        child: Text('Modified'),
                      ),
                      DropdownMenuItem(value: 'opened', child: Text('Opened')),
                      DropdownMenuItem(
                        value: 'created',
                        child: Text('Created'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      _lib.sortBy = v;
                      _lib.refreshSort();
                    },
                  ),
                ),
                IconButton(
                  tooltip: _lib.sortAsc ? 'Ascending' : 'Descending',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    _lib.sortAsc = !_lib.sortAsc;
                    _lib.refreshSort();
                  },
                  icon: Icon(
                    _lib.sortAsc
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                    size: 15,
                  ),
                ),
              ],
            ),
          ),
          child: matters.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 44,
                  ),
                  child: Column(
                    children: [
                      Icon(
                        searching
                            ? Icons.search_off_rounded
                            : Icons.description_outlined,
                        size: 32,
                        color: context.textMuted,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        searching
                            ? 'No matters match “${_query.trim()}”'
                            : 'No matters here yet',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: context.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        searching
                            ? 'Try a different search, or clear it to see every matter.'
                            : 'Open a sample case to see how Briefly works, or start from your own PDFs.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: context.textSoft,
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (searching)
                        OutlinedButton.icon(
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close_rounded, size: 16),
                          label: const Text('Clear search'),
                        )
                      else
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            _primaryGradientBtn(
                              label: _busy
                                  ? 'Loading sample…'
                                  : 'Try a sample matter',
                              onTap: () async {
                                if (_busy) return;
                                setState(() => _busy = true);
                                final m = await _lib.loadSampleMatter();
                                if (mounted) {
                                  setState(() => _busy = false);
                                  await _openMatter(m);
                                }
                              },
                            ),
                            OutlinedButton(
                              onPressed: _showNewMatterModal,
                              child: const Text('New matter'),
                            ),
                            OutlinedButton(
                              onPressed: _openPdfsDirectly,
                              child: const Text('Open PDFs'),
                            ),
                          ],
                        ),
                    ],
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.all(16),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth >= 980
                          ? 3
                          : constraints.maxWidth >= 620
                          ? 2
                          : 1;
                      final w = (constraints.maxWidth - (cols - 1) * 12) / cols;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final matter in matters)
                            SizedBox(width: w, child: _buildMatterCard(matter)),
                        ],
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildKpiRow() {
    final cards = [
      (
        icon: Icons.balance_rounded,
        count: '${_lib.visibleMatters.length}',
        label: 'Matters',
        fg: const Color(0xFF1D4ED8),
        darkFg: const Color(0xFF7CB0F0),
        bg: const Color(0x1F2F7DE1),
        onTap: null,
      ),
      (
        icon: Icons.description_outlined,
        count: '${_lib.documentTotal}',
        label: 'Documents',
        fg: const Color(0xFF4338CA),
        darkFg: const Color(0xFFA5B4FC),
        bg: const Color(0x1F6366F1),
        onTap: null,
      ),
      (
        icon: Icons.folder_outlined,
        count: '${_lib.visibleFolders.length}',
        label: 'Folders',
        fg: const Color(0xFFB45309),
        darkFg: const Color(0xFFFBBF24),
        bg: const Color(0x24F59E0B),
        onTap: null,
      ),
      (
        icon: Icons.inbox_outlined,
        count: '${_lib.receivedShares.length}',
        label: 'Shared with you',
        fg: const Color(0xFF0F766E),
        darkFg: const Color(0xFF5EEAD4),
        bg: const Color(0x2414B8A6),
        onTap: () => setState(() => _view = HomeView.shared),
      ),
      (
        icon: Icons.send_outlined,
        count: '${_lib.sentShares.length}',
        label: 'Sent to',
        fg: const Color(0xFF4338CA),
        darkFg: const Color(0xFFA5B4FC),
        bg: const Color(0x1F6366F1),
        onTap: () => setState(() => _view = HomeView.sent),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 980
            ? 5
            : constraints.maxWidth >= 600
            ? 3
            : 2;
        final w = (constraints.maxWidth - (cols - 1) * 14) / cols;
        return Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            for (final c in cards)
              SizedBox(
                width: w,
                child: InkWell(
                  onTap: c.onTap,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: context.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: context.border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: context.isDark ? 0.22 : 0.04,
                          ),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: c.bg,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            c.icon,
                            size: 20,
                            color: context.isDark ? c.darkFg : c.fg,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.count,
                                style: TextStyle(
                                  fontSize: 25,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.7,
                                  height: 1.1,
                                  color: context.textPrimary,
                                ),
                              ),
                              Text(
                                c.label,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: context.textSoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildMatterCard(Matter matter) {
    final selected = _selectedMatterIds.contains(matter.id);
    final subtitle = [
      matter.client,
      matter.docket,
    ].where((s) => s.isNotEmpty).join(' · ');
    final docCount = matter.documentCount;
    final when = formatWhen(matter.lastOpenedAt ?? matter.updatedAt);

    return Container(
      decoration: BoxDecoration(
        color: selected
            ? (context.isDark
                  ? const Color(0xFF1C2B47)
                  : const Color(0xFFF3F8FF))
            : context.cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: selected ? AppTheme.brand : context.border,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        onTap: () => _openMatter(matter),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Checkbox(
                  value: selected,
                  onChanged: (v) {
                    setState(() {
                      if (v == true) {
                        _selectedMatterIds.add(matter.id);
                      } else {
                        _selectedMatterIds.remove(matter.id);
                      }
                    });
                  },
                ),
              ),
              const SizedBox(width: 6),
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      const Color(0xFF2F7DE1).withValues(alpha: 0.18),
                      const Color(0xFF2F7DE1).withValues(alpha: 0.06),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.description_outlined,
                  size: 18,
                  color: context.isDark
                      ? const Color(0xFF7CB0F0)
                      : const Color(0xFF1D4ED8),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      matter.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                        color: context.textPrimary,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: context.textSoft),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Tooltip(
                        message: 'Share matter',
                        child: InkWell(
                          onTap: () => _openShare(matter: matter),
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.ios_share_rounded,
                              size: 14,
                              color: context.textMuted,
                            ),
                          ),
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Matter options & export',
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          Icons.more_horiz_rounded,
                          size: 16,
                          color: context.textMuted,
                        ),
                        onSelected: (v) async {
                          if (v == 'move') {
                            await _moveMatterToFolderDialog(matter);
                          } else if (v == 'dup') {
                            await _lib.duplicateMatter(matter);
                            if (mounted) _toast('Duplicated "${matter.name}"');
                          } else if (v == 'pdf') {
                            try {
                              await ExportService.instance.exportMatterPdf(
                                matter,
                              );
                              if (mounted) _toast('Exported PDF brief.');
                            } catch (e) {
                              if (mounted)
                                _toast('Export failed: $e', error: true);
                            }
                          } else if (v == 'word') {
                            try {
                              await ExportService.instance.exportBriefWord(
                                matter,
                              );
                              if (mounted) _toast('Exported Word brief.');
                            } catch (e) {
                              if (mounted)
                                _toast('Export failed: $e', error: true);
                            }
                          } else if (v == 'backup') {
                            try {
                              await ExportService.instance.exportBackup(matter);
                              if (mounted) _toast('Exported .briefly backup.');
                            } catch (e) {
                              if (mounted)
                                _toast('Export failed: $e', error: true);
                            }
                          } else if (v == 'delete') {
                            final ok = await confirmDialog(
                              context,
                              title: 'Delete "${matter.name}"?',
                              message: 'This matter and its documents will be removed from this device.',
                            );
                            if (ok) await _lib.deleteMatter(matter);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'move',
                            child: Text('Move to folder...'),
                          ),
                          PopupMenuItem(
                            value: 'dup',
                            child: Text('Duplicate matter'),
                          ),
                          PopupMenuDivider(),
                          PopupMenuItem(
                            value: 'pdf',
                            child: Text('Export PDF brief'),
                          ),
                          PopupMenuItem(
                            value: 'word',
                            child: Text('Export Word (.doc)'),
                          ),
                          PopupMenuItem(
                            value: 'backup',
                            child: Text('Export backup (.briefly)'),
                          ),
                          PopupMenuDivider(),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text('Delete matter'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (docCount > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: context.isDark
                            ? const Color(0xFF223048)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$docCount doc${docCount == 1 ? '' : 's'}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: context.isDark
                              ? context.textSoft
                              : const Color(0xFF475569),
                        ),
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    when,
                    style: TextStyle(fontSize: 11.5, color: context.textMuted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Notebooks View (matches liquidtt NotebooksPage.tsx)
  // -------------------------------------------------------------------------

  Widget _buildNotebooksView(bool wide) {
    final q = _query.trim().toLowerCase();
    final notebooks =
        _lib.visibleNotebooks
            .where(
              (n) =>
                  q.isEmpty ||
                  n.title.toLowerCase().contains(q) ||
                  n.previewText.toLowerCase().contains(q),
            )
            .toList()
          ..sort(
            (a, b) => (b.lastOpenedAt ?? b.updatedAt).compareTo(
              a.lastOpenedAt ?? a.updatedAt,
            ),
          );
    final total = _lib.visibleNotebooks.length;
    final coverColor = Color(_nbCoverColor);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!wide) ...[
          _mobileSearchField('Search notebooks'),
          const SizedBox(height: 14),
        ],
        // Hero create card (nbp-create)
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: context.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: coverColor.withValues(alpha: 0.35)),
            gradient: RadialGradient(
              center: Alignment.topLeft,
              radius: 1.2,
              colors: [coverColor.withValues(alpha: 0.14), context.surface],
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (wide)
                Container(
                  width: 76,
                  height: 96,
                  margin: const EdgeInsets.only(right: 20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        coverColor,
                        Color.lerp(coverColor, Colors.black, 0.3)!,
                      ],
                    ),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(6),
                      bottomLeft: Radius.circular(6),
                      topRight: Radius.circular(14),
                      bottomRight: Radius.circular(14),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: coverColor.withValues(alpha: 0.4),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Icon(
                    _nbMode == NotebookMode.freehand
                        ? Icons.category_outlined
                        : Icons.edit_note_rounded,
                    color: Colors.white,
                    size: 32,
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Start a new notebook',
                      style: TextStyle(
                        fontFamily: 'Plus Jakarta Sans',
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: context.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _nbMode == NotebookMode.freehand
                          ? 'An open infinite canvas to draw freehand, write your own notes, connect ideas, and drop pictures or videos.'
                          : 'Name it after a subject or topic. Write notes, draw, paste pictures and watch videos — no PDF needed.',
                      style: TextStyle(fontSize: 13.5, color: context.textSoft),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _nbTitleCtrl,
                            decoration: InputDecoration(
                              hintText: _nbMode == NotebookMode.freehand
                                  ? 'e.g. Freehand notes & ideas'
                                  : 'e.g. Biology — Cells',
                            ),
                            onSubmitted: (_) async {
                              final nb = await _lib.createNotebook(
                                _nbTitleCtrl.text,
                                mode: _nbMode,
                                coverColor: _nbCoverColor,
                              );
                              _nbTitleCtrl.clear();
                              if (mounted) await _openNotebook(nb);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        _primaryGradientBtn(
                          icon: Icons.add_rounded,
                          label: _nbMode == NotebookMode.freehand
                              ? 'Create freehand workspace'
                              : 'Create notebook',
                          onTap: () async {
                            final nb = await _lib.createNotebook(
                              _nbTitleCtrl.text,
                              mode: _nbMode,
                              coverColor: _nbCoverColor,
                            );
                            _nbTitleCtrl.clear();
                            if (mounted) await _openNotebook(nb);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _notebookModePicker(
                      _nbMode,
                      (m) => setState(() => _nbMode = m),
                      coverColor,
                    ),
                    const SizedBox(height: 12),
                    _coverPicker(
                      _nbCoverColor,
                      (c) => setState(() => _nbCoverColor = c),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (total > 0) ...[const SizedBox(height: 16), _buildStreakCard()],
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
          decoration: BoxDecoration(
            color: context.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    'My notebooks',
                    style: TextStyle(
                      fontFamily: 'Plus Jakarta Sans',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: context.textPrimary,
                    ),
                  ),
                  if (total > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x1F2F7DE1),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$total',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1D4ED8),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              if (notebooks.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Column(
                    children: [
                      Icon(
                        Icons.edit_note_rounded,
                        size: 34,
                        color: context.textMuted,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        total == 0
                            ? 'No notebooks yet'
                            : 'No notebooks match your search',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: context.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        total == 0
                            ? 'Give your first notebook a title above to get started.'
                            : 'Try another word.',
                        style: TextStyle(fontSize: 13, color: context.textSoft),
                      ),
                    ],
                  ),
                )
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    final cols = constraints.maxWidth >= 900 ? 2 : 1;
                    final w = (constraints.maxWidth - (cols - 1) * 12) / cols;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final nb in notebooks)
                          SizedBox(width: w, child: _buildNotebookTile(nb)),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStreakCard() {
    final streakDays = _lib.currentStreakDays;
    final today = _lib.todayMarksCount;
    final goal = _lib.streak.goal;
    final week = _lib.lastWeekStreak;
    final isDark = context.isDark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF7C2D12) : const Color(0xFFFED7AA),
        ),
        gradient: LinearGradient(
          colors: isDark
              ? const [Color(0xFF2A1A10), Color(0xFF2B2412), Color(0xFF2A1424)]
              : const [Color(0xFFFFF7ED), Color(0xFFFEF3C7), Color(0xFFFDF2F8)],
        ),
      ),
      child: Row(
        children: [
          Text(
            streakDays > 0 ? '🔥' : '✏️',
            style: const TextStyle(fontSize: 30),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  streakDays > 0
                      ? '$streakDays-day streak'
                      : 'Start a streak today',
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFFFED7AA)
                        : const Color(0xFF7C2D12),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  today >= goal
                      ? 'Today’s goal is done. Nice work!'
                      : '$today of $goal marks today',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isDark
                        ? const Color(0xFFFDBA74)
                        : const Color(0xFF9A3412),
                  ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: (today / goal).clamp(0.0, 1.0),
                    minHeight: 7,
                    backgroundColor: const Color(0x38FB923C),
                    color: const Color(0xFFF97316),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Row(
            children: [
              for (final d in week)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Column(
                    children: [
                      Container(
                        width: 15,
                        height: 15,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: d.met
                              ? const Color(0xFFF97316)
                              : const Color(0x2EFB923C),
                          border: Border.all(
                            color: d.count > 0 && !d.met
                                ? const Color(0xFFFB923C)
                                : Colors.transparent,
                            width: 1.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        d.label,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: isDark
                              ? const Color(0xFFFDBA74)
                              : const Color(0xFF9A3412),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNotebookTile(Notebook nb) {
    final cover = Color(nb.coverColor);
    final preview = nb.previewText;
    final pages = nb.pages.length;
    final marks = nb.strokeCount;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: () => _openNotebook(nb),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 48,
              height: 62,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [cover, Color.lerp(cover, Colors.black, 0.25)!],
                ),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(4),
                  bottomLeft: Radius.circular(4),
                  topRight: Radius.circular(10),
                  bottomRight: Radius.circular(10),
                ),
              ),
              child: Icon(
                nb.mode == NotebookMode.freehand
                    ? Icons.category_outlined
                    : Icons.edit_note_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: InkWell(
              onTap: () => _openNotebook(nb),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    nb.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: context.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    preview.isNotEmpty
                        ? preview
                        : 'Empty — open it to start writing',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: preview.isNotEmpty
                          ? context.textSoft
                          : context.textMuted,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (nb.mode == NotebookMode.freehand)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: cover.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'Freehand workspace',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: cover,
                            ),
                          ),
                        ),
                      Text(
                        '$pages page${pages == 1 ? '' : 's'} · $marks marks · ${formatWhen(nb.lastOpenedAt ?? nb.updatedAt)}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: context.textMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Rename',
            onPressed: () async {
              final next = await promptText(
                context,
                title: 'Rename notebook',
                initial: nb.title,
              );
              if (next != null) {
                nb.title = next;
                await _lib.saveNotebook(nb);
              }
            },
            icon: Icon(Icons.edit_outlined, size: 15, color: context.textMuted),
          ),
          IconButton(
            tooltip: 'Delete',
            onPressed: () async {
              final ok = await confirmDialog(
                context,
                title: 'Delete “${nb.title}”?',
                message: 'This notebook and all its pages will be removed.',
              );
              if (ok) await _lib.deleteNotebook(nb);
            },
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 15,
              color: context.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _notebookModePicker(
    NotebookMode value,
    ValueChanged<NotebookMode> onChange,
    Color accent,
  ) {
    return Row(
      children: [
        Expanded(
          child: _modeTile(
            selected: value == NotebookMode.pages,
            icon: Icons.edit_note_rounded,
            title: 'Paper pages',
            desc: 'Lined, grid, or Cornell sheets',
            accent: accent,
            onTap: () => onChange(NotebookMode.pages),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _modeTile(
            selected: value == NotebookMode.freehand,
            icon: Icons.category_outlined,
            title: 'Freehand workspace',
            desc: 'Open canvas for notes & drawing',
            accent: accent,
            onTap: () => onChange(NotebookMode.freehand),
          ),
        ),
      ],
    );
  }

  Widget _modeTile({
    required bool selected,
    required IconData icon,
    required String title,
    required String desc,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.08) : context.surface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? accent : context.border,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 17, color: accent),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: context.textPrimary,
                    ),
                  ),
                  Text(
                    desc,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: context.textSoft),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _coverPicker(int value, ValueChanged<int> onPick) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final c in AppTheme.notebookCovers)
          InkWell(
            onTap: () => onPick(c.toARGB32()),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: c,
                shape: BoxShape.circle,
                border: Border.all(
                  color: value == c.toARGB32()
                      ? context.textPrimary
                      : Colors.white,
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.14),
                    blurRadius: 2,
                  ),
                ],
              ),
              child: value == c.toARGB32()
                  ? const Icon(
                      Icons.check_rounded,
                      size: 13,
                      color: Colors.white,
                    )
                  : null,
            ),
          ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Shared / Sent / Community Views (matches liquidtt Home.tsx)
  // -------------------------------------------------------------------------

  Widget _buildSharedView() {
    final shares = _lib.receivedShares;
    return _panelContainer(
      title: 'SHARED WITH YOU',
      child: shares.isEmpty
          ? _emptyBox(
              Icons.inbox_outlined,
              'Nothing shared with you yet',
              'When a colleague sends you a matter, it stays in this inbox even after you open it.',
            )
          : Column(
              children: [
                for (final share in shares)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: context.border)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                share.matterName,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: context.textPrimary,
                                ),
                              ),
                              Text(
                                'From ${share.fromEmail} · ${formatWhen(share.sharedAt)}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: context.textSoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                        _statusPill(
                          share.openedAt != null ? 'Opened' : 'New',
                          share.openedAt != null,
                        ),
                        const SizedBox(width: 8),
                        _primaryGradientBtn(
                          label: 'Open',
                          onTap: () async {
                            final m = await _lib.acceptShare(share);
                            if (m != null && mounted) {
                              await _openMatter(m);
                            } else if (mounted) {
                              _toast(
                                _lib.lastShareError ??
                                    'Could not open that shared matter.',
                                error: true,
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildSentView() {
    final shares = _lib.sentShares;
    return _panelContainer(
      title: 'SENT',
      child: !_auth.signedIn
          ? _emptyBox(
              Icons.send_outlined,
              'Sign in to see who you sent to',
              'Sent PDFs and matters appear here with the recipient.',
              action: _primaryGradientBtn(
                label: 'Sign in',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AuthScreen()),
                ),
              ),
            )
          : shares.isEmpty
          ? _emptyBox(
              Icons.send_outlined,
              'Nothing sent yet',
              'Share a matter with someone in your community and they will show up here.',
              action: _primaryGradientBtn(
                label: 'Share a matter',
                onTap: () => _openShare(),
              ),
            )
          : Column(
              children: [
                for (final share in shares)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: context.border)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                share.matterName,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: context.textPrimary,
                                ),
                              ),
                              Text(
                                'To ${share.toEmail} · ${formatWhen(share.sharedAt)}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: context.textSoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                        _statusPill(
                          share.openedAt != null ? 'Opened' : 'Waiting',
                          share.openedAt != null,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildCommunityView() {
    return _panelContainer(
      title: 'COMMUNITY',
      child: !_auth.signedIn
          ? _emptyBox(
              Icons.people_outline_rounded,
              'Sign in to build your community',
              'Add colleagues who have a Briefly account, then send PDFs to the person you choose.',
              action: _primaryGradientBtn(
                label: 'Sign in',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AuthScreen()),
                ),
              ),
            )
          : Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: context.border)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.person_add_outlined,
                        size: 17,
                        color: context.textSoft,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _communityEmailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            hintText: 'colleague@firm.com',
                          ),
                          onSubmitted: (_) => _addCommunityPerson(),
                        ),
                      ),
                      const SizedBox(width: 10),
                      _primaryGradientBtn(
                        label: 'Add person',
                        onTap: _addCommunityPerson,
                      ),
                    ],
                  ),
                ),
                if (_communityMembers.isEmpty)
                  _emptyBox(
                    Icons.people_outline_rounded,
                    'No one in your community yet',
                    'They must create a Briefly account first. Then add their email here.',
                  )
                else
                  for (final email in _communityMembers)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: context.border),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  email,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: context.textPrimary,
                                  ),
                                ),
                                Text(
                                  'Can receive PDFs and matters from you',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: context.textSoft,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _primaryGradientBtn(
                            label: 'Send',
                            onTap: () => _openShare(initialEmail: email),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            onPressed: () => _removeCommunityPerson(email),
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 16,
                              color: context.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
    );
  }

  Widget _statusPill(String label, bool opened) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: opened ? const Color(0x2414B8A6) : const Color(0x24F59E0B),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: opened ? const Color(0xFF0F766E) : const Color(0xFFB45309),
        ),
      ),
    );
  }

  Widget _emptyBox(
    IconData icon,
    String title,
    String subtitle, {
    Widget? action,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      child: Column(
        children: [
          Icon(icon, size: 32, color: context.textMuted),
          const SizedBox(height: 10),
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: context.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: context.textSoft),
          ),
          if (action != null) ...[const SizedBox(height: 16), action],
        ],
      ),
    );
  }

  Widget _panelContainer({
    required String title,
    required Widget child,
    bool uppercaseHeader = true,
    int? countBadge,
    Widget? trailing,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: context.isDark ? 0.28 : 0.04),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              color: context.isDark
                  ? const Color(0xFF18233A)
                  : const Color(0xFFFAFBFC),
              border: Border(bottom: BorderSide(color: context.border)),
            ),
            child: Row(
              children: [
                Text(
                  uppercaseHeader ? title.toUpperCase() : title,
                  style: TextStyle(
                    fontSize: uppercaseHeader ? 13 : 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: uppercaseHeader ? 0.4 : -0.3,
                    color: uppercaseHeader
                        ? context.textSoft
                        : context.textPrimary,
                  ),
                ),
                if (countBadge != null && countBadge > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x1F2F7DE1),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$countBadge',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1D4ED8),
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                if (trailing != null) trailing,
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}
