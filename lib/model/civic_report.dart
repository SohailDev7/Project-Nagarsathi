import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../constants/tracking_code.dart';
import 'issue_category.dart';
import 'issue_suggestion.dart';
import 'report_media.dart';
import 'report_progress.dart';

/// Issue categories a citizen can file a report under.
///
/// Each category knows the ward [desk] that owns it, so routing is a property
/// of the category instead of a client-side lookup table.
enum ReportCategory {
  pothole('pothole', 'roads', Icons.construction_rounded),
  waste('waste', 'sanitation', Icons.delete_outline_rounded),
  streetlight('streetlight', 'electricity', Icons.lightbulb_outline_rounded),
  water('water', 'water', Icons.water_drop_outlined),
  sewer('sewer', 'drainage', Icons.plumbing_rounded),
  tree('tree', 'parks', Icons.park_outlined),
  other('other', 'general', Icons.report_problem_outlined);

  const ReportCategory(this.key, this.desk, this.icon);

  /// Stable identifier written to the report document.
  final String key;

  /// Ward desk the report is routed to.
  final String desk;

  final IconData icon;

  String label(AppStrings strings) => switch (this) {
    ReportCategory.pothole => strings.categoryPothole,
    ReportCategory.waste => strings.categoryWaste,
    ReportCategory.streetlight => strings.categoryStreetlight,
    ReportCategory.water => strings.categoryWater,
    ReportCategory.sewer => strings.categorySewer,
    ReportCategory.tree => strings.categoryTree,
    ReportCategory.other => strings.reportCategoryOther,
  };

  static ReportCategory? fromKey(Object? value) {
    for (final category in values) {
      if (category.key == value) return category;
    }
    return null;
  }
}

/// Urgency / severity level used for ward officer triage (US-21).
enum ReportPriority {
  low('low', 'Low', 1),
  medium('medium', 'Medium', 2),
  high('high', 'High', 3),
  critical('critical', 'Critical', 4);

  const ReportPriority(this.key, this.label, this.rank);

  final String key;
  final String label;
  final int rank;

  static ReportPriority fromValue(Object? raw) {
    if (raw is String) {
      final normalized = raw.trim().toLowerCase();
      for (final p in values) {
        if (p.key == normalized) return p;
      }
    } else if (raw is num) {
      final r = raw.toInt();
      for (final p in values) {
        if (p.rank == r) return p;
      }
    }
    return ReportPriority.medium;
  }
}

/// A citizen's active vote on a report (US-34).
///
/// A report can carry both an upvote and a downvote count, but each citizen
/// has only one active vote. A null vote means no active vote.
enum ReportVote {
  upvote('upvote'),
  downvote('downvote');

  const ReportVote(this.wire);

  final String wire;

  static ReportVote? fromWire(Object? value) {
    if (value == 'upvote') return ReportVote.upvote;
    if (value == 'downvote') return ReportVote.downvote;
    return null;
  }
}

/// Preset quick tags citizens can attach to a report (US-23).
///
/// Tags are tailored to the selected problem category/desk via [forCategory]
/// so each "What's the problem?" answer shows relevant quick tags. Tags with
/// [flagsHighPriority] automatically promote the report to
/// [ReportPriority.high].
enum ReportQuickTag {
  // Shared / core tags (kept for backward compatibility)
  urgentHazard('urgent_hazard', 'Urgent Hazard', flagsHighPriority: true),
  blockingTraffic('blocking_traffic', 'Blocking Traffic'),
  healthRisk('health_risk', 'Health Risk'),
  nearSchool('near_school', 'Near School'),
  recurringIssue('recurring_issue', 'Recurring Issue'),

  // Roads
  vehicleFallRisk('vehicle_fall_risk', 'Vehicle / Fall Risk'),
  noWarningSign('no_warning_sign', 'No Warning Sign'),

  // Sanitation
  foulOdor('foul_odor', 'Foul Odor'),
  attractingPests('attracting_pests', 'Attracting Pests / Dogs'),
  spillingOntoRoad('spilling_onto_road', 'Spilling onto Road'),

  // Electricity & Streetlights
  liveWireSparking(
    'live_wire_sparking',
    'Live Wire / Sparking',
    flagsHighPriority: true,
  ),
  pitchDarkSafetyRisk('pitch_dark_safety_risk', 'Pitch Dark / Safety Risk'),
  entireStreetOut('entire_street_out', 'Entire Street Out'),

  // Water supply
  contaminatedMuddy('contaminated_muddy', 'Contaminated / Muddy'),
  noWaterOver24h('no_water_over_24h', 'No Water > 24h'),
  majorPipeBurst(
    'major_pipe_burst',
    'Major Pipe Burst',
    flagsHighPriority: true,
  ),
  wastingWater('wasting_water', 'Wasting Water'),

  // Drainage & Sewer
  openUncoveredManhole(
    'open_uncovered_manhole',
    'Open / Uncovered Manhole',
    flagsHighPriority: true,
  ),
  floodingRoadHomes('flooding_road_homes', 'Flooding Road / Homes'),

  // Parks & Trees
  blockingPath('blocking_path', 'Blocking Road / Path'),
  touchingPowerLines(
    'touching_power_lines',
    'Touching Power Lines',
    flagsHighPriority: true,
  ),
  unsafeForChildren('unsafe_for_children', 'Unsafe for Children'),

  // General / Other subcategories
  aggressiveBiteRisk(
    'aggressive_bite_risk',
    'Aggressive / Bite Risk',
    flagsHighPriority: true,
  ),
  injuredAnimal('injured_animal', 'Injured Animal'),
  packMultiple('pack_multiple', 'Pack / Multiple'),
  lateNightNoise('late_night_noise', 'Late Night'),
  constructionNoise('construction_noise', 'Construction'),
  loudspeaker('loudspeaker', 'Loudspeaker'),
  toxicSmoke('toxic_smoke', 'Toxic Smoke', flagsHighPriority: true),
  fireRisk('fire_risk', 'Fire Risk', flagsHighPriority: true),
  publicSafetyRisk('public_safety_risk', 'Public Safety Risk'),
  noPermit('no_permit', 'No Permit'),
  noiseDust('noise_dust', 'Noise / Dust');

  const ReportQuickTag(this.key, this.label, {this.flagsHighPriority = false});

  final String key;
  final String label;
  final bool flagsHighPriority;

  static ReportQuickTag? fromValue(Object? raw) {
    if (raw is! String) return null;
    final normalized = raw.trim().toLowerCase();
    for (final tag in values) {
      if (tag.key == normalized || tag.label.toLowerCase() == normalized) {
        return tag;
      }
    }
    return null;
  }

  /// Returns the contextual quick tags relevant to [category].
  ///
  /// When [category] is null, returns the general fallback tag set.
  static List<ReportQuickTag> forCategory(IssueCategory? category) {
    if (category == null) return _generalDefault;
    return forContext(categoryKey: category.key, desk: category.desk);
  }

  /// Returns the contextual quick tags for a [categoryKey] and/or [desk].
  static List<ReportQuickTag> forContext({String? categoryKey, String? desk}) {
    final key = categoryKey?.trim().toLowerCase();
    if (key != null) {
      switch (key) {
        case 'stray_animals':
          return const [
            urgentHazard,
            aggressiveBiteRisk,
            injuredAnimal,
            packMultiple,
            nearSchool,
          ];
        case 'noise':
          return const [
            lateNightNoise,
            constructionNoise,
            loudspeaker,
            nearSchool,
            recurringIssue,
          ];
        case 'burning_waste':
          return const [
            urgentHazard,
            toxicSmoke,
            healthRisk,
            fireRisk,
            nearSchool,
          ];
        case 'illegal_construction':
          return const [
            blockingPath,
            publicSafetyRisk,
            noPermit,
            noiseDust,
            recurringIssue,
          ];
        case 'emergency_live_wire':
          return const [
            liveWireSparking,
            urgentHazard,
            blockingTraffic,
            nearSchool,
          ];
        case 'emergency_gas_leak':
          return const [
            urgentHazard,
            fireRisk,
            healthRisk,
            publicSafetyRisk,
            nearSchool,
          ];
        case 'emergency_collapse':
          return const [
            urgentHazard,
            blockingTraffic,
            publicSafetyRisk,
            nearSchool,
          ];
      }
    }

    return switch (desk?.trim().toLowerCase()) {
      'roads' => const [
        urgentHazard,
        blockingTraffic,
        vehicleFallRisk,
        nearSchool,
        noWarningSign,
        recurringIssue,
      ],
      'sanitation' => const [
        urgentHazard,
        healthRisk,
        foulOdor,
        attractingPests,
        spillingOntoRoad,
        nearSchool,
      ],
      'electricity' => const [
        urgentHazard,
        liveWireSparking,
        pitchDarkSafetyRisk,
        entireStreetOut,
        nearSchool,
        recurringIssue,
      ],
      'water' => const [
        urgentHazard,
        healthRisk,
        contaminatedMuddy,
        noWaterOver24h,
        majorPipeBurst,
        wastingWater,
      ],
      'drainage' => const [
        urgentHazard,
        openUncoveredManhole,
        floodingRoadHomes,
        healthRisk,
        foulOdor,
        blockingTraffic,
      ],
      'parks' => const [
        urgentHazard,
        blockingPath,
        touchingPowerLines,
        unsafeForChildren,
        nearSchool,
        recurringIssue,
      ],
      _ => _generalDefault,
    };
  }

  static const List<ReportQuickTag> _generalDefault = [
    urgentHazard,
    publicSafetyRisk,
    healthRisk,
    nearSchool,
    recurringIssue,
  ];
}

/// How a report's location was established.
abstract final class ReportLocationSource {
  /// The device reported where the citizen was standing.
  static const gps = 'gps';

  /// The citizen dragged the map and dropped a pin.
  static const pin = 'pin';
}

/// Everything the wizard has collected so far.
///
/// The draft is persisted on the device after every change, so closing the app
/// (or losing the connection) mid-way never throws the filing away.
class ReportDraft {
  const ReportDraft({
    this.category,
    this.description = '',
    this.media = const [],
    this.quickTags = const [],
    this.ward,
    this.municipality,
    this.latitude,
    this.longitude,
    this.locationLabel,
    this.locationSource,
    ReportPriority? priority,
    this.aiSuggestion,
    this.isAnonymous = false,
    this.isEmergency = false,
    this.step = 0,
  }) : selectedPriority = priority;

  /// Shortest description the wizard accepts.
  static const minDescriptionLength = 15;

  /// Matches the counter on the details field.
  static const maxDescriptionLength = 500;

  /// Maximum number of preset quick tags allowed on one report (US-23).
  static const maxQuickTags = 2;

  final IssueCategory? category;
  final String description;

  /// Attachments in the order the citizen added them.
  final List<ReportMedia> media;

  /// Up to [maxQuickTags] preset quick tags chosen by the citizen.
  final List<String> quickTags;

  final int? ward;
  final String? municipality;
  final double? latitude;
  final double? longitude;

  /// Address of the spot picked on the map, when the geocoder found one.
  final String? locationLabel;

  /// [ReportLocationSource.gps] or [ReportLocationSource.pin].
  final String? locationSource;

  /// Severity the photo classifier read, or null while none is set.
  final ReportPriority? selectedPriority;

  /// The classifier's answer, so the filed report records what was suggested.
  final AiSuggestion? aiSuggestion;

  /// True when the citizen chose to post this report anonymously (US-35).
  final bool isAnonymous;

  /// True when the citizen toggled Emergency Hazard mode (US-37).
  final bool isEmergency;

  /// Step the citizen was on, so a reopened draft resumes where it stopped.
  final int step;

  List<ReportMedia> get photos =>
      media.where((item) => item.isPhoto).toList(growable: false);

  List<ReportMedia> get videos =>
      media.where((item) => item.isVideo).toList(growable: false);

  ReportMedia? get firstPhoto => photos.isEmpty ? null : photos.first;

  ReportMedia? get firstVideo => videos.isEmpty ? null : videos.first;

  /// The citizen's spoken description, when one was recorded.
  ReportMedia? get voiceNote => ReportMediaPolicy.voiceNote(media);

  int get photoCount => photos.length;

  int get videoCount => videos.length;

  bool get hasPhoto => photoCount > 0;

  bool get hasDescription => description.trim().length >= minDescriptionLength;

  bool get canSubmit => category != null && hasPhoto && hasDescription;

  bool get isEmpty =>
      category == null &&
      description.trim().isEmpty &&
      media.isEmpty &&
      quickTags.isEmpty;

  /// Priority derived from [isEmergency], [quickTags], or the selected severity.
  ReportPriority get priority {
    if (isEmergency) return ReportPriority.critical;
    return quickTags.any(
          (tag) => ReportQuickTag.fromValue(tag)?.flagsHighPriority ?? false,
        )
        ? ReportPriority.high
        : (selectedPriority ?? ReportPriority.medium);
  }

  /// First step that still needs work; 3 (the review) when everything is
  /// ready to send. Location is optional, so it never holds a draft back.
  /// Order: 0 location, 1 details, 2 category, 3 review.
  int get resumeStep {
    if (!hasPhoto || !hasDescription) return 1;
    if (category == null) return 2;
    return 3;
  }

  ReportDraft copyWith({
    IssueCategory? category,
    String? description,
    List<ReportMedia>? media,
    List<String>? quickTags,
    int? ward,
    String? municipality,
    double? latitude,
    double? longitude,
    String? locationLabel,
    String? locationSource,
    ReportPriority? priority,
    AiSuggestion? aiSuggestion,
    bool? isAnonymous,
    bool? isEmergency,
    int? step,
  }) {
    return ReportDraft(
      category: category ?? this.category,
      description: description ?? this.description,
      media: media ?? this.media,
      quickTags: quickTags ?? this.quickTags,
      ward: ward ?? this.ward,
      municipality: municipality ?? this.municipality,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      locationLabel: locationLabel ?? this.locationLabel,
      locationSource: locationSource ?? this.locationSource,
      priority: priority ?? selectedPriority,
      aiSuggestion: aiSuggestion ?? this.aiSuggestion,
      isAnonymous: isAnonymous ?? this.isAnonymous,
      isEmergency: isEmergency ?? this.isEmergency,
      step: step ?? this.step,
    );
  }

  Map<String, Object?> toJson() => {
    'category': category?.key,
    'description': description,
    'media': [for (final item in media) item.toJson()],
    'quickTags': quickTags,
    'ward': ward,
    'municipality': municipality,
    'latitude': latitude,
    'longitude': longitude,
    'locationLabel': locationLabel,
    'locationSource': locationSource,
    'priority': selectedPriority?.key,
    if (aiSuggestion != null) 'aiSuggestion': aiSuggestion!.toJson(),
    'isAnonymous': isAnonymous,
    'isEmergency': isEmergency,
    'step': step,
  };

  static ReportDraft? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final step = raw['step'];

    final media = <ReportMedia>[];
    final stored = raw['media'];
    if (stored is List) {
      for (final entry in stored) {
        final item = ReportMedia.tryFromJson(entry);
        if (item != null) media.add(item);
      }
    }
    // Drafts saved before reports could carry several attachments hold one
    // base64 photo under `photo`.
    if (media.isEmpty) {
      final legacy = ReportMedia.decodeBase64(raw['photo']);
      if (legacy != null) {
        final name = raw['photoName'];
        media.add(
          ReportMedia(
            kind: ReportMediaKind.photo,
            name: name is String ? name : 'photo.jpg',
            bytes: legacy,
          ),
        );
      }
    }

    return ReportDraft(
      category:
          raw['category'] is String && (raw['category'] as String).isNotEmpty
          ? IssueCategory.fromStoredKey(raw['category'])
          : null,
      description: raw['description'] is String
          ? raw['description'] as String
          : '',
      media: media,
      quickTags: SubmittedReport._stringList(raw['quickTags'])
          .take(maxQuickTags)
          .toList(growable: false),
      ward: raw['ward'] is num ? (raw['ward'] as num).toInt() : null,
      municipality: raw['municipality'] is String
          ? raw['municipality'] as String
          : null,
      latitude: raw['latitude'] is num
          ? (raw['latitude'] as num).toDouble()
          : null,
      longitude: raw['longitude'] is num
          ? (raw['longitude'] as num).toDouble()
          : null,
      locationLabel: raw['locationLabel'] is String
          ? raw['locationLabel'] as String
          : null,
      locationSource: raw['locationSource'] is String
          ? raw['locationSource'] as String
          : null,
      priority: raw['priority'] is String
          ? ReportPriority.fromValue(raw['priority'])
          : null,
      aiSuggestion: AiSuggestion.tryFromJson(raw['aiSuggestion']),
      isAnonymous: raw['isAnonymous'] == true,
      isEmergency: raw['isEmergency'] == true,
      step: step is num ? step.toInt() : 0,
    );
  }

  /// Decodes a base64 photo stored in an older draft or queued report.
  static Uint8List? decodePhoto(Object? value) =>
      ReportMedia.decodeBase64(value);
}

/// A report after the wizard finished with it.
///
/// [status] is `reported` once the ward office has it, or `pending` while it
/// waits in the on-device queue for a connection.
class SubmittedReport {
  const SubmittedReport({
    required this.id,
    required this.category,
    required this.description,
    required this.createdAt,
    this.photoUrls = const [],
    this.photoThumbnails = const [],
    this.videoUrl,
    this.voiceNoteUrl,
    this.voiceNoteDurationMs,
    this.voiceNoteWaveform = const [],
    this.ward,
    this.municipality,
    this.latitude,
    this.longitude,
    this.locationLabel,
    this.locationSource,
    this.status = statusReported,
    this.updatedAt,
    this.revision = 0,
    this.cancellationReason,
    this.cancelledAt,
    this.reporterId,
    this.authorName,
    this.authorUsername,
    this.authorPhotoUrl,
    this.authorAvatarColor,
    this.contactPhone,
    this.contactEmail,
    this.isAnonymous = false,
    this.identityTag,
    this.likedBy = const [],
    this.priority = ReportPriority.medium,
    this.quickTags = const [],
    this.aiSuggestion,
    int upvoteCount = 0,
    this.upvoteTimes = const [],
    this.downvotedBy = const [],
    int downvoteCount = 0,
    this.rejectionReason,
    this.rejectionNote,
    this.rejectedAt,
    this.reassignedFromWard,
    this.transferNote,
    this.assignedTeam,
    this.resolutionPhotos = const [],
    this.resolutionNote,
    this.resolvedPendingAt,
    this.resolvedAt,
    this.reopenedAt,
    this.reopenPhotos = const [],
    this.reopenExplanation,
    this.reopenCount = 0,
    this.officerResponse,
    this.officerResponsePhotos = const [],
    this.officerRespondedAt,
    this.reinspectionDate,
    this.reinspectionTime,
    this.reinspectionNote,
    this.reinspectionScheduledAt,
    this.escalationReason,
    this.escalationNote,
    this.escalatedAt,
    this.progressNotes = const [],
    this.slaHours = 48,
    this.slaExtendedUntil,
    this.slaExtensionReason,
    this.hidden = false,
    this.moderationStatus,
    this.moderationReason,
    this.moderationNote,
    this.mergedInto,
    this.mergedIntoCode,
    this.mergedAt,
    this.disputeStatus,
    this.disputeMessage,
    this.disputedAt,
    this.disputeReason,
    this.disputeRound = 0,
    this.disputeDecisionReason,
    this.appealAvailable = false,
    this.holdUntil,
    this.isEmergency = false,
  }) : _storedUpvoteCount = upvoteCount < 0 ? 0 : upvoteCount,
       _storedDownvoteCount = downvoteCount < 0 ? 0 : downvoteCount;

  static const statusReported = 'reported';
  static const statusPending = 'pending';

  /// The ward has started looking at the report; it is locked for the author.
  static const statusUnderReview = 'under_review';

  /// The ward took the report in and is working on it.
  static const statusAccepted = 'accepted';

  /// The ward refused the report; [rejectionReason] says why.
  static const statusRejected = 'rejected';

  /// The ward handed the report to a field team; also locked for the author.
  static const statusAssigned = 'assigned';

  /// The field team started the work (US-32).
  static const statusInProgress = 'in_progress';

  /// The worker finished the work and uploaded proof; the ward must approve.
  static const statusResolvedPending = 'resolved_pending';

  /// The ward approved the work and closed the report.
  static const statusResolved = 'resolved';

  /// US-41: the citizen disputed the resolution and re-opened the report. It
  /// goes back to the ward officer's priority queue.
  static const statusDisputed = 'disputed';

  /// The ward officer scheduled a field re-inspection after a dispute.
  static const statusReinspectionScheduled = 'reinspection_scheduled';

  /// The dispute was escalated to the municipality dashboard.
  static const statusEscalated = 'escalated';

  /// The author withdrew the report before a ward accepted it.
  static const statusCancelled = 'cancelled';

  /// Every status this app understands, so a value it has never seen is never
  /// mistaken for a report the author may still change.
  static const statuses = <String>{
    statusReported,
    statusPending,
    statusUnderReview,
    statusAccepted,
    statusRejected,
    statusAssigned,
    statusInProgress,
    statusResolvedPending,
    statusResolved,
    statusDisputed,
    statusReinspectionScheduled,
    statusEscalated,
    statusCancelled,
  };

  /// Statuses that still need ward work and can be resolved by an officer.
  static const activeStatuses = <String>{
    statusReported,
    statusUnderReview,
    statusAccepted,
    statusAssigned,
    statusInProgress,
    statusResolvedPending,
    statusDisputed,
    statusReinspectionScheduled,
    statusEscalated,
  };

  /// Reads the status stored on a document or a queue entry.
  static String statusFrom(Object? value) =>
      value is String && statuses.contains(value) ? value : statusReported;

  final String id;
  final IssueCategory category;
  final String description;
  final DateTime createdAt;

  /// Delivery URLs of every uploaded photo, in the order they were attached.
  final List<String> photoUrls;

  /// Feed-sized crops matching [photoUrls] one to one.
  final List<String> photoThumbnails;

  /// Delivery URL of the uploaded clip, when the report has one.
  final String? videoUrl;

  /// Delivery URL of the citizen's voice note, when the report has one.
  final String? voiceNoteUrl;

  /// Length of the voice note in milliseconds, when stored.
  final int? voiceNoteDurationMs;

  /// Normalised 0..1 amplitude samples for the waveform, when stored.
  final List<double> voiceNoteWaveform;

  final int? ward;
  final String? municipality;
  final double? latitude;
  final double? longitude;

  /// Address of the spot the citizen pinned, when one was readable.
  final String? locationLabel;

  /// [ReportLocationSource.gps] or [ReportLocationSource.pin].
  final String? locationSource;

  final String status;

  /// When the author last changed the report; null while it is untouched.
  final DateTime? updatedAt;

  /// How many times the author revised the report after filing it.
  final int revision;

  /// The author's optional note when they withdrew the report.
  final String? cancellationReason;

  /// When the author withdrew the report, when stored.
  final DateTime? cancelledAt;

  /// Firebase UID of the citizen who filed the report, when known.
  final String? reporterId;

  /// Display name of the citizen who filed the report, when stored.
  final String? authorName;

  /// `@username` of the citizen who filed the report, when stored.
  final String? authorUsername;

  /// Avatar URL of the citizen who filed the report, when stored.
  final String? authorPhotoUrl;

  /// Chosen [CitizenAvatarColor] key of the author, when stored.
  final String? authorAvatarColor;

  /// Phone number the citizen left for callbacks, when stored.
  final String? contactPhone;

  /// Email the citizen left for callbacks, when stored.
  final String? contactEmail;

  /// True when the citizen filed the report without showing their identity.
  final bool isAnonymous;

  /// Keyed pseudonym stored on an anonymous report instead of the author UID
  /// (US-35). The backend uses it to find the owner without exposing who the
  /// author is; the app uses it to recognise its own anonymous reports.
  final String? identityTag;

  /// UIDs of the citizens who liked this report.
  ///
  /// A report is liked by a handful of neighbours, so the list lives on the
  /// document: a like is one atomic `arrayUnion`/`arrayRemove`, and the count
  /// can never disagree with the list.
  final List<String> likedBy;

  /// UIDs of the citizens who currently downvote this report.
  ///
  /// Downvoters never enter [likedBy], so they never receive US-27 supporter
  /// notifications. Missing on old reports, which means an empty list.
  final List<String> downvotedBy;

  /// Preset quick tags attached to this report (US-23).
  final List<String> quickTags;

  /// What the photo classifier suggested, when the citizen scanned a photo.
  final AiSuggestion? aiSuggestion;

  int get likeCount => likedBy.length;

  bool isLikedBy(String? uid) => uid != null && likedBy.contains(uid);

  bool isUpvotedBy(String? uid) => isLikedBy(uid);

  bool isDownvotedBy(String? uid) =>
      uid != null && downvotedBy.contains(uid);

  /// The active vote for [uid], or null when they have no active vote.
  ReportVote? voteOf(String? uid) {
    if (uid == null) return null;
    if (downvotedBy.contains(uid)) return ReportVote.downvote;
    if (likedBy.contains(uid)) return ReportVote.upvote;
    return null;
  }

  /// Returns the copy with [uid] moved to [vote] (or removed for null) in the
  /// two client-side vote lists. Both legacy count offsets are preserved.
  SubmittedReport withVote(String uid, ReportVote? vote) {
    final nextLikedBy = likedBy.where((value) => value != uid).toList();
    final nextDownvotedBy = downvotedBy.where((value) => value != uid).toList();
    if (vote == ReportVote.upvote) nextLikedBy.add(uid);
    if (vote == ReportVote.downvote) nextDownvotedBy.add(uid);
    return copyWith(likedBy: nextLikedBy, downvotedBy: nextDownvotedBy);
  }

  /// Triage urgency / severity level for ward officers.
  final ReportPriority priority;

  /// True when submitted via the Emergency Hazard toggle (US-37).
  final bool isEmergency;

  /// Stored upvote count from Firestore, kept so legacy values that are larger
  /// than [likedBy] survive the transition to the unified supporters list.
  final int _storedUpvoteCount;

  /// Number of citizen upvotes supporting this report.
  ///
  /// Never lower than the number of supporters in [likedBy], and never lower
  /// than the stored count when a legacy report had anonymous votes.
  int get upvoteCount =>
      _storedUpvoteCount > likedBy.length
      ? _storedUpvoteCount
      : likedBy.length;

  /// Stored downvote count from Firestore. Kept away from upvote fields so
  /// downvotes can never reduce [upvoteCount].
  final int _storedDownvoteCount;

  /// Number of citizen downvotes on this report. Never negative, and never
  /// lower than the deduplicated [downvotedBy] list.
  int get downvoteCount =>
      _storedDownvoteCount > downvotedBy.length
      ? _storedDownvoteCount
      : downvotedBy.length;

  /// Epoch milliseconds of upvotes inside the rolling velocity window.
  final List<int> upvoteTimes;

  /// An upvote younger than this weighs 1.0 in the velocity score.
  static const upvoteFreshWindow = Duration(hours: 6);

  /// Upvotes older than this leave the rolling window and weigh 0.
  static const upvoteWindow = Duration(hours: 24);

  /// Weight of an upvote between [upvoteFreshWindow] and [upvoteWindow].
  static const upvoteHalfWeight = 0.5;

  /// Weighted upvotes at [now]. The value decays with the clock, so it can
  /// never stay stale after the last vote.
  double upvoteVelocityAt(DateTime now) {
    final nowMs = now.millisecondsSinceEpoch;
    final freshMs = upvoteFreshWindow.inMilliseconds;
    final windowMs = upvoteWindow.inMilliseconds;
    var velocity = 0.0;
    for (final value in upvoteTimes) {
      final age = nowMs - value < 0 ? 0 : nowMs - value;
      if (age < freshMs) {
        velocity += 1;
      } else if (age < windowMs) {
        velocity += upvoteHalfWeight;
      }
    }
    return velocity;
  }

  /// Rolling-window upvote velocity, evaluated at the current time.
  double get upvoteVelocity => upvoteVelocityAt(DateTime.now());

  /// Wire value of the reason the ward rejected this report, when rejected.
  final String? rejectionReason;

  /// Optional note the ward added to the rejection.
  final String? rejectionNote;

  /// When the ward rejected the report, when stored.
  final DateTime? rejectedAt;

  /// Ward the report came from when another ward moved it here.
  final int? reassignedFromWard;

  /// Note the ward wrote when it moved the report to another ward.
  final String? transferNote;

  /// Wire key of the maintenance team the report was handed to, when stored.
  final String? assignedTeam;

  /// Photo URLs the ward uploaded as proof of the finished work.
  final List<String> resolutionPhotos;

  /// Note the ward wrote when marking the report resolved.
  final String? resolutionNote;

  /// Legacy timestamp from when field work finished and waited for approval.
  final DateTime? resolvedPendingAt;

  /// When the ward closed the report as resolved.
  final DateTime? resolvedAt;

  /// When the citizen last re-opened this report (US-41).
  final DateTime? reopenedAt;

  /// Photo URLs the citizen uploaded as proof the problem remains (US-41).
  final List<String> reopenPhotos;

  /// The citizen's explanation for re-opening the report (US-41).
  final String? reopenExplanation;

  /// How many times the citizen has re-opened this report (US-41).
  final int reopenCount;

  /// Officer's written response to the citizen's dispute.
  final String? officerResponse;

  /// Photos the officer attached as resolution/evidence evidence for the dispute.
  final List<String> officerResponsePhotos;

  /// When the officer responded to the dispute.
  final DateTime? officerRespondedAt;

  /// ISO date (`yyyy-MM-dd`) picked for a re-inspection.
  final String? reinspectionDate;

  /// Local time (`HH:mm`) picked for a re-inspection.
  final String? reinspectionTime;

  /// Officer note explaining the scheduled re-inspection.
  final String? reinspectionNote;

  /// When the re-inspection was scheduled.
  final DateTime? reinspectionScheduledAt;

  /// Reason code/label chosen when escalating a dispute.
  final String? escalationReason;

  /// Officer note sent with the escalation.
  final String? escalationNote;

  /// When the dispute was escalated.
  final DateTime? escalatedAt;

  /// Public progress notes the ward posted, newest first.
  final List<ReportProgressNote> progressNotes;

  /// Standard SLA response window in hours, defaulting to 48 hours.
  final int slaHours;

  /// Extended SLA deadline when a ward officer issued an extension notice.
  final DateTime? slaExtendedUntil;

  /// Formal SLA extension notice reason written by the ward officer.
  final String? slaExtensionReason;

  /// True when moderation hides this report from public view.
  final bool hidden;

  /// `flagged`, `merged` or `restored` after moderation acted on this report.
  final String? moderationStatus;

  /// `spam`, `false` or `abusive` when an admin flagged this report.
  final String? moderationReason;

  /// Optional admin note saved with a flag or with a dispute decision.
  final String? moderationNote;

  /// Report id of the primary master report when this report was merged.
  final String? mergedInto;

  /// Short tracking code of [mergedInto], when stored.
  final String? mergedIntoCode;

  /// When this report was merged into [mergedInto].
  final DateTime? mergedAt;

  /// `pending`, `resolved` (restored) or `upheld` once a flag is disputed.
  final String? disputeStatus;

  /// Optional message the author wrote when disputing a flag.
  final String? disputeMessage;

  /// When the author disputed the flag.
  final DateTime? disputedAt;

  /// Preset reason the author picked when disputing (`not_spam`, `wrong_photo`,
  /// `already_fixed` or `other`).
  final String? disputeReason;

  /// 0 before any dispute, 1 for the first dispute, 2 for the one appeal.
  final int disputeRound;

  /// Preset reason the admin picked when restoring or upholding.
  final String? disputeDecisionReason;

  /// True when the author may still send one appeal after an upheld flag.
  final bool appealAvailable;

  /// When the 7-day hold ends and the report is auto-deleted.
  final DateTime? holdUntil;

  /// True when moderation hides this report from the public feed.
  bool get isHiddenFromPublic => hidden || isMerged;

  /// True when this report was combined into a primary master report.
  bool get isMerged => mergedInto != null && mergedInto!.trim().isNotEmpty;

  /// True when an admin flagged this report as spam, false or abusive.
  bool get isFlaggedSpam =>
      moderationStatus == 'flagged' || (hidden && !isMerged);

  /// True while the author can still dispute the flag from the warning notice.
  bool get canDisputeFlag =>
      isFlaggedSpam &&
      (disputeStatus == null ||
          disputeStatus!.trim().isEmpty ||
          disputeStatus == 'none');

  /// True when the report is hidden on a 7-day hold before auto-delete.
  bool get isOnHold => isFlaggedSpam && !isMerged && holdUntil != null;

  /// Whole days left before auto-delete, rounded up.
  int holdDaysLeft({DateTime? now}) {
    final until = holdUntil;
    if (until == null) return 0;
    final diff = until.difference(now ?? DateTime.now());
    if (diff.isNegative) return 0;
    return (diff.inMinutes / (60 * 24)).ceil();
  }

  /// True while the author can send one appeal after an upheld flag.
  bool get canAppealFlag =>
      isFlaggedSpam && disputeStatus == 'upheld' && appealAvailable;

  /// True while the author's dispute waits for an admin decision.
  bool get isDisputePending => disputeStatus == 'pending';

  /// True after an admin reviewed a dispute.
  bool get isDisputeResolved =>
      disputeStatus == 'resolved' || disputeStatus == 'upheld';

  bool get isSlaExtended =>
      slaExtendedUntil != null ||
      (slaExtensionReason != null && slaExtensionReason!.trim().isNotEmpty);

  DateTime get baseSlaDeadline =>
      createdAt.add(Duration(hours: slaHours > 0 ? slaHours : 48));

  DateTime get effectiveSlaDeadline => slaExtendedUntil ?? baseSlaDeadline;

  bool get isSlaCompleted =>
      status == statusResolved || isRejected || isCancelled;

  bool get hasWardAcknowledgement =>
      status == statusUnderReview ||
      status == statusAccepted ||
      status == statusAssigned ||
      status == statusInProgress ||
      status == statusResolvedPending ||
      status == statusResolved ||
      status == statusDisputed ||
      status == statusReinspectionScheduled ||
      status == statusEscalated ||
      status == statusRejected;

  /// First photo, kept so existing single-photo readers keep working.
  String? get photoUrl => photoUrls.isEmpty ? null : photoUrls.first;

  String? get thumbnailUrl =>
      photoThumbnails.isEmpty ? null : photoThumbnails.first;

  int get photoCount => photoUrls.length;

  bool get hasVideo => videoUrl != null && videoUrl!.trim().isNotEmpty;

  bool get hasVoiceNote =>
      voiceNoteUrl != null && voiceNoteUrl!.trim().isNotEmpty;

  /// Stored voice-note length, or zero when the report did not record one.
  Duration get voiceNoteDuration =>
      Duration(milliseconds: voiceNoteDurationMs ?? 0);

  /// The officer sees the anonymous badge instead of contact details.
  bool get isAnonymousCitizen =>
      isAnonymous || (authorName?.trim().isEmpty ?? true);

  bool get isPending => status == statusPending;

  /// The author withdrew this report, so no ward will work on it.
  bool get isCancelled => status == statusCancelled;

  /// The ward refused this report.
  bool get isRejected => status == statusRejected;

  /// True once the report has reached a terminal state that no longer needs
  /// responder attention (resolved, rejected, or cancelled).
  bool get isTerminal =>
      status == statusResolved ||
      status == statusRejected ||
      status == statusCancelled;

  /// The ward took this report in.
  bool get isAccepted => status == statusAccepted;

  /// The field team started the work.
  bool get isInProgress => status == statusInProgress;

  /// Legacy status from when field work finished and waited for approval.
  bool get isResolvedPending => status == statusResolvedPending;

  /// True once the ward closed the report as resolved.
  bool get isResolved => status == statusResolved;

  /// True when the citizen re-opened a resolved report (US-41).
  bool get isDisputed => status == statusDisputed;

  /// True while the dispute still needs the officer's first answer.
  bool get needsDisputeResponse => isDisputed && officerRespondedAt == null;

  /// True when the citizen re-opened this report and the ward has any dispute
  /// evidence or action on it (response, re-inspection or escalation).
  bool get hasDisputeHistory =>
      isDisputed ||
      status == statusReinspectionScheduled ||
      isEscalated ||
      hasReopenPhotos ||
      (reopenExplanation ?? '').trim().isNotEmpty ||
      hasOfficerResponse;

  /// True when the ward officer scheduled a re-inspection for a dispute.
  bool get isReinspectionScheduled =>
      status == statusReinspectionScheduled;

  /// When the issue was closed: the approval date, the completion date, or
  /// the last update as a fallback (US-39).
  DateTime? get resolutionDate => resolvedAt ?? resolvedPendingAt ?? updatedAt;

  /// Name of the team that fixed the issue (US-39): the assigned team, or the
  /// desk that owns the report's category when no team was stored.
  String? get resolvingDepartmentLabel =>
      MaintenanceTeam.tryFromKey(assignedTeam)?.label ??
      MaintenanceTeam.tryFromKey(category.desk)?.label;

  /// Officer's closing comment, trimmed, or null when none was written.
  String? get resolutionComment {
    final note = (resolutionNote ?? '').trim();
    return note.isEmpty ? null : note;
  }

  /// True when a dispute was escalated to the municipality dashboard.
  bool get isEscalated => status == statusEscalated;

  /// True while the report still needs ward work and may be resolved.
  bool get isActiveReport => activeStatuses.contains(status);

  /// True once the officer answered the citizen's dispute.
  bool get hasOfficerResponse =>
      (officerResponse?.trim().isNotEmpty ?? false) ||
      officerResponsePhotos.isNotEmpty ||
      officerRespondedAt != null;

  /// Officers must respond to a re-opened report within this window.
  static const disputeResponseWindow = Duration(hours: 24);

  /// The last moment the officer may answer this dispute, or null.
  DateTime? get disputeDeadline =>
      reopenedAt?.add(disputeResponseWindow);

  /// True when a dispute is still unanswered past its 24-hour window.
  bool get isDisputeOverdue => isDisputeOverdueAt(DateTime.now());

  /// [isDisputeOverdue] evaluated at [now] so tests and live UIs agree.
  bool isDisputeOverdueAt(DateTime now) {
    if (!isDisputed || officerRespondedAt != null) return false;
    final deadline = disputeDeadline;
    return deadline != null && now.isAfter(deadline);
  }

  /// The scheduled re-inspection moment, when both date and time are stored.
  DateTime? get reinspectionAt {
    final date = reinspectionDate?.trim() ?? '';
    final time = reinspectionTime?.trim() ?? '';
    if (date.isEmpty || time.isEmpty) return null;
    return DateTime.tryParse('${date}T$time');
  }

  /// True when the citizen attached a fresh photo to their dispute.
  bool get hasReopenPhotos => reopenPhotos.isNotEmpty;

  /// How long after resolution the author may re-open a report (US-41).
  ///
  /// Keep it in step with `REOPEN_WINDOW_MS` in the central worker
  /// (`workers/central-worker/src/report_edits.js`).
  static const reopenWindow = Duration(hours: 48);

  /// True when the report was already re-opened once.
  bool get wasReopened => reopenCount > 0 || reopenedAt != null;

  /// The last moment the author can re-open this resolved report, or null.
  DateTime? get reopenDeadline {
    if (!isResolved || wasReopened) return null;
    final at = resolvedAt ?? updatedAt;
    return at?.add(reopenWindow);
  }

  /// True while the resolved report is still inside its re-open window.
  ///
  /// A report can be re-opened only once. After it is resolved again, it
  /// cannot be re-opened a second time.
  bool get canReopen {
    final deadline = reopenDeadline;
    return isResolved && !wasReopened && deadline != null &&
        DateTime.now().isBefore(deadline);
  }

  /// True when the ward uploaded at least one photo of the finished work.
  bool get hasResolutionPhotos => resolutionPhotos.isNotEmpty;

  /// True once the author has revised the report at least once.
  bool get wasEdited => revision > 0;

  /// Edit and withdraw are offered only while the ward has not accepted the
  /// report. Under review, assigned and resolved are read-only.
  bool get canEditOrWithdraw => status == statusReported;

  /// How long a withdrawn report stays restorable from My reports.
  static const restoreWindow = Duration(days: 10);

  /// The last moment a withdrawn report can be put back on the feed.
  DateTime? get restorableUntil => cancelledAt?.add(restoreWindow);

  /// True while a withdrawn report can still be restored from My reports.
  bool get canRestore {
    final until = restorableUntil;
    return isCancelled && until != null && DateTime.now().isBefore(until);
  }

  /// Whole days left in the restore window, rounded up.
  int get restoreDaysLeft {
    final until = restorableUntil;
    if (until == null) return 0;
    final left = until.difference(DateTime.now());
    if (left.isNegative) return 0;
    final days = (left.inHours / Duration.hoursPerDay).ceil();
    return days > restoreWindow.inDays ? restoreWindow.inDays : days;
  }

  /// The author withdrew the report and its restore window has closed.
  bool get isRestoreExpired => isCancelled && !canRestore;

  bool get hasLocation => latitude != null && longitude != null;

  /// Short code shown after filing, so the citizen never has to read out the
  /// full document id over the phone.
  String get trackingCode => ReportTrackingCode.fromId(id);

  /// Compact "27.71720, 85.32400" label for lists and cards.
  String get coordinates => hasLocation
      ? '${latitude!.toStringAsFixed(5)}, ${longitude!.toStringAsFixed(5)}'
      : '';

  SubmittedReport copyWith({
    IssueCategory? category,
    String? description,
    List<String>? photoUrls,
    List<String>? photoThumbnails,
    String? videoUrl,
    String? voiceNoteUrl,
    int? voiceNoteDurationMs,
    List<double>? voiceNoteWaveform,
    String? status,
    DateTime? updatedAt,
    int? revision,
    String? cancellationReason,
    bool clearCancellationReason = false,
    DateTime? cancelledAt,
    bool clearCancelledAt = false,
    String? reporterId,
    String? authorName,
    String? authorUsername,
    String? authorPhotoUrl,
    String? authorAvatarColor,
    String? contactPhone,
    String? contactEmail,
    bool? isAnonymous,
    String? identityTag,
    List<String>? likedBy,
    ReportPriority? priority,
    List<String>? quickTags,
    AiSuggestion? aiSuggestion,
    int? upvoteCount,
    List<int>? upvoteTimes,
    List<String>? downvotedBy,
    int? downvoteCount,
    int? ward,
    String? rejectionReason,
    String? rejectionNote,
    DateTime? rejectedAt,
    int? reassignedFromWard,
    String? transferNote,
    String? assignedTeam,
    List<String>? resolutionPhotos,
    String? resolutionNote,
    DateTime? resolvedPendingAt,
    DateTime? resolvedAt,
    DateTime? reopenedAt,
    List<String>? reopenPhotos,
    String? reopenExplanation,
    int? reopenCount,
    String? officerResponse,
    List<String>? officerResponsePhotos,
    DateTime? officerRespondedAt,
    String? reinspectionDate,
    String? reinspectionTime,
    String? reinspectionNote,
    DateTime? reinspectionScheduledAt,
    String? escalationReason,
    String? escalationNote,
    DateTime? escalatedAt,
    List<ReportProgressNote>? progressNotes,
    int? slaHours,
    DateTime? slaExtendedUntil,
    String? slaExtensionReason,
    bool? isEmergency,
    bool clearRejection = false,
    bool? hidden,
    String? moderationStatus,
    String? moderationReason,
    String? moderationNote,
    String? mergedInto,
    String? mergedIntoCode,
    DateTime? mergedAt,
    String? disputeStatus,
    String? disputeMessage,
    DateTime? disputedAt,
  }) {
    final nextLikedBy = likedBy ?? this.likedBy;
    final legacyExtra = _storedUpvoteCount > this.likedBy.length
        ? _storedUpvoteCount - this.likedBy.length
        : 0;
    final nextUpvoteCount =
        upvoteCount ?? (nextLikedBy.length + legacyExtra);
    final nextDownvotedBy = downvotedBy ?? this.downvotedBy;
    final legacyDownExtra = _storedDownvoteCount > this.downvotedBy.length
        ? _storedDownvoteCount - this.downvotedBy.length
        : 0;
    final nextDownvoteCount =
        downvoteCount ?? (nextDownvotedBy.length + legacyDownExtra);
    return SubmittedReport(
      id: id,
      category: category ?? this.category,
      description: description ?? this.description,
      createdAt: createdAt,
      photoUrls: photoUrls ?? this.photoUrls,
      photoThumbnails: photoThumbnails ?? this.photoThumbnails,
      videoUrl: videoUrl ?? this.videoUrl,
      voiceNoteUrl: voiceNoteUrl ?? this.voiceNoteUrl,
      voiceNoteDurationMs: voiceNoteDurationMs ?? this.voiceNoteDurationMs,
      voiceNoteWaveform: voiceNoteWaveform ?? this.voiceNoteWaveform,
      ward: ward ?? this.ward,
      municipality: municipality,
      latitude: latitude,
      longitude: longitude,
      locationLabel: locationLabel,
      locationSource: locationSource,
      status: status ?? this.status,
      updatedAt: updatedAt ?? this.updatedAt,
      revision: revision ?? this.revision,
      cancellationReason: clearCancellationReason
          ? null
          : (cancellationReason ?? this.cancellationReason),
      cancelledAt: clearCancelledAt ? null : (cancelledAt ?? this.cancelledAt),
      reporterId: reporterId ?? this.reporterId,
      authorName: authorName ?? this.authorName,
      authorUsername: authorUsername ?? this.authorUsername,
      authorPhotoUrl: authorPhotoUrl ?? this.authorPhotoUrl,
      authorAvatarColor: authorAvatarColor ?? this.authorAvatarColor,
      contactPhone: contactPhone ?? this.contactPhone,
      contactEmail: contactEmail ?? this.contactEmail,
      isAnonymous: isAnonymous ?? this.isAnonymous,
      identityTag: identityTag ?? this.identityTag,
      likedBy: nextLikedBy,
      priority: priority ?? this.priority,
      quickTags: quickTags ?? this.quickTags,
      aiSuggestion: aiSuggestion ?? this.aiSuggestion,
      upvoteCount: nextUpvoteCount,
      upvoteTimes: upvoteTimes ?? this.upvoteTimes,
      downvotedBy: nextDownvotedBy,
      downvoteCount: nextDownvoteCount,
      rejectionReason: clearRejection
          ? null
          : (rejectionReason ?? this.rejectionReason),
      rejectionNote: clearRejection
          ? null
          : (rejectionNote ?? this.rejectionNote),
      rejectedAt: clearRejection ? null : (rejectedAt ?? this.rejectedAt),
      reassignedFromWard: reassignedFromWard ?? this.reassignedFromWard,
      transferNote: transferNote ?? this.transferNote,
      assignedTeam: assignedTeam ?? this.assignedTeam,
      resolutionPhotos: resolutionPhotos ?? this.resolutionPhotos,
      resolutionNote: resolutionNote ?? this.resolutionNote,
      resolvedPendingAt: resolvedPendingAt ?? this.resolvedPendingAt,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      reopenedAt: reopenedAt ?? this.reopenedAt,
      reopenPhotos: reopenPhotos ?? this.reopenPhotos,
      reopenExplanation: reopenExplanation ?? this.reopenExplanation,
      reopenCount: reopenCount ?? this.reopenCount,
      officerResponse: officerResponse ?? this.officerResponse,
      officerResponsePhotos:
          officerResponsePhotos ?? this.officerResponsePhotos,
      officerRespondedAt: officerRespondedAt ?? this.officerRespondedAt,
      reinspectionDate: reinspectionDate ?? this.reinspectionDate,
      reinspectionTime: reinspectionTime ?? this.reinspectionTime,
      reinspectionNote: reinspectionNote ?? this.reinspectionNote,
      reinspectionScheduledAt:
          reinspectionScheduledAt ?? this.reinspectionScheduledAt,
      escalationReason: escalationReason ?? this.escalationReason,
      escalationNote: escalationNote ?? this.escalationNote,
      escalatedAt: escalatedAt ?? this.escalatedAt,
      progressNotes: progressNotes ?? this.progressNotes,
      slaHours: slaHours ?? this.slaHours,
      slaExtendedUntil: slaExtendedUntil ?? this.slaExtendedUntil,
      slaExtensionReason: slaExtensionReason ?? this.slaExtensionReason,
      hidden: hidden ?? this.hidden,
      moderationStatus: moderationStatus ?? this.moderationStatus,
      moderationReason: moderationReason ?? this.moderationReason,
      moderationNote: moderationNote ?? this.moderationNote,
      mergedInto: mergedInto ?? this.mergedInto,
      mergedIntoCode: mergedIntoCode ?? this.mergedIntoCode,
      mergedAt: mergedAt ?? this.mergedAt,
      disputeStatus: disputeStatus ?? this.disputeStatus,
      disputeMessage: disputeMessage ?? this.disputeMessage,
      disputedAt: disputedAt ?? this.disputedAt,
      isEmergency: isEmergency ?? this.isEmergency,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    // Two-level catalogue: the report stores its parent group in `category`
    // and the picked subcategory in `subcategory`.
    'category': category.desk,
    'subcategory': category.key,
    'description': description,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'photoUrl': photoUrl,
    'thumbnailUrl': thumbnailUrl,
    'photoUrls': photoUrls,
    'photoThumbnails': photoThumbnails,
    'videoUrl': videoUrl,
    'voiceNoteUrl': voiceNoteUrl,
    'voiceNoteDurationMs': voiceNoteDurationMs,
    'voiceNoteWaveform': voiceNoteWaveform,
    'ward': ward,
    'municipality': municipality,
    'latitude': latitude,
    'longitude': longitude,
    'locationLabel': locationLabel,
    'locationSource': locationSource,
    'status': status,
    'updatedAt': updatedAt?.toUtc().toIso8601String(),
    'revision': revision,
    'cancellationReason': cancellationReason,
    'cancelledAt': cancelledAt?.toUtc().toIso8601String(),
    'reporterId': reporterId,
    'authorName': authorName,
    'authorUsername': authorUsername,
    'authorPhotoUrl': authorPhotoUrl,
    'authorAvatarColor': authorAvatarColor,
    'contactPhone': contactPhone,
    'contactEmail': contactEmail,
    'isAnonymous': isAnonymous,
    if (identityTag != null) 'identityTag': identityTag,
    'likedBy': likedBy,
    'priority': priority.key,
    'quickTags': quickTags,
    if (aiSuggestion != null) 'aiSuggestion': aiSuggestion!.toJson(),
    'upvoteCount': upvoteCount,
    'upvoteTimes': upvoteTimes,
    'downvotedBy': downvotedBy,
    'downvoteCount': downvoteCount,
    if (rejectionReason != null) 'rejectionReason': rejectionReason,
    if (rejectionNote != null) 'rejectionNote': rejectionNote,
    if (rejectedAt != null) 'rejectedAt': rejectedAt!.toUtc().toIso8601String(),
    if (reassignedFromWard != null) 'reassignedFromWard': reassignedFromWard,
    if (transferNote != null) 'transferNote': transferNote,
    if (assignedTeam != null) 'assignedTeam': assignedTeam,
    if (resolutionPhotos.isNotEmpty) 'resolutionPhotos': resolutionPhotos,
    if (resolutionNote != null) 'resolutionNote': resolutionNote,
    if (resolvedPendingAt != null)
      'resolvedPendingAt': resolvedPendingAt!.toUtc().toIso8601String(),
    if (resolvedAt != null) 'resolvedAt': resolvedAt!.toUtc().toIso8601String(),
    if (reopenedAt != null)
      'reopenedAt': reopenedAt!.toUtc().toIso8601String(),
    if (reopenPhotos.isNotEmpty) 'reopenPhotos': reopenPhotos,
    if (reopenExplanation != null) 'reopenExplanation': reopenExplanation,
    if (reopenCount > 0) 'reopenCount': reopenCount,
    if (officerResponse != null) 'officerResponse': officerResponse,
    if (officerResponsePhotos.isNotEmpty)
      'officerResponsePhotos': officerResponsePhotos,
    if (officerRespondedAt != null)
      'officerRespondedAt': officerRespondedAt!.toUtc().toIso8601String(),
    if (reinspectionDate != null) 'reinspectionDate': reinspectionDate,
    if (reinspectionTime != null) 'reinspectionTime': reinspectionTime,
    if (reinspectionNote != null) 'reinspectionNote': reinspectionNote,
    if (reinspectionScheduledAt != null)
      'reinspectionScheduledAt': reinspectionScheduledAt!
          .toUtc()
          .toIso8601String(),
    if (escalationReason != null) 'escalationReason': escalationReason,
    if (escalationNote != null) 'escalationNote': escalationNote,
    if (escalatedAt != null)
      'escalatedAt': escalatedAt!.toUtc().toIso8601String(),
    if (progressNotes.isNotEmpty)
      'progressNotes': [for (final note in progressNotes) note.toMap()],
    'slaHours': slaHours,
    if (slaExtendedUntil != null)
      'slaExtendedUntil': slaExtendedUntil!.toUtc().toIso8601String(),
    if (slaExtensionReason != null) 'slaExtensionReason': slaExtensionReason,
    if (hidden) 'hidden': hidden,
    if (moderationStatus != null) 'moderationStatus': moderationStatus,
    if (moderationReason != null) 'moderationReason': moderationReason,
    if (moderationNote != null) 'moderationNote': moderationNote,
    if (mergedInto != null) 'mergedInto': mergedInto,
    if (mergedIntoCode != null) 'mergedIntoCode': mergedIntoCode,
    if (mergedAt != null) 'mergedAt': mergedAt!.toUtc().toIso8601String(),
    if (disputeStatus != null) 'disputeStatus': disputeStatus,
    if (disputeMessage != null) 'disputeMessage': disputeMessage,
    if (disputedAt != null) 'disputedAt': disputedAt!.toUtc().toIso8601String(),
    if (isEmergency) 'isEmergency': true,
  };

  static SubmittedReport? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    // Newer reports name their subcategory in its own field. Older ones kept
    // the subcategory (or the pre-split category) in `category`.
    final storedSubcategory = raw['subcategory'];
    final category = IssueCategory.fromStoredKey(
      storedSubcategory is String && storedSubcategory.trim().isNotEmpty
          ? storedSubcategory
          : raw['category'],
    );
    final id = raw['id'];
    if (id is! String || id.isEmpty) return null;
    final createdAt = DateTime.tryParse('${raw['createdAt']}');
    final updatedAt = DateTime.tryParse('${raw['updatedAt']}');
    final revision = raw['revision'];

    final photoUrls = _stringList(raw['photoUrls']);
    if (photoUrls.isEmpty && raw['photoUrl'] is String) {
      photoUrls.add((raw['photoUrl'] as String));
    }
    final thumbnails = _stringList(raw['photoThumbnails']);
    if (thumbnails.isEmpty && raw['thumbnailUrl'] is String) {
      thumbnails.add(raw['thumbnailUrl'] as String);
    }

    return SubmittedReport(
      id: id,
      category: category,
      description: raw['description'] is String
          ? raw['description'] as String
          : '',
      createdAt: createdAt ?? DateTime.now(),
      photoUrls: photoUrls,
      photoThumbnails: thumbnails,
      videoUrl:
          raw['videoUrl'] is String && (raw['videoUrl'] as String).isNotEmpty
          ? raw['videoUrl'] as String
          : null,
      voiceNoteUrl:
          raw['voiceNoteUrl'] is String &&
              (raw['voiceNoteUrl'] as String).isNotEmpty
          ? raw['voiceNoteUrl'] as String
          : null,
      voiceNoteDurationMs: raw['voiceNoteDurationMs'] is num
          ? (raw['voiceNoteDurationMs'] as num).toInt()
          : null,
      voiceNoteWaveform: _doubleList(raw['voiceNoteWaveform']),
      ward: raw['ward'] is num ? (raw['ward'] as num).toInt() : null,
      municipality: raw['municipality'] is String
          ? raw['municipality'] as String
          : null,
      latitude: raw['latitude'] is num
          ? (raw['latitude'] as num).toDouble()
          : null,
      longitude: raw['longitude'] is num
          ? (raw['longitude'] as num).toDouble()
          : null,
      locationLabel: raw['locationLabel'] is String
          ? raw['locationLabel'] as String
          : null,
      locationSource: raw['locationSource'] is String
          ? raw['locationSource'] as String
          : null,
      status: statusFrom(raw['status']),
      updatedAt: updatedAt,
      revision: revision is num ? revision.toInt() : 0,
      cancellationReason: raw['cancellationReason'] is String
          ? raw['cancellationReason'] as String
          : null,
      cancelledAt: DateTime.tryParse('${raw['cancelledAt']}'),
      reporterId: raw['reporterId'] is String
          ? raw['reporterId'] as String
          : null,
      authorName: raw['authorName'] is String
          ? raw['authorName'] as String
          : null,
      authorUsername: raw['authorUsername'] is String
          ? raw['authorUsername'] as String
          : null,
      authorPhotoUrl: raw['authorPhotoUrl'] is String
          ? raw['authorPhotoUrl'] as String
          : null,
      authorAvatarColor: raw['authorAvatarColor'] is String
          ? raw['authorAvatarColor'] as String
          : null,
      contactPhone: switch (raw['contactPhone'] ?? raw['phone']) {
        final String value when value.trim().isNotEmpty => value.trim(),
        _ => null,
      },
      contactEmail: switch (raw['contactEmail'] ?? raw['email']) {
        final String value when value.trim().isNotEmpty => value.trim(),
        _ => null,
      },
      isAnonymous: raw['isAnonymous'] == true || raw['anonymous'] == true,
      identityTag: raw['identityTag'] is String
          ? raw['identityTag'] as String
          : null,
      isEmergency: raw['isEmergency'] == true,
      likedBy: _uniqueStringList(raw['likedBy']),
      priority: ReportPriority.fromValue(raw['priority'] ?? raw['severity']),
      quickTags: _stringList(raw['quickTags']),
      aiSuggestion: AiSuggestion.tryFromJson(raw['aiSuggestion']),
      upvoteCount: raw['upvoteCount'] is num
          ? (raw['upvoteCount'] as num).toInt()
          : raw['upvotes'] is num
          ? (raw['upvotes'] as num).toInt()
          : _uniqueStringList(raw['likedBy']).length,
      upvoteTimes: _intList(raw['upvoteTimes']),
      downvotedBy: _uniqueStringList(raw['downvotedBy']),
      downvoteCount: raw['downvoteCount'] is num
          ? (raw['downvoteCount'] as num).toInt()
          : _uniqueStringList(raw['downvotedBy']).length,
      rejectionReason:
          raw['rejectionReason'] is String &&
              (raw['rejectionReason'] as String).trim().isNotEmpty
          ? (raw['rejectionReason'] as String).trim()
          : null,
      rejectionNote:
          raw['rejectionNote'] is String &&
              (raw['rejectionNote'] as String).trim().isNotEmpty
          ? (raw['rejectionNote'] as String).trim()
          : null,
      rejectedAt: DateTime.tryParse('${raw['rejectedAt']}'),
      reassignedFromWard: raw['reassignedFromWard'] is num
          ? (raw['reassignedFromWard'] as num).toInt()
          : null,
      transferNote:
          raw['transferNote'] is String &&
              (raw['transferNote'] as String).trim().isNotEmpty
          ? (raw['transferNote'] as String).trim()
          : null,
      assignedTeam:
          raw['assignedTeam'] is String &&
              (raw['assignedTeam'] as String).trim().isNotEmpty
          ? (raw['assignedTeam'] as String).trim()
          : null,
      resolutionPhotos: _stringList(raw['resolutionPhotos']),
      resolutionNote:
          raw['resolutionNote'] is String &&
              (raw['resolutionNote'] as String).trim().isNotEmpty
          ? (raw['resolutionNote'] as String).trim()
          : null,
      resolvedPendingAt: DateTime.tryParse('${raw['resolvedPendingAt']}'),
      resolvedAt: DateTime.tryParse('${raw['resolvedAt']}'),
      reopenedAt: DateTime.tryParse('${raw['reopenedAt']}'),
      reopenPhotos: _stringList(raw['reopenPhotos']),
      reopenExplanation:
          raw['reopenExplanation'] is String &&
              (raw['reopenExplanation'] as String).trim().isNotEmpty
          ? (raw['reopenExplanation'] as String).trim()
          : null,
      reopenCount: raw['reopenCount'] is num
          ? (raw['reopenCount'] as num).toInt()
          : 0,
      officerResponse: _trimmedOrNull(raw['officerResponse']),
      officerResponsePhotos: _stringList(raw['officerResponsePhotos']),
      officerRespondedAt: DateTime.tryParse('${raw['officerRespondedAt']}'),
      reinspectionDate: _trimmedOrNull(raw['reinspectionDate']),
      reinspectionTime: _trimmedOrNull(raw['reinspectionTime']),
      reinspectionNote: _trimmedOrNull(raw['reinspectionNote']),
      reinspectionScheduledAt: DateTime.tryParse(
        '${raw['reinspectionScheduledAt']}',
      ),
      escalationReason: _trimmedOrNull(raw['escalationReason']),
      escalationNote: _trimmedOrNull(raw['escalationNote']),
      escalatedAt: DateTime.tryParse('${raw['escalatedAt']}'),
      progressNotes: ReportProgressNote.listFrom(raw['progressNotes']),
      slaHours: raw['slaHours'] is num && (raw['slaHours'] as num).toInt() > 0
          ? (raw['slaHours'] as num).toInt()
          : 48,
      slaExtendedUntil: DateTime.tryParse('${raw['slaExtendedUntil']}'),
      slaExtensionReason:
          raw['slaExtensionReason'] is String &&
              (raw['slaExtensionReason'] as String).trim().isNotEmpty
          ? (raw['slaExtensionReason'] as String).trim()
          : null,
      hidden: raw['hidden'] == true,
      moderationStatus:
          raw['moderationStatus'] is String &&
              (raw['moderationStatus'] as String).trim().isNotEmpty
          ? (raw['moderationStatus'] as String).trim()
          : null,
      moderationReason:
          raw['moderationReason'] is String &&
              (raw['moderationReason'] as String).trim().isNotEmpty
          ? (raw['moderationReason'] as String).trim()
          : null,
      moderationNote:
          raw['moderationNote'] is String &&
              (raw['moderationNote'] as String).trim().isNotEmpty
          ? (raw['moderationNote'] as String).trim()
          : null,
      mergedInto:
          raw['mergedInto'] is String &&
              (raw['mergedInto'] as String).trim().isNotEmpty
          ? (raw['mergedInto'] as String).trim()
          : null,
      mergedIntoCode:
          raw['mergedIntoCode'] is String &&
              (raw['mergedIntoCode'] as String).trim().isNotEmpty
          ? (raw['mergedIntoCode'] as String).trim()
          : null,
      mergedAt: DateTime.tryParse('${raw['mergedAt']}'),
      disputeStatus:
          raw['disputeStatus'] is String &&
              (raw['disputeStatus'] as String).trim().isNotEmpty
          ? (raw['disputeStatus'] as String).trim()
          : null,
      disputeMessage:
          raw['disputeMessage'] is String &&
              (raw['disputeMessage'] as String).trim().isNotEmpty
          ? (raw['disputeMessage'] as String).trim()
          : null,
      disputedAt: DateTime.tryParse('${raw['disputedAt']}'),
    );
  }

  static String? _trimmedOrNull(Object? raw) {
    if (raw is! String) return null;
    final text = raw.trim();
    return text.isEmpty ? null : text;
  }

  static List<String> _stringList(Object? raw) => [
    if (raw is List)
      for (final value in raw)
        if (value is String && value.isNotEmpty) value,
  ];

  /// Supporters are unique, so a duplicate in a legacy document can never
  /// inflate the upvote count or cause a second notification.
  static List<String> _uniqueStringList(Object? raw) {
    final seen = <String>{};
    return [
      if (raw is List)
        for (final value in raw)
          if (value is String && value.isNotEmpty && seen.add(value)) value,
    ];
  }

  static List<int> _intList(Object? raw) => [
    if (raw is List)
      for (final value in raw)
        if (value is num && value.isFinite) value.toInt(),
  ];

  static List<double> _doubleList(Object? raw) => [
    if (raw is List)
      for (final value in raw)
        if (value is num) (value.toDouble()).clamp(0.0, 1.0).toDouble(),
  ];
}
