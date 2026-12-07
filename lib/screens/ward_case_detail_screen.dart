import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../features/staff/view_models/ward_triage_view_model.dart';
import '../l10n/app_strings.dart';
import '../models/civic_report.dart';
import '../models/municipality.dart';
import '../models/ward_zone.dart';
import '../services/location_service.dart';
import '../services/ward_zone_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_case_location_map.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_voice_note_player.dart';

/// One report, everything on one screen (US-25).
///
/// The ward officer sees every attachment the citizen filed - photos, the
/// video clip and the voice note - next to the pinpoint map, the suggested
/// category and either the citizen's callback details or their anonymous
/// status, so the issue can be judged without calling anyone.
class WardCaseDetailScreen extends StatefulWidget {
  const WardCaseDetailScreen({
    super.key,
    required this.report,
    required this.viewModel,
    this.locationService = const LocationService(),
    this.wardZoneService,
  });

  final SubmittedReport report;
  final WardTriageViewModel viewModel;

  /// Overridable for tests.
  final LocationService locationService;
  final WardZoneService? wardZoneService;

  @override
  State<WardCaseDetailScreen> createState() => _WardCaseDetailScreenState();
}

class _WardCaseDetailScreenState extends State<WardCaseDetailScreen> {
  List<String> _landmarks = const [];
  WardZone? _zone;

  @override
  void initState() {
    super.initState();
    _loadLandmarks();
    _loadWardZone();
  }

  Future<void> _loadLandmarks() async {
    final latitude = widget.report.latitude;
    final longitude = widget.report.longitude;
    if (latitude == null || longitude == null) return;
    final landmarks = await widget.locationService.nearbyLandmarks(
      latitude,
      longitude,
      limit: 3,
    );
    if (!mounted || landmarks.isEmpty) return;
    setState(() => _landmarks = landmarks);
  }

  Future<void> _loadWardZone() async {
    final ward = widget.report.ward;
    if (ward == null) return;
    try {
      final service = widget.wardZoneService ?? WardZoneService.instance;
      final zones = await service.loadActive(
        Municipality.fromValue(widget.report.municipality),
      );
      WardZone? match;
      for (final zone in zones) {
        if (zone.ward == ward) {
          match = zone;
          break;
        }
      }
      if (!mounted || match == null) return;
      setState(() => _zone = match);
    } catch (_) {
      // Boundaries are helpful context, not a requirement: the case still
      // renders when the ward outline cannot be loaded.
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final report = widget.viewModel.filteredReports.firstWhere(
          (item) => item.id == widget.report.id,
          orElse: () => widget.report,
        );
        final updating = widget.viewModel.isUpdating(report.id);
        final status = caseStatusMeta(report.status);
        final action = caseNextAction(report.status);

        return Scaffold(
          body: NsBackground(
            staff: true,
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
                                'Case detail',
                                style: TextStyle(
                                  fontSize: 19,
                                  height: 1.2,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.4,
                                  color: tokens.heading,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${report.trackingCode} · Ward ${report.ward ?? '-'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        NsChip(
                          key: const Key('case-detail-status'),
                          label: status.label,
                          tone: status.tone,
                          compact: true,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 30),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _SummaryCard(report: report),
                              const SizedBox(height: 18),
                              _SectionTitle(
                                label: 'Evidence',
                                icon: Icons.perm_media_rounded,
                              ),
                              const SizedBox(height: 8),
                              _Evidence(
                                report: report,
                                locationService: widget.locationService,
                              ),
                              const SizedBox(height: 18),
                              _SectionTitle(
                                label: 'Location',
                                icon: Icons.map_rounded,
                              ),
                              const SizedBox(height: 8),
                              _LocationCard(
                                report: report,
                                zone: _zone,
                                landmarks: _landmarks,
                              ),
                              const SizedBox(height: 18),
                              _SectionTitle(
                                label: 'Citizen',
                                icon: Icons.person_rounded,
                              ),
                              const SizedBox(height: 8),
                              _CitizenCard(report: report),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // The next triage step stays pinned so the officer never
                  // has to scroll past the evidence to act on it.
                  if (action != null ||
                      widget.viewModel.actionError != null)
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                      decoration: BoxDecoration(
                        color: tokens.surface,
                        border: Border(
                          top: BorderSide(color: tokens.border, width: 1.2),
                        ),
                      ),
                      child: SafeArea(
                        top: false,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (widget.viewModel.actionError != null) ...[
                              Text(
                                widget.viewModel.actionError!,
                                key: const Key('case-action-error'),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            if (action != null)
                              FilledButton.icon(
                                key: action.buttonKey,
                                onPressed: updating
                                    ? null
                                    : () => _advance(report, action),
                                icon: updating
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : Icon(action.icon, size: 18),
                                label: Text(action.label),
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
      },
    );
  }

  Future<void> _advance(
    SubmittedReport report,
    ({
      Key buttonKey,
      String nextStatus,
      String label,
      IconData icon,
      String successMessage,
    })
    action,
  ) async {
    final ok = await widget.viewModel.updateReportStatus(
      report.id,
      action.nextStatus,
    );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? action.successMessage
              : (widget.viewModel.actionError ??
                    'Could not update report status.'),
        ),
      ),
    );
    if (ok) Navigator.of(context).maybePop();
  }
}

// ── Shared triage metadata ───────────────────────────────────────────────────

/// Chip tone for a report's urgency, shared by the queue and the case screen.
NsChipTone reportPriorityTone(ReportPriority priority) => switch (priority) {
  ReportPriority.critical => NsChipTone.sun,
  ReportPriority.high => NsChipTone.sun,
  ReportPriority.medium => NsChipTone.sky,
  ReportPriority.low => NsChipTone.green,
};

/// Label and tone shown for a report status.
({String label, NsChipTone tone}) caseStatusMeta(String status) =>
    switch (status) {
      SubmittedReport.statusUnderReview => (
        label: 'Under review',
        tone: NsChipTone.sky,
      ),
      SubmittedReport.statusAssigned => (
        label: 'Assigned',
        tone: NsChipTone.sun,
      ),
      SubmittedReport.statusResolved => (
        label: 'Resolved',
        tone: NsChipTone.green,
      ),
      _ => (label: 'Reported', tone: NsChipTone.muted),
    };

/// Next triage step for a status, or null once the case is closed.
({
  Key buttonKey,
  String nextStatus,
  String label,
  IconData icon,
  String successMessage,
})?
caseNextAction(String status) => switch (status) {
  SubmittedReport.statusReported => (
    buttonKey: const Key('triage-approve-btn'),
    nextStatus: SubmittedReport.statusUnderReview,
    label: 'Approve (Under review)',
    icon: Icons.verified_rounded,
    successMessage: 'Report approved and moved to Under review.',
  ),
  SubmittedReport.statusUnderReview => (
    buttonKey: const Key('triage-assign-btn'),
    nextStatus: SubmittedReport.statusAssigned,
    label: 'Assign to field team',
    icon: Icons.engineering_rounded,
    successMessage: 'Report assigned to field team.',
  ),
  SubmittedReport.statusAssigned => (
    buttonKey: const Key('triage-resolve-btn'),
    nextStatus: SubmittedReport.statusResolved,
    label: 'Mark resolved',
    icon: Icons.task_alt_rounded,
    successMessage: 'Report marked as resolved.',
  ),
  _ => null,
};

// ── Sections ────────────────────────────────────────────────────────────────

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.report});

  final SubmittedReport report;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return NsCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: tokens.mint,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  report.category.icon,
                  size: 22,
                  color: tokens.accentText,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SUGGESTED CATEGORY',
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 0.7,
                        fontWeight: FontWeight.w900,
                        color: tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      report.category.label(context.l10n),
                      key: const Key('case-category'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: tokens.heading,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              NsChip(
                label: report.priority.label,
                tone: reportPriorityTone(report.priority),
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            report.description,
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              fontWeight: FontWeight.w600,
              color: tokens.ink,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                Icons.thumb_up_alt_rounded,
                size: 15,
                color: tokens.accentText,
              ),
              const SizedBox(width: 5),
              Text(
                '${report.upvoteCount} upvotes',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: tokens.heading,
                ),
              ),
              const Spacer(),
              Text(
                'Filed ${_filedOn(report.createdAt)}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: tokens.muted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _filedOn(DateTime value) {
    final local = value.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }
}

class _Evidence extends StatelessWidget {
  const _Evidence({required this.report, required this.locationService});

  final SubmittedReport report;
  final LocationService locationService;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final hasAnything =
        report.photoUrls.isNotEmpty || report.hasVideo || report.hasVoiceNote;

    if (!hasAnything) {
      return NsCard(
        padding: const EdgeInsets.all(16),
        child: Text(
          'The citizen did not attach any photos, video or voice note.',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: tokens.muted,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (report.photoUrls.isNotEmpty) ...[
          _MediaLabel(
            label: '${report.photoUrls.length} '
                '${report.photoUrls.length == 1 ? 'photo' : 'photos'}',
            icon: Icons.photo_library_rounded,
          ),
          const SizedBox(height: 8),
          SizedBox(
            key: const Key('case-photo-gallery'),
            height: 132,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: report.photoUrls.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) => _CasePhoto(
                key: Key('case-photo-$index'),
                url: report.photoUrls[index],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (report.hasVideo) ...[
          _MediaLabel(label: 'Video clip', icon: Icons.videocam_rounded),
          const SizedBox(height: 8),
          _CaseVideoPlayer(
            key: const Key('case-video-player'),
            url: report.videoUrl!,
          ),
          const SizedBox(height: 12),
        ],
        if (report.hasVoiceNote) ...[
          _MediaLabel(label: 'Voice note', icon: Icons.mic_rounded),
          const SizedBox(height: 8),
          NsVoiceNotePlayer(
            url: report.voiceNoteUrl!,
            duration: report.voiceNoteDurationMs == null
                ? null
                : report.voiceNoteDuration,
            waveform: report.voiceNoteWaveform,
          ),
        ],
      ],
    );
  }
}

class _LocationCard extends StatelessWidget {
  const _LocationCard({
    required this.report,
    required this.zone,
    required this.landmarks,
  });

  final SubmittedReport report;
  final WardZone? zone;
  final List<String> landmarks;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final latitude = report.latitude;
    final longitude = report.longitude;

    if (latitude == null || longitude == null) {
      return NsCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.location_off_rounded, size: 20, color: tokens.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'This report has no map pin.',
                key: const Key('case-no-pin'),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.muted,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NsCaseLocationMap(
          latitude: latitude,
          longitude: longitude,
          zone: zone,
        ),
        const SizedBox(height: 8),
        NsCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _InfoRow(
                icon: Icons.my_location_rounded,
                label: 'Pin',
                value: '${latitude.toStringAsFixed(5)}, '
                    '${longitude.toStringAsFixed(5)}',
                valueKey: const Key('case-coordinates'),
              ),
              const SizedBox(height: 10),
              _InfoRow(
                icon: Icons.signpost_rounded,
                label: 'Nearest landmark',
                value: landmarks.isEmpty
                    ? 'No landmark name available offline'
                    : landmarks.join(' · '),
                valueKey: const Key('case-landmark'),
              ),
              if (report.locationLabel != null &&
                  report.locationLabel!.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                _InfoRow(
                  icon: Icons.place_rounded,
                  label: 'Address',
                  value: report.locationLabel!,
                ),
              ],
              const SizedBox(height: 10),
              _InfoRow(
                icon: Icons.where_to_vote_rounded,
                label: 'Ward',
                value: report.ward == null
                    ? 'Not set'
                    : 'Ward ${report.ward}'
                          '${zone == null ? '' : ' · outline shown on map'}',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CitizenCard extends StatelessWidget {
  const _CitizenCard({required this.report});

  final SubmittedReport report;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    if (report.isAnonymousCitizen) {
      return NsCard(
        key: const Key('case-citizen-anonymous'),
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: tokens.surfaceSoft,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(
                Icons.visibility_off_rounded,
                size: 20,
                color: tokens.muted,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NsChip(
                    label: 'Anonymous citizen',
                    tone: NsChipTone.muted,
                    compact: true,
                    icon: Icons.person_off_rounded,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'The citizen chose not to share their identity or contact '
                    'details with the ward.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: tokens.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return NsCard(
      key: const Key('case-citizen-contact'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _InfoRow(
            icon: Icons.badge_rounded,
            label: 'Name',
            value: report.authorName?.trim().isNotEmpty == true
                ? report.authorName!
                : 'Not provided',
          ),
          const SizedBox(height: 10),
          _InfoRow(
            icon: Icons.call_rounded,
            label: 'Phone',
            value: report.contactPhone?.trim().isNotEmpty == true
                ? report.contactPhone!
                : 'Not provided',
            valueKey: const Key('case-contact-phone'),
          ),
          const SizedBox(height: 10),
          _InfoRow(
            icon: Icons.alternate_email_rounded,
            label: 'Email',
            value: report.contactEmail?.trim().isNotEmpty == true
                ? report.contactEmail!
                : 'Not provided',
            valueKey: const Key('case-contact-email'),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      children: [
        Icon(icon, size: 17, color: tokens.accentText),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w900,
            color: tokens.heading,
          ),
        ),
      ],
    );
  }
}

class _MediaLabel extends StatelessWidget {
  const _MediaLabel({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      children: [
        Icon(icon, size: 14, color: tokens.muted),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: tokens.muted,
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueKey,
  });

  final IconData icon;
  final String label;
  final String value;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: tokens.muted),
        const SizedBox(width: 8),
        SizedBox(
          width: 106,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: tokens.muted,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            key: valueKey,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.35,
              fontWeight: FontWeight.w800,
              color: tokens.heading,
            ),
          ),
        ),
      ],
    );
  }
}

class _CasePhoto extends StatelessWidget {
  const _CasePhoto({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return GestureDetector(
      onTap: () => showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          backgroundColor: Colors.black,
          insetPadding: const EdgeInsets.all(12),
          child: Stack(
            children: [
              InteractiveViewer(
                maxScale: 4,
                child: Image.network(url, fit: BoxFit.contain),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  onPressed: () => Navigator.of(dialogContext).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.network(
          url,
          width: 176,
          height: 132,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Container(
            width: 176,
            height: 132,
            color: tokens.mint,
            alignment: Alignment.center,
            child: Icon(Icons.broken_image_outlined, color: tokens.muted),
          ),
        ),
      ),
    );
  }
}

/// Inline player for the report's short clip, with the same 1.5x switch the
/// voice note offers.
class _CaseVideoPlayer extends StatefulWidget {
  const _CaseVideoPlayer({super.key, required this.url});

  final String url;

  @override
  State<_CaseVideoPlayer> createState() => _CaseVideoPlayerState();
}

class _CaseVideoPlayerState extends State<_CaseVideoPlayer> {
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _playing = false;
  double _speed = 1;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(widget.url),
      );
      _controller = controller;
      controller.addListener(_onPlayerChanged);
      await controller.initialize();
      if (!mounted) return;
      await controller.setPlaybackSpeed(_speed);
      setState(() => _ready = true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Video playback is not available on this device.');
    }
  }

  void _onPlayerChanged() {
    final controller = _controller;
    if (!mounted || controller == null) return;
    if (controller.value.isPlaying != _playing) {
      setState(() => _playing = controller.value.isPlaying);
    }
  }

  Future<void> _togglePlay() async {
    final controller = _controller;
    if (controller == null || !_ready) return;
    if (controller.value.isPlaying) {
      await controller.pause();
    } else {
      if (controller.value.position >= controller.value.duration) {
        await controller.seekTo(Duration.zero);
      }
      await controller.play();
    }
  }

  Future<void> _toggleSpeed() async {
    final controller = _controller;
    final next = _speed == 1.5 ? 1.0 : 1.5;
    setState(() => _speed = next);
    if (controller != null && _ready) {
      await controller.setPlaybackSpeed(next);
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onPlayerChanged);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final controller = _controller;

    if (_error != null) {
      return NsCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.videocam_off_rounded, size: 20, color: tokens.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _error!,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.muted,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: AspectRatio(
        aspectRatio: _ready && controller != null
            ? controller.value.aspectRatio
            : 16 / 9,
        child: Container(
          color: Colors.black,
          child: !_ready || controller == null
              ? Center(
                  child: Text(
                    'Preparing clip…',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: tokens.muted,
                    ),
                  ),
                )
              : Stack(
                  alignment: Alignment.center,
                  children: [
                    VideoPlayer(controller),
                    Positioned.fill(
                      child: GestureDetector(
                        key: const Key('case-video-play'),
                        onTap: _togglePlay,
                        child: ColoredBox(
                          color: Colors.black.withValues(
                            alpha: _playing ? 0.0 : 0.24,
                          ),
                          child: Center(
                            child: _playing
                                ? const SizedBox.shrink()
                                : Container(
                                    width: 52,
                                    height: 52,
                                    decoration: const BoxDecoration(
                                      color: Colors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.play_arrow_rounded,
                                      size: 32,
                                      color: Colors.white,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 6,
                      child: VideoProgressIndicator(
                        controller,
                        allowScrubbing: true,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        colors: VideoProgressColors(
                          playedColor: AppColors.primary,
                          bufferedColor: Colors.white24,
                          backgroundColor: Colors.white12,
                        ),
                      ),
                    ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: const Key('case-video-speed'),
                          onTap: _toggleSpeed,
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              _speed == 1.5 ? '1.5x' : '1x',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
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
}
