import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../model/civic_report.dart';
import '../model/duplicate_report.dart';
import 'report_wizard_palette.dart';

/// US-33 duplicate sheet shown after the citizen taps Send report.
///
/// When the draft matches a nearby open report, nothing is filed: this sheet
/// presents the existing report in full (large photo, description, location
/// and time) and lets the citizen support it instead or file a separate issue.
class NsDuplicateReportAlert extends StatefulWidget {
  const NsDuplicateReportAlert({
    super.key,
    required this.matches,
    required this.strings,
    required this.onUpvote,
    required this.onSubmitAnyway,
    required this.onClose,
  });

  final List<NearbyReportMatch> matches;
  final AppStrings strings;

  /// Supports the existing report; returns false when it could not be saved.
  final Future<bool> Function(SubmittedReport report) onUpvote;
  final VoidCallback onSubmitAnyway;
  final VoidCallback onClose;

  @override
  State<NsDuplicateReportAlert> createState() => _NsDuplicateReportAlertState();
}

class _NsDuplicateReportAlertState extends State<NsDuplicateReportAlert> {
  String? _busyReportId;
  String? _error;

  Future<void> _upvote(SubmittedReport report) async {
    if (_busyReportId != null) return;
    setState(() {
      _busyReportId = report.id;
      _error = null;
    });
    final supported = await widget.onUpvote(report);
    if (!mounted) return;
    if (supported) {
      Navigator.of(context).pop('upvoted');
      return;
    }
    setState(() {
      _busyReportId = null;
      _error = widget.strings.reportDuplicateUpvoteFailed;
    });
  }

  void _close() {
    if (_busyReportId != null) return;
    widget.onClose();
    Navigator.of(context).pop();
  }

  void _submitAnyway() {
    if (_busyReportId != null) return;
    widget.onSubmitAnyway();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    final strings = widget.strings;
    final busy = _busyReportId != null;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.92;

    return Container(
      key: const Key('report-duplicate-popup'),
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: p.canvas,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.48 : 0.16),
            blurRadius: 32,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(
                color: p.muted.withValues(alpha: 0.38),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.reportDuplicateTitle,
                        style: TextStyle(
                          fontSize: 22,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.45,
                          color: p.heading,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        strings.reportDuplicateSubtitle,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          fontWeight: FontWeight.w500,
                          color: p.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                _CloseButton(
                  onPressed: busy ? null : _close,
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < widget.matches.length; i++) ...[
                    if (i > 0) ...[
                      const SizedBox(height: 22),
                      Divider(height: 0.75, thickness: 0.75, color: p.hairline),
                      const SizedBox(height: 22),
                    ],
                    _DuplicateFullReportCard(
                      match: widget.matches[i],
                      strings: strings,
                      busy: busy,
                      upvoting: _busyReportId == widget.matches[i].report.id,
                      onUpvote: () => _upvote(widget.matches[i].report),
                    ),
                  ],
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: p.surface,
              border: Border(top: BorderSide(color: p.hairline, width: 0.75)),
            ),
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_error != null) ...[
                    _ErrorNotice(message: _error!, palette: p),
                    const SizedBox(height: 10),
                  ],
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: TextButton(
                      key: const Key('report-duplicate-dismiss'),
                      onPressed: busy ? null : _submitAnyway,
                      style: TextButton.styleFrom(
                        foregroundColor: p.accent,
                        disabledForegroundColor: p.muted,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                          fontFamily: 'Geist',
                          fontSize: 14.5,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.1,
                        ),
                      ),
                      child: Text(
                        strings.reportDuplicateSubmitAnyway,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onPressed, required this.tooltip});

  final VoidCallback? onPressed;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return IconButton(
      key: const Key('report-duplicate-close'),
      onPressed: onPressed,
      tooltip: tooltip,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        backgroundColor: p.surfaceSecondary,
        foregroundColor: p.ink,
        disabledBackgroundColor: p.surfaceSecondary,
        disabledForegroundColor: p.muted,
        shape: const CircleBorder(),
      ),
      icon: const Icon(Icons.close_rounded, size: 21),
    );
  }
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice({required this.message, required this.palette});

  final String message;
  final ReportWizardPalette palette;

  @override
  Widget build(BuildContext context) {
    final ink = palette.isDark
        ? const Color(0xFFFF6961)
        : const Color(0xFFB3261E);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: ink.withValues(alpha: palette.isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: ink),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              key: const Key('report-duplicate-error'),
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Full existing-report content with a large photo, description and metadata.
class _DuplicateFullReportCard extends StatelessWidget {
  const _DuplicateFullReportCard({
    required this.match,
    required this.strings,
    required this.busy,
    required this.upvoting,
    required this.onUpvote,
  });

  final NearbyReportMatch match;
  final AppStrings strings;
  final bool busy;
  final bool upvoting;
  final VoidCallback onUpvote;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    final report = match.report;
    final deskTint = p.deskTint(report.category.desk);
    final imageUrl = (report.photoUrl ?? report.thumbnailUrl)?.trim();
    final metres = match.distanceMeters.round();
    final categoryLabel = report.category.label(strings);
    final description = report.description.trim();
    final location = _locationLine(report);
    final date = _dateLabel(report.createdAt);
    final ward = report.ward;
    final primaryFill = p.isDark ? const Color(0xFF1F7E38) : p.accentButton;

    final metaRows = <({IconData icon, String text})>[
      if (ward != null || location.isNotEmpty)
        (
          icon: Icons.place_outlined,
          text: [
            if (ward != null) strings.wardTitle(ward),
            if (location.isNotEmpty) location,
          ].join(' · '),
        ),
      (icon: Icons.schedule_rounded, text: date),
      if (report.likeCount > 0)
        (
          icon: Icons.thumb_up_alt_outlined,
          text: strings.feedLikesCount(report.likeCount),
        ),
    ];

    return Column(
      key: Key('report-duplicate-card-${report.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          key: Key('report-duplicate-image-${report.id}'),
          aspectRatio: 16 / 9,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: imageUrl != null && imageUrl.isNotEmpty
                ? Image.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
                    semanticLabel: categoryLabel,
                    loadingBuilder: (context, child, progress) {
                      if (progress == null) return child;
                      return ColoredBox(color: p.surfaceSecondary);
                    },
                    errorBuilder: (_, _, _) => _ReportImageFallback(
                      icon: report.category.icon,
                      tint: deskTint,
                      label: categoryLabel,
                    ),
                  )
                : _ReportImageFallback(
                    icon: report.category.icon,
                    tint: deskTint,
                    label: categoryLabel,
                  ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _InfoPill(
              icon: report.category.icon,
              iconColor: deskTint,
              label: categoryLabel,
            ),
            _InfoPill(
              icon: Icons.near_me_rounded,
              iconColor: p.accent,
              label: strings.reportDuplicateDistance(metres),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          description.isEmpty ? categoryLabel : description,
          key: Key('report-duplicate-description-${report.id}'),
          style: TextStyle(
            fontSize: 17,
            height: 1.4,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
            color: p.heading,
          ),
        ),
        const SizedBox(height: 14),
        WizardGroupedCard(
          radius: 16,
          color: p.surface,
          borderColor: p.hairline,
          child: Column(
            children: [
              for (var i = 0; i < metaRows.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 0.75,
                    thickness: 0.75,
                    indent: 46,
                    color: p.hairline,
                  ),
                _DetailRow(icon: metaRows[i].icon, text: metaRows[i].text),
              ],
            ],
          ),
        ),
        if (report.quickTags.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in report.quickTags)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: p.surfaceSecondary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    tag,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.ink,
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            key: Key('report-duplicate-upvote-${report.id}'),
            onPressed: busy ? null : onUpvote,
            style: FilledButton.styleFrom(
              backgroundColor: primaryFill,
              foregroundColor: Colors.white,
              disabledBackgroundColor: p.surfaceSecondary,
              disabledForegroundColor: p.muted,
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              textStyle: const TextStyle(
                fontFamily: 'Geist',
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
            icon: upvoting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.thumb_up_alt_rounded, size: 18),
            label: Text(
              strings.reportDuplicateUpvote,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
  }

  static String _locationLine(SubmittedReport report) {
    final label = report.locationLabel?.trim() ?? '';
    if (label.isNotEmpty) return label;
    final municipality = report.municipality?.trim() ?? '';
    if (municipality.isNotEmpty) return municipality;
    return report.coordinates;
  }

  static String _dateLabel(DateTime value) {
    final local = value.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({
    required this.icon,
    required this.iconColor,
    required this.label,
  });

  final IconData icon;
  final Color iconColor;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: p.hairline, width: 0.75),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: iconColor),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: p.heading,
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: p.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14,
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: p.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReportImageFallback extends StatelessWidget {
  const _ReportImageFallback({
    required this.icon,
    required this.tint,
    required this.label,
  });

  final IconData icon;
  final Color tint;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return Semantics(
      image: true,
      label: label,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              tint.withValues(alpha: p.isDark ? 0.30 : 0.18),
              p.surfaceSecondary,
            ],
          ),
        ),
        child: Center(
          child: Container(
            width: 76,
            height: 76,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: p.surface.withValues(alpha: p.isDark ? 0.28 : 0.62),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 36, color: tint),
          ),
        ),
      ),
    );
  }
}
