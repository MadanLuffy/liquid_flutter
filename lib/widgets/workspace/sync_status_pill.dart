import 'package:flutter/material.dart';

import '../../services/sync_engine.dart';
import '../../theme/app_theme.dart';

/// Compact collaboration status pill: `Synced` / `Syncing…` / `Offline (N pending)`.
class SyncStatusPill extends StatelessWidget {
  final VoidCallback? onTap;

  const SyncStatusPill({super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    final engine = SyncEngine.instance;
    return ListenableBuilder(
      listenable: engine,
      builder: (ctx, _) {
        final pending = engine.pendingCount;
        final (label, color, icon) = switch (engine.status) {
          SyncStatusKind.synced => (
              pending > 0 ? 'Synced ($pending)' : 'Synced',
              AppTheme.secondary,
              Icons.cloud_done_outlined,
            ),
          SyncStatusKind.syncing => (
              pending > 0 ? 'Syncing ($pending)…' : 'Syncing…',
              AppTheme.brand,
              Icons.sync_rounded,
            ),
          SyncStatusKind.offline => (
              pending > 0 ? 'Offline ($pending pending)' : 'Offline',
              context.textMuted,
              Icons.cloud_off_outlined,
            ),
        };
        return InkWell(
          onTap: onTap ?? () => engine.flush(),
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: color.withValues(alpha: 0.35)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 12, color: color),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
