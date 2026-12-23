import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../model/civic_report.dart';
import '../model/duplicate_report.dart';
import 'report_wizard_palette.dart';

/// US-33 duplicate alert banner shown on the review step.
///
/// Lists the nearby open reports with the same category and offers one-tap
/// support instead of filing a duplicate, while keeping the separate-issue
/// path open.
class NsDuplicateReportAlert extends StatelessWidget {
  const NsDuplicateReportAlert({
    super.key,
    required this.matches,
    required this.strings,
    required this.onUpvote,
    required this.onSubmitAnyway,
    this.upvotingReportId,
    this.maxPreviews = 3,
  });

  final List<NearbyReportMatch> matches;
  final AppStrings strings;
  final ValueChanged<SubmittedReport> onUpvote;
  final VoidCallback onSubmitAnyway;

  /// Id of the report whose upvote is being saved, when one is in flight.
  final String? upvotingReportId;

  /// Most preview cards shown, so the banner stays short.
  final int maxPreviews;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    final tint = p.warning;
    final previews = matches.take(maxPreviews).toList(growable: false);

    return Container(
      key: const Key('report-duplicate-banner'),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: p.isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tint.withValues(alpha: 0.42), width: 0.9),
      ),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.warning_amber_rounded, size: 20, color: tint),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  strings.reportDuplicateTitle,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: p.heading,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            strings.reportDuplicateSubtitle,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              fontWeight: FontWeight.w500,
              color: p.muted,
            ),
          ),
          for (final match in previews) ...[
            const SizedBox(height: 10),
            _DuplicatePreviewCard(
              match: match,
              strings: strings,
              busy: upvotingReportId != null,
              upvoting: upvotingReportId == match.report.id,
              onUpvote: () => onUpvote(match.report),
            ),
          ],
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            child: TextButton(
              key: const Key('report-duplicate-dismiss'),
              onPressed: upvotingReportId != null ? null : onSubmitAnyway,
              child: Text(
                strings.reportDuplicateSubmitAnyway,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: p.accent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Preview card for one nearby report, with its upvote button.
class _DuplicatePreviewCard extends StatelessWidget {
  const _DuplicatePreviewCard({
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
    final imageUrl =
        report.thumbnailUrl ?? report.photoUrl;
    final metres = match.distanceMeters.round();

    return Container(
      key: Key('report-duplicate-card-${report.id}'),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: p.hairline, width: 0.75),
      ),
      padding: const EdgeInsets.all(11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: imageUrl != null && imageUrl.trim().isNotEmpty
                      ? Image.network(
                          imageUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => _CategoryThumb(
                            icon: report.category.icon,
                            tint: deskTint,
                          ),
                        )
                      : _CategoryThumb(
                          icon: report.category.icon,
                          tint: deskTint,
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${report.category.label(strings)} · '
                      '${strings.reportDuplicateDistance(metres)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: deskTint,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      report.description.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.35,
                        fontWeight: FontWeight.w500,
                        color: p.ink,
                      ),
                    ),
                    if (report.likeCount > 0) ...[
                      const SizedBox(height: 3),
                      Text(
                        '${report.likeCount} ${strings.reportDuplicateUpvote}'.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: p.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          SizedBox(
            width: double.infinity,
            height: 40,
            child: FilledButton.icon(
              key: Key('report-duplicate-upvote-${report.id}'),
              onPressed: busy ? null : onUpvote,
              style: FilledButton.styleFrom(
                backgroundColor: p.accentButton,
                foregroundColor: Colors.white,
                disabledBackgroundColor: p.surfaceSecondary,
                disabledForegroundColor: p.muted,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                textStyle: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.1,
                ),
              ),
              icon: upvoting
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.thumb_up_alt_rounded, size: 16),
              label: Text(
                strings.reportDuplicateUpvote,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryThumb extends StatelessWidget {
  const _CategoryThumb({required this.icon, required this.tint});

  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return ColoredBox(
      color: tint.withValues(alpha: p.isDark ? 0.20 : 0.10),
      child: Center(child: Icon(icon, size: 24, color: tint)),
    );
  }
}
