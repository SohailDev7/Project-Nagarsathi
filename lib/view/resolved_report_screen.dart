import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../repo/resolution_feedback_service.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_segmented_control.dart';
import 'reopen_report_screen.dart';
import 'report_timeline_screen.dart';

/// US-39: the screen a citizen opens after the ward closes their report.
///
/// It puts the citizen's photo (Before) next to the worker's proof photo
/// (After), either side by side or in an interactive slider. Either photo
/// opens in a pinch-to-zoom modal. The screen also shows the resolution date,
/// the resolving department, the officer's summary comments, and asks
/// "Is this issue satisfactorily resolved?".
class ResolvedReportScreen extends StatefulWidget {
  const ResolvedReportScreen({
    super.key,
    required this.report,
    this.feedbackService,
    this.canReopen = false,
  });

  final SubmittedReport report;

  /// True when the viewer is the author and the re-open window is still open.
  final bool canReopen;

  /// Overridable for tests.
  final ResolutionFeedbackService? feedbackService;

  @override
  State<ResolvedReportScreen> createState() => _ResolvedReportScreenState();
}

class _ResolvedReportScreenState extends State<ResolvedReportScreen> {
  static const _segments = ['Side by side', 'Slider'];

  int _mode = 0;
  double _split = 0.5;
  bool? _satisfied;
  bool _ratingLoaded = false;
  bool _savingRating = false;

  ResolutionFeedbackService get _feedback =>
      widget.feedbackService ?? ResolutionFeedbackService.instance;

  String? get _beforeUrl {
    final urls = widget.report.photoUrls;
    return urls.isEmpty ? null : urls.first;
  }

  String? get _afterUrl {
    final urls = widget.report.resolutionPhotos;
    return urls.isEmpty ? null : urls.first;
  }

  @override
  void initState() {
    super.initState();
    _loadRating();
  }

  Future<void> _loadRating() async {
    final value = await _feedback.loadRating(widget.report.id);
    if (!mounted) return;
    setState(() {
      _satisfied = value;
      _ratingLoaded = true;
    });
  }

  Future<void> _rate(bool satisfied) async {
    if (_savingRating) return;
    HapticFeedback.selectionClick();
    setState(() {
      _satisfied = satisfied;
      _savingRating = true;
    });
    await _feedback.saveRating(widget.report.id, satisfied: satisfied);
    if (!mounted) return;
    setState(() => _savingRating = false);
  }

  /// US-41: lets the author re-open this resolved report from the result
  /// screen. Returns to the previous screen once the report is disputed.
  Future<void> _reopen() async {
    HapticFeedback.selectionClick();
    final strings = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final reopened = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ReopenReportScreen(report: widget.report),
      ),
    );
    if (reopened != true || !mounted) return;
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(strings.reportReopened)));
    Navigator.of(context).pop();
  }

  void _openZoom(String url, String label) {
    HapticFeedback.selectionClick();
    showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: EdgeInsets.zero,
        child: SizedBox.expand(
          child: Stack(
            key: const Key('resolution-photo-zoom'),
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  key: const Key('resolution-zoom-viewer'),
                  minScale: 1,
                  maxScale: 5,
                  child: Center(
                    child: Image.network(
                      url,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.broken_image_outlined,
                        color: Colors.white54,
                        size: 48,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 12,
                left: 12,
                child: SafeArea(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: SafeArea(
                  child: IconButton(
                    key: const Key('resolution-zoom-close'),
                    tooltip: 'Close',
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white,
                      size: 26,
                    ),
                    onPressed: () => Navigator.of(dialogContext).pop(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final report = widget.report;
    final hasComparison = _beforeUrl != null || _afterUrl != null;

    return Scaffold(
      backgroundColor: tokens.background,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              decoration: BoxDecoration(
                color: tokens.background,
                border: Border(
                  bottom: BorderSide(
                    color: tokens.hairline.withValues(alpha: 0.45),
                  ),
                ),
              ),
              child: Row(
                children: [
                  const NsBackButton(),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Resolved report',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: tokens.heading,
                        letterSpacing: -0.35,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.mint,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.verified_rounded,
                          size: 15,
                          color: tokens.accentText,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Resolved',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.accentText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildSummary(context, report),
                        if (hasComparison) ...[
                          const SizedBox(height: 14),
                          _buildComparison(context),
                        ],
                        const SizedBox(height: 14),
                        _buildDetails(context, report),
                        const SizedBox(height: 14),
                        _buildRating(context),
                        if (widget.canReopen) ...[
                          const SizedBox(height: 14),
                          _buildReopenButton(context),
                        ],
                        const SizedBox(height: 14),
                        _buildTimelineButton(context, report),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummary(BuildContext context, SubmittedReport report) {
    final tokens = NsColors.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(report.category.icon, size: 17, color: tokens.accentText),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  report.category.label(context.l10n),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.accentText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            report.description,
            style: TextStyle(
              fontSize: 18,
              height: 1.32,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: tokens.heading,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComparison(BuildContext context) {
    final tokens = NsColors.of(context);
    final before = _beforeUrl;
    final after = _afterUrl;
    final both = before != null && after != null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.compare_rounded,
                size: 18,
                color: tokens.accentText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Before & After',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: tokens.heading,
                  ),
                ),
              ),
            ],
          ),
          if (both) ...[
            const SizedBox(height: 8),
            NsSegmentedControl(
              key: const Key('resolution-view-toggle'),
              segments: _segments,
              selectedIndex: _mode,
              onChanged: (index) => setState(() => _mode = index),
            ),
          ],
          const SizedBox(height: 12),
          if (both && _mode == 0)
            Row(
              children: [
                Expanded(
                  child: _ComparePhoto(
                    key: const Key('resolution-before-photo'),
                    url: before,
                    label: 'Before',
                    height: 190,
                    onTap: () => _openZoom(before, 'Before'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ComparePhoto(
                    key: const Key('resolution-after-photo'),
                    url: after,
                    label: 'After',
                    height: 190,
                    onTap: () => _openZoom(after, 'After'),
                  ),
                ),
              ],
            )
          else if (both)
            Column(
              children: [
                _BeforeAfterSlider(
                  key: const Key('resolution-slider'),
                  beforeUrl: before,
                  afterUrl: after,
                  split: _split,
                  onSplitChanged: (value) => setState(() => _split = value),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('resolution-zoom-before'),
                        onPressed: () => _openZoom(before, 'Before'),
                        icon: const Icon(Icons.zoom_in_rounded, size: 18),
                        label: const Text('Zoom before'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('resolution-zoom-after'),
                        onPressed: () => _openZoom(after, 'After'),
                        icon: const Icon(Icons.zoom_in_rounded, size: 18),
                        label: const Text('Zoom after'),
                      ),
                    ),
                  ],
                ),
              ],
            )
          else
            _ComparePhoto(
              key: const Key('resolution-single-photo'),
              url: (after ?? before)!,
              label: after != null ? 'After' : 'Before',
              height: 220,
              onTap: () => _openZoom(
                (after ?? before)!,
                after != null ? 'After' : 'Before',
              ),
            ),
          if (before == null && after != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'No before photo was attached to this report.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: tokens.muted,
                ),
              ),
            ),
          if (after == null && before != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'No after photo was uploaded yet.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: tokens.muted,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDetails(BuildContext context, SubmittedReport report) {
    final tokens = NsColors.of(context);
    final resolvedAt = report.resolutionDate;
    final department = report.resolvingDepartmentLabel ?? 'Ward office';
    final comment =
        report.resolutionComment ?? 'No officer comments were added.';

    return Container(
      key: const Key('resolution-details'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.task_alt_rounded,
                size: 18,
                color: tokens.accentText,
              ),
              const SizedBox(width: 8),
              Text(
                'Resolution details',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: tokens.heading,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _DetailLine(
            icon: Icons.event_available_rounded,
            label: 'Resolved on',
            value: resolvedAt == null
                ? 'Date not recorded'
                : _formatResolvedDate(context, resolvedAt),
            valueKey: const Key('resolution-date'),
          ),
          const SizedBox(height: 10),
          _DetailLine(
            icon: Icons.apartment_rounded,
            label: 'Resolving department',
            value: department,
            valueKey: const Key('resolution-department'),
          ),
          const SizedBox(height: 10),
          _DetailLine(
            icon: Icons.notes_rounded,
            label: 'Officer comments',
            value: comment,
            valueKey: const Key('resolution-comments'),
          ),
        ],
      ),
    );
  }

  Widget _buildRating(BuildContext context) {
    final tokens = NsColors.of(context);
    final selected = _satisfied;
    final rated = _ratingLoaded && selected != null;

    return Container(
      key: const Key('resolution-rating-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.rate_review_rounded,
                size: 18,
                color: tokens.accentText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Is this issue satisfactorily resolved?',
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: tokens.heading,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _RatingButton(
                  key: const Key('resolution-rating-yes'),
                  label: 'Yes, it is fixed',
                  icon: Icons.thumb_up_alt_rounded,
                  selected: selected == true,
                  onPressed: _savingRating ? null : () => _rate(true),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _RatingButton(
                  key: const Key('resolution-rating-no'),
                  label: 'No, not yet',
                  icon: Icons.thumb_down_alt_rounded,
                  selected: selected == false,
                  onPressed: _savingRating ? null : () => _rate(false),
                ),
              ),
            ],
          ),
          if (rated) ...[
            const SizedBox(height: 10),
            Text(
              'Thanks for your feedback.',
              key: const Key('resolution-rating-thanks'),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tokens.accentText,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildReopenButton(BuildContext context) {
    return OutlinedButton.icon(
      key: const Key('resolution-reopen-btn'),
      onPressed: _reopen,
      icon: const Icon(Icons.restart_alt_rounded, size: 18),
      label: Text(context.l10n.reportReopen),
    );
  }

  Widget _buildTimelineButton(BuildContext context, SubmittedReport report) {
    return OutlinedButton.icon(
      key: const Key('resolution-view-timeline'),
      onPressed: () {
        final rawTitle = report.description.trim();
        final title = rawTitle.isEmpty
            ? report.category.label(context.l10n)
            : rawTitle;
        Navigator.of(context).push(
          NsPageRoute<void>(
            builder: (_) => ReportTimelineScreen(
              reportId: report.id,
              initialTitle: title,
              initialWard: report.ward == null ? null : 'Ward ${report.ward}',
              initialTrackingCode: report.trackingCode,
            ),
          ),
        );
      },
      icon: const Icon(Icons.timeline_rounded, size: 18),
      label: const Text('View full timeline'),
    );
  }

  static String _formatResolvedDate(BuildContext context, DateTime value) {
    final local = value.toLocal();
    final date = MaterialLocalizations.of(context).formatMediumDate(local);
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '$date · $hour:$minute $period';
  }
}

/// One Before or After photo that opens the zoom modal on tap.
class _ComparePhoto extends StatelessWidget {
  const _ComparePhoto({
    super.key,
    required this.url,
    required this.label,
    required this.height,
    required this.onTap,
  });

  final String url;
  final String label;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  color: tokens.surfaceSoft,
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: tokens.muted,
                  ),
                ),
              ),
              Positioned(
                left: 8,
                top: 8,
                child: _PhotoLabel(text: label),
              ),
              Positioned(
                right: 8,
                bottom: 8,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.zoom_out_map_rounded,
                    size: 16,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Interactive before/after slider: drag the divider to reveal more of one
/// photo. The left side shows the citizen's Before photo and the right side
/// shows the worker's After photo.
class _BeforeAfterSlider extends StatelessWidget {
  const _BeforeAfterSlider({
    super.key,
    required this.beforeUrl,
    required this.afterUrl,
    required this.split,
    required this.onSplitChanged,
  });

  final String beforeUrl;
  final String afterUrl;
  final double split;
  final ValueChanged<double> onSplitChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            final dividerX = width * split;

            void update(double dx) {
              onSplitChanged((dx / width).clamp(0.05, 0.95));
            }

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (details) =>
                  update(details.localPosition.dx),
              onHorizontalDragUpdate: (details) =>
                  update(details.localPosition.dx),
              onTapDown: (details) => update(details.localPosition.dx),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.network(
                    beforeUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      color: tokens.surfaceSoft,
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: tokens.muted,
                      ),
                    ),
                  ),
                  ClipRect(
                    clipper: _RightSideClipper(split),
                    child: Image.network(
                      afterUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        color: tokens.surfaceSoft,
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.broken_image_outlined,
                          color: tokens.muted,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: dividerX - 1,
                    top: 0,
                    bottom: 0,
                    child: Container(width: 2, color: Colors.white),
                  ),
                  Positioned(
                    left: dividerX - 18,
                    top: height / 2 - 18,
                    child: Container(
                      key: const Key('resolution-slider-handle'),
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black26,
                            blurRadius: 6,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.unfold_more_rounded,
                        size: 20,
                        color: Colors.black87,
                      ),
                    ),
                  ),
                  const Positioned(
                    left: 8,
                    top: 8,
                    child: _PhotoLabel(text: 'Before'),
                  ),
                  const Positioned(
                    right: 8,
                    top: 8,
                    child: _PhotoLabel(text: 'After'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RightSideClipper extends CustomClipper<Rect> {
  const _RightSideClipper(this.fraction);

  final double fraction;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    size.width * fraction,
    0,
    size.width,
    size.height,
  );

  @override
  bool shouldReclip(covariant _RightSideClipper oldClipper) =>
      oldClipper.fraction != fraction;
}

class _PhotoLabel extends StatelessWidget {
  const _PhotoLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.58),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11.5,
          height: 1,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({
    required this.icon,
    required this.label,
    required this.value,
    required this.valueKey,
  });

  final IconData icon;
  final String label;
  final String value;
  final Key valueKey;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 16, color: tokens.muted),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                key: valueKey,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: tokens.heading,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RatingButton extends StatelessWidget {
  const _RatingButton({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Opacity(
      opacity: onPressed == null ? 0.6 : 1,
      child: Material(
        color: selected ? tokens.mint : tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 16,
                    color: selected ? tokens.accentText : tokens.heading,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: selected ? tokens.accentText : tokens.heading,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
