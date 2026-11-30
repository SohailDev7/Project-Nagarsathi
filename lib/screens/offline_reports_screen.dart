import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/civic_report.dart';
import '../services/report_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_primary_button.dart';

/// Reports that were filed without a connection and are still waiting on this
/// phone.
///
/// The queue lives in [ReportService] and is sent automatically when the app
/// next opens online; this screen exists so the citizen can see exactly what is
/// still unsent, send it now, or drop one they no longer want.
class OfflineReportsScreen extends StatefulWidget {
  const OfflineReportsScreen({super.key, this.service});

  /// Overridable for tests.
  final ReportService? service;

  @override
  State<OfflineReportsScreen> createState() => _OfflineReportsScreenState();
}

class _OfflineReportsScreenState extends State<OfflineReportsScreen> {
  late final ReportService _service = widget.service ?? ReportService.instance;

  List<QueuedReport> _items = const [];
  bool _loading = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await _service.pendingReports();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _sendNow() async {
    if (_sending || _items.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _sending = true);

    final sent = await _service.flushPending();
    await _load();
    if (!mounted) return;

    setState(() => _sending = false);
    final strings = context.l10n;
    _showMessage(
      sent > 0
          ? strings.offlineReportsSentMessage(sent)
          : strings.offlineReportsSentNothing,
    );
  }

  Future<void> _remove(SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final strings = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.offlineReportsRemoveTitle),
        content: Text(strings.offlineReportsRemoveBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.offlineReportsRemove),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _service.removePending(report.id);
    await _load();
  }

  void _showMessage(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return Scaffold(
      body: NsBackground(
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 20, 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NsBackButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.offlineReportsTitle,
                            style: TextStyle(
                              fontSize: 19,
                              height: 1.2,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.4,
                              color: tokens.heading,
                            ),
                          ),
                          if (!_loading && _items.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              strings.offlineReportsWaiting(_items.length),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: tokens.muted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: _buildBody(strings, tokens)),
              SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 430),
                    child: NsPrimaryButton(
                      key: const Key('offline-reports-send'),
                      label: strings.offlineReportsSendNow,
                      icon: Icons.cloud_upload_rounded,
                      isLoading: _sending,
                      onPressed: _items.isEmpty || _sending ? null : _sendNow,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(AppStrings strings, NsColors tokens) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    if (_items.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: tokens.border, width: 1.2),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.cloud_done_rounded,
                  size: 22,
                  color: tokens.accentText,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    strings.offlineReportsEmpty,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      fontWeight: FontWeight.w700,
                      color: tokens.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      itemCount: _items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = _items[index];
        return _QueuedReportCard(
          item: item,
          onRemove: () => _remove(item.report),
        );
      },
    );
  }
}

/// One unsent report: its photo, category, what it says, where it is and when
/// it was filed.
class _QueuedReportCard extends StatelessWidget {
  const _QueuedReportCard({required this.item, required this.onRemove});

  final QueuedReport item;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final report = item.report;
    final place = report.locationLabel ?? report.coordinates;
    final created = report.createdAt.toLocal();
    final photo = item.photo;
    final photoUrl = report.thumbnailUrl ?? report.photoUrl;

    Widget placeholder() => Container(
      color: tokens.surfaceSoft,
      child: Icon(report.category.icon, size: 24, color: tokens.heading),
    );

    Widget thumbnail() {
      if (photo != null && photo.isNotEmpty) {
        return Image.memory(photo, fit: BoxFit.cover, gaplessPlayback: true);
      }
      if (photoUrl != null && photoUrl.isNotEmpty) {
        return Image.network(
          photoUrl,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => placeholder(),
        );
      }
      return placeholder();
    }

    return Container(
      key: Key('offline-report-${report.id}'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.05),
            offset: const Offset(0, 5),
            blurRadius: 14,
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(width: 66, height: 66, child: thumbnail()),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        report.category.label(strings),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                          color: tokens.heading,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    NsChip(
                      label: strings.reportStatusPending,
                      tone: NsChipTone.sun,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  report.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: tokens.ink,
                  ),
                ),
                if (place.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        Icons.place_outlined,
                        size: 11,
                        color: tokens.accentText,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          place,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 3),
                Text(
                  '${created.day}/${created.month}/${created.year}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: Key('offline-report-remove-${report.id}'),
            tooltip: strings.offlineReportsRemove,
            visualDensity: VisualDensity.compact,
            iconSize: 19,
            color: tokens.muted,
            onPressed: onRemove,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
    );
  }
}
