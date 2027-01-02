import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/pwa_install.dart';
import '../theme/app_theme.dart';

/// Optional native installer URLs passed at build time via `--dart-define`:
/// - `BRIEFLY_WIN_URL`
/// - `BRIEFLY_ANDROID_URL`
/// - `BRIEFLY_IOS_URL`
const String _winInstallerUrl = String.fromEnvironment('BRIEFLY_WIN_URL');
const String _androidInstallerUrl =
    String.fromEnvironment('BRIEFLY_ANDROID_URL');
const String _iosInstallerUrl = String.fromEnvironment('BRIEFLY_IOS_URL');

Future<void> showDownloadAppModal(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => const _DownloadAppDialog(),
  );
}

class DownloadAppButton extends StatelessWidget {
  final bool compact;
  final bool iconOnly;

  const DownloadAppButton({
    super.key,
    this.compact = false,
    this.iconOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    if (iconOnly) {
      return IconButton(
        tooltip: 'Download / Install Briefly (offline)',
        onPressed: () => showDownloadAppModal(context),
        icon: const Icon(Icons.download_rounded, size: 19),
        visualDensity: VisualDensity.compact,
      );
    }
    return OutlinedButton.icon(
      onPressed: () => showDownloadAppModal(context),
      icon: const Icon(Icons.download_rounded, size: 15),
      label: Text(
        compact ? 'Get app' : 'Download app',
        style: TextStyle(
          fontSize: compact ? 12.5 : 13,
          fontWeight: FontWeight.w600,
        ),
      ),
      style: OutlinedButton.styleFrom(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 12,
          vertical: compact ? 7 : 8,
        ),
        minimumSize: const Size(0, 34),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

class _DownloadAppDialog extends StatefulWidget {
  const _DownloadAppDialog();

  @override
  State<_DownloadAppDialog> createState() => _DownloadAppDialogState();
}

class _DownloadAppDialogState extends State<_DownloadAppDialog> {
  bool _canPrompt = false;
  bool _installing = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    _checkPrompt();
  }

  Future<void> _checkPrompt() async {
    if (!kIsWeb) return;
    final ok = await canPromptPwaInstall();
    if (mounted) setState(() => _canPrompt = ok);
  }

  Future<void> _installNow() async {
    setState(() {
      _installing = true;
      _statusMsg = null;
    });
    final outcome = await promptPwaInstall();
    if (!mounted) return;
    setState(() {
      _installing = false;
      if (outcome == 'accepted') {
        _canPrompt = false;
        _statusMsg = 'Installed! You can now launch Briefly offline from your device.';
      } else if (outcome == 'dismissed') {
        _statusMsg = 'Install canceled. You can install anytime from this menu.';
      } else {
        _statusMsg = 'Use the browser steps below to install Briefly offline on this device.';
      }
    });
  }

  Future<void> _copyLink(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied download link: $url')),
    );
  }

  String get _detectedPlatform {
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.android:
        return 'android';
      default:
        return 'windows';
    }
  }

  Widget _platformTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required String steps,
    required bool isCurrent,
    required String installerUrl,
    bool showInstallButton = false,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isCurrent
            ? AppTheme.brandSoft.withValues(alpha: 0.45)
            : context.surface2,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isCurrent ? AppTheme.brand : context.border,
          width: isCurrent ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: isCurrent ? AppTheme.brand : context.textPrimary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
              if (isCurrent)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.brand,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'This device',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(fontSize: 11.5, color: context.textSoft),
          ),
          const SizedBox(height: 6),
          Text(
            steps,
            style: TextStyle(fontSize: 12, height: 1.4, color: context.textPrimary),
          ),
          if (showInstallButton || installerUrl.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (showInstallButton)
                  FilledButton.icon(
                    onPressed: _installing ? null : _installNow,
                    icon: const Icon(Icons.install_desktop_rounded, size: 15),
                    label: Text(
                      _installing ? 'Installing…' : 'Install offline app',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                if (installerUrl.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => _copyLink(installerUrl),
                    icon: const Icon(Icons.link_rounded, size: 15),
                    label: const Text(
                      'Copy direct installer link',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = _detectedPlatform;
    final tiles = <({String key, Widget widget})>[
      (
        key: 'ios',
        widget: _platformTile(
          icon: Icons.phone_iphone_rounded,
          title: 'iOS / iPadOS (iPhone & iPad)',
          subtitle: 'Full-screen standalone app with Apple Pencil & offline storage',
          steps: 'Open in Safari → tap Share (↑) → choose "Add to Home Screen". Launch from your Home Screen and choose "Continue as guest" for 100% offline use.',
          isCurrent: current == 'ios',
          installerUrl: _iosInstallerUrl,
        ),
      ),
      (
        key: 'android',
        widget: _platformTile(
          icon: Icons.android_rounded,
          title: 'Android Phone & Tablet',
          subtitle: 'Offline app with S-Pen/touch support',
          steps: _canPrompt
              ? 'Tap "Install offline app" below, or use Chrome menu (⋮) → "Install app". Choose "Continue as guest" to work without internet.'
              : 'Open in Chrome → tap menu (⋮) → "Install app" / "Add to Home screen". Choose "Continue as guest" to work offline.',
          isCurrent: current == 'android',
          installerUrl: _androidInstallerUrl,
          showInstallButton: _canPrompt && current == 'android',
        ),
      ),
      (
        key: 'windows',
        widget: _platformTile(
          icon: Icons.desktop_windows_rounded,
          title: 'Windows / Desktop (Chrome & Edge)',
          subtitle: 'Standalone desktop window with local IndexedDB storage',
          steps: _canPrompt
              ? 'Click "Install offline app" below, or click the install icon in your browser address bar. Works completely offline in Guest mode.'
              : 'In Chrome or Edge, click the Install icon in the address bar (or menu → "Apps" → "Install this site as an app"). Works offline in Guest mode.',
          isCurrent: current == 'windows',
          installerUrl: _winInstallerUrl,
          showInstallButton: _canPrompt && current == 'windows',
        ),
      ),
    ];

    // Put the current device's platform card first.
    tiles.sort((a, b) => a.key == current ? -1 : (b.key == current ? 1 : 0));

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.download_for_offline_outlined, size: 20, color: AppTheme.brand),
          SizedBox(width: 8),
          Expanded(child: Text('Download & Use Offline')),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.secondary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppTheme.secondary.withValues(alpha: 0.35),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.offline_pin_outlined, size: 16, color: AppTheme.secondary),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Once installed, choose Guest mode to import PDFs, write notes, draw ink, and export briefs with zero server or internet required.',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ),
              if (_statusMsg != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    _statusMsg!,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.brand,
                    ),
                  ),
                ),
              for (final t in tiles) t.widget,
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
