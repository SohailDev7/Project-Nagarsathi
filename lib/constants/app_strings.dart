import 'package:flutter/widgets.dart';

import 'app_locale.dart';

/// Provides type-safe access to all user-facing strings in the app.
abstract class AppStrings {
  const AppStrings();

  static AppStrings of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppStringsScope>();
    return scope?.strings ?? EnglishStrings.instance;
  }

  static AppStrings forLocale(AppLocale locale) {
    return locale.isNepali ? NepaliStrings.instance : EnglishStrings.instance;
  }

  // ── Common ────────────────────────────────────────────────────────────────
  String get appName;
  String get cancel;
  String get reportCancelTitle;
  String get reportCancelMessage;
  String get reportKeepEditing;
  String get reportDiscard;
  String get confirm;
  String get save;
  String get retry;
  String get back;
  String get close;
  String get continueText;
  String get updateNow;
  String get comingSoon;
  String get orText;
  String get optional;
  String get success;

  /// ISO 639-1 code of this string set ('en' or 'ne').
  String get languageCode;

  // ── Ward zones & categories (super admin) ────────────────────────────────
  String get wardZoneManagement;
  String get wardZoneManagementDesc;

  // ── Citizen account deletion (super admin) ──────────────────────────────
  String get deleteCitizenAccount;
  String get deleteCitizenAccountDesc;
  String get deleteCitizenAccountWarning;
  String get deleteCitizenAccountHint;
  String get deleteCitizenConfirm;
  String get deleteCitizenDone;
  String get deleteCitizenFailed;

  // ── Feed post deletion (super admin) ────────────────────────────────────
  String get deleteFeedPost;
  String get deleteFeedPostDesc;
  String get deleteFeedPostWarning;
  String get deleteFeedPostHint;
  String get deleteFeedPostConfirm;
  String get deleteFeedPostDone;
  String get deleteFeedPostFailed;

  String get wardZonesTitle;
  String get wardZonesSubtitle;
  String get wardZoneUpload;
  String get wardZoneClear;
  String get wardZoneClearConfirm;
  String get wardZoneActivate;
  String get wardZoneNone;
  String get wardZoneIssues;
  String get wardZoneReady;
  String get wardZoneMapTitle;
  String get wardZoneListTitle;
  String get wardZoneValidationFailed;
  String get wardZoneFileError;
  String get wardZoneCleared;
  String wardZoneReadyBody(int count);
  String wardZoneActiveSummary(int version, int count);
  String wardZoneActivated(int version);
  String wardZoneArea(String area);
  String wardZonePoints(int points);
  String get wardZoneAllWards;
  String get wardZoneFitAll;
  String get wardZoneFullscreen;
  String get wardZoneInspectHint;
  String get wardZoneInspecting;
  String wardZoneRings(int count);
  String get categoryManagement;
  String get categoryManagementDesc;
  String get categoryManagementTitle;
  String get categoryManagementSubtitle;
  String get categoryAdd;
  String get categoryRename;
  String get categoryNameEn;
  String get categoryNameNe;
  String get categoryDesk;
  String get categoryIcon;
  String get categoryInactive;
  String get categoryBuiltIn;
  String get categoryReset;
  String get categoryResetConfirm;
  String get categorySaved;
  String get categorySaveFailed;
  String get categoryNoItems;
  String get categorySubcategories;
  String get categoryAddSubcategory;
  String get categoryRenameSubcategory;
  String get categoryNoSubcategories;
  String get categoryGroupOff;

  // ── Auth ──────────────────────────────────────────────────────────────────
  String get signIn;
  String get signUp;
  String get forgotPassword;
  String get createAccount;
  String get welcomeBack;
  String get emailOrPhone;
  String get email;
  String get phone;
  String get fullName;
  String get password;
  String get confirmPassword;
  String get enterCode;
  String get sendCode;
  String get resendCode;
  String get rememberMe;
  String get continueWithGoogle;
  String get continueWithFacebook;
  String get dontHaveAccount;
  String get alreadyHaveAccount;
  String get staffPortal;
  String get citizenPortal;
  String get staffWorkspace;
  String get staffBadge;
  String get tryAnotherWay;
  String get usePassword;
  String get termsDisclaimer;
  String get resetPasswordTitle;
  String get sendResetLink;
  String get newToNagarSathi;
  String get areYouStaff;
  String get changeIdentifier;
  String get verifyAndSignIn;
  String get emailOrPhoneHint;
  String get passwordHint;
  String get otpHint;
  String get noAccountFoundBanner;
  String get phoneOtpSoon;
  String get verificationCode;
  String get passwordMethodSubtitle;
  String get googleSignInSubtitle;
  String get facebookSignInSubtitle;
  String get emailSignInLink;
  String get emailSignInLinkSubtitle;
  String get emailSignInLinkFailure;
  String emailSignInLinkSent(String email);
  String get emailSignInLinkEnterEmail;
  String get credentialHelp;
  String get orContinueWith;
  String get firebaseNoResponse;
  String get signInFailure;
  String get sendCodeFailure;
  String get facebookSignInFailure;
  String get switchToLightMode;
  String get switchToDarkMode;
  String continueAs(String name);
  String chooseSignInMethodFor(String identifier);
  String verificationCodeSent(String email);
  String passwordResetLinkSent(String email);
  String passwordResetSentCheckInbox(String email);
  String get emailLinkAction;
  String get editEmail;
  String resendIn(int seconds);
  String stepOfTotal(int step, int total);
  String otpSentNotice(String email);
  String get pwdRuleLength;
  String get pwdRuleNumber;
  String get pwdRuleSymbolOrUpper;
  String get pwdStrengthWeak;
  String get pwdStrengthFair;
  String get pwdStrengthGood;
  String get pwdStrengthStrong;
  String get signUpPhoneHelper;
  String get acceptTermsNotice;
  String get agreeToTermsPrefix;
  String get termsOfServiceLabel;
  String get andLabel;
  String get privacyPolicyLabel;

  // ── Post sign-up profile setup ────────────────────────────────────────────
  String get profileSetupTitle;
  String get profileSetupSubtitle;
  String get username;
  String get usernameHint;
  String get usernameHelper;
  String get profileSetupSave;
  String get profileSetupSignOut;
  String get rememberMeHelper;
  String get errUsername;
  String get errUsernameLength;
  String get errUsernameFormat;
  String get usernameTaken;

  // ── Citizen profile & edit profile ────────────────────────────────────────
  String get editProfile;
  String get shareProfile;
  String get avatarColor;
  String get verifyEmailTitle;
  String get verifyEmailBody;
  String get verifyEmailAction;
  String get verifyEmailDone;
  String get profileReports;
  String get profileWard;
  String get profileSince;
  String get profileActivity;
  String get profileActivityEmptyTitle;
  String get profileActivityEmptyBody;
  String get myReports;
  String get myReportsFilterAll;
  String get myReportsFilterActive;
  String get myReportsFilterResolved;
  String get myReportsFilterClosed;
  String get myReportsSort;
  String get myReportsSortNewest;
  String get myReportsSortOldest;
  String get myReportsSortUpdated;
  String get myReportsEmpty;
  String profileCitizenSince(String year);
  String get profileEditTitle;
  String get profileSaved;
  String get profileLinkCopied;
  String usernameLocked(String days);
  String get usernameChangeReady;
  String get chooseWardTitle;
  String get chooseWardSubtitle;
  String get saveWard;

  // ── Mascot Speeches & Guidance ────────────────────────────────────────────
  String get mascotDefaultLogin;
  String get mascotDefaultSignUp;
  String get mascotPasswordPrompt;
  String get mascotForgotPrompt;
  String get mascotForgotSent;
  String get mascotForgotFocused;
  String get mascotStepYourDetails;
  String get mascotStepSecure;
  String get mascotStepVerify;
  String get mascotAllSet;
  String get mascotTryAgain;
  String get mascotGoogleLoading;
  String get mascotCreatingAccount;
  String get mascotLoginReady;
  String get mascotEmailSpotted;
  String get mascotPhoneSpotted;
  String get mascotTypeEither;
  String get mascotCheckingAccount;
  String get mascotVerifyingCode;
  String get mascotCheckingDetails;
  String get mascotEnterPassword;
  String get mascotPasswordPrivate;
  String get mascotAccountNotFound;
  String get mascotOpeningGoogle;
  String get mascotOpeningFacebook;
  String get mascotOpeningCity;

  // ── Home Screen ───────────────────────────────────────────────────────────
  String greeting(String name);
  String get goodMorning;
  String get goodAfternoon;
  String get goodEvening;
  String get setYourLocation;
  String get locating;
  String get reportHeroTitle;
  String get reportHeroSubtitle;
  String get reportNow;
  String get reportInOneTap;
  String get aroundYou;
  String get aroundWardTitle;
  String get aroundWardEmpty;
  String get aroundWardNoWard;
  String get aroundWardSubtitle;
  String get seeAll;
  String get noReportsYet;
  String get yourWard;
  String get wardReports;
  String get yourWardMunicipality;
  String get yourWardInfo;
  String get yourMunicipalityInfo;
  String get wardProfile;
  String get municipalityProfile;
  String get services;
  String get wardInfoSubtitle;
  String get municipalityInfoSubtitle;
  String get officialInfoLoadFailed;
  String get officialInfoSaved;
  String get officialInfoSaveFailed;
  String get officialInfoEditor;
  String get officialInfoEditorDesc;
  String wardTitle(int number);
  String wardCountLabel(int count);
  String get wardOffice;
  String get wardChairperson;
  String get party;
  String get wardCommittee;
  String get wardCommitteeMembers;
  String get officeAddress;
  String get officePhone;
  String get officeEmail;
  String get officeHours;
  String get officeWebsite;
  String get population;
  String get area;
  String get landmarks;
  String get notices;
  String get budgetAndProjects;
  String get annualBudget;
  String get projectsAndPlans;
  String get mapAndDirections;
  String get viewOnMap;
  String get getDirections;
  String get sourceAndUpdated;
  String get officialSource;
  String get lastUpdated;
  String get keyOfficials;
  String get municipalityOffice;
  String get departments;
  String get allWardsTitle;
  String get wards;
  String get yourReports;
  String get yourReportsEmpty;
  String get yourReportsEmptyAction;
  String get categoryPothole;
  String get categoryWaste;
  String get categoryStreetlight;
  String get categoryWater;
  String get categorySewer;
  String get categoryTree;
  String get navHome;
  String get navFeed;
  String get navReports;
  String get navPriority;
  String get navNotifications;
  String get navProfile;
  String get navMap;
  String get navProgress;

  // ── Community Feed ────────────────────────────────────────────────────────
  String get feedTitle;
  String get feedSubtitle;
  String get feedEmptyTitle;
  String get feedEmptyBody;
  String get feedFilterAll;
  String get feedFilterMyWard;
  String get feedSearchHint;
  String get feedSearchClear;
  String get feedFilters;
  String get feedNearMe;
  String get feedCategoryFilter;
  String get feedAllCategories;
  String get feedNoMatchesTitle;
  String get feedNoMatchesBody;
  String get feedClearFilters;
  String get feedLocationUnavailable;
  String feedDistanceAway(double km);
  String get feedYou;
  String get feedCitizen;
  String get feedLoadFailed;
  String get feedJustNow;
  String feedMinutesAgo(int minutes);
  String feedHoursAgo(int hours);
  String feedDaysAgo(int days);
  String get feedShareReport;

  // ── Feed likes & comments ─────────────────────────────────────────────────
  String get feedLike;
  String get feedUnlike;
  String get feedLikeFailed;
  String feedLikesCount(int count);

  // ── US-34 upvotes ────────────────────────────────────────────────────────
  String get feedUpvote;
  String get feedRemoveUpvote;
  String get feedUpvoteFailed;
  String feedUpvotesCount(int count);
  String get feedDownvote;
  String get feedRemoveDownvote;
  String get feedVoteFailed;
  String feedDownvotesCount(int count);
  String get feedComments;
  String get feedComment;
  String get feedCommentHint;
  String get feedCommentSend;
  String get feedCommentFailed;
  String get feedCommentDeleted;
  String get feedDeleteComment;
  String get feedNoCommentsYet;
  String get feedAnonymousCitizen;
  String get postAnonymously;
  String get postAnonymouslyHint;
  String feedViewAllComments(int count);

  // ── Map ───────────────────────────────────────────────────────────────────
  String get mapUnavailable;
  String get mapMyWard;
  String get mapCurrentWard;

  /// Label for the single top pill shown when the saved ward and the ward the
  /// phone stands in are the same ward.
  String get mapWardSameHere;

  /// Top-pill label when the phone is standing in its saved ("home") ward.
  String get mapYouAreHome;
  String get mapFindingYou;
  String get mapNoWardHere;
  String get mapWardUnknown;
  String get mapLocateMe;
  String get mapRefreshWards;
  String mapWardValue(int ward);

  // Map filters, heat, nearby and search.
  String get mapAllCategories;
  String get mapAllStatuses;
  String mapFilterCount(int count);
  String get mapWindowWeek;
  String get mapWindowMonth;
  String get mapWindowAll;
  String get mapClearFilters;
  String get mapLegend;
  String get mapLegendMine;
  String get mapLegendHere;
  String get mapLegendHomeSame;
  String get mapLegendOtherWards;
  String get mapLegendDensity;
  String get mapNearby;
  String get mapNearbyEmpty;
  String mapAway(String distance);
  String get mapWardsTitle;
  String get mapSearchHint;
  String get mapSearchEmpty;
  String get mapWardReportsEmpty;
  String get mapNoMatches;
  String get mapZoomIn;
  String mapReportsHere(int count);
  String get mapReportHere;
  String get mapSatellite;
  String get mapStandard;
  String get mapFollowing;

  /// Title of the sheet that holds every map filter.
  String get mapFilters;

  /// Title of the sheet that holds the basemap and boundary controls.
  String get mapLayers;

  /// Label over the filter sheet's time window rows.
  String get mapWindowLabel;

  /// Short tab label for the reports around the phone.
  String get mapNearbyShort;

  /// "3 nearby" beside the map settings sheet's nearby row.
  String mapNearbyCount(int count);

  // ── Staff dashboard & super admin ─────────────────────────────────────────
  String get staffWardReports;
  String get staffProgress;
  String get staffWardLabel;
  List<String> get staffTips;
  String get staffWardSnapshot;
  String get staffWardClear;
  String get staffAssignedWard;
  String get staffUpdateQueue;
  String get staffProfileTitle;
  String get staffAccessLevel;
  String get superAdminBadge;
  String get superAdminConsole;
  String get superAdminSubtitle;
  String get createWardOfficer;
  String get openAuditTrail;
  String get officersLabel;
  String get auditEventsLabel;
  String get quickActions;
  String get somethingBrokenNearby;
  String get communityReporting;
  String get reportHeroPrompt;
  String get findingYourWard;
  String get areYouFrom;
  String get phoneLocationNotice;
  String get yesThatsMe;
  String get notQuite;
  String get categoryRoads;
  String get categoryGarbage;
  String get categoryLights;
  String get categoryWaterHero;
  String wardLabel(String number);
  String get wardSavedSession;
  String get wardSavedProfile;
  String get wardSyncFailed;
  String get wardConfirmTitle;
  String wardConfirmSubtitle(String ward, String municipality);
  String get changeWard;

  // ── Report wizard ─────────────────────────────────────────────────────────
  String get reportWizardTitle;
  String reportStepOf(int step);
  String get reportStepCategory;
  String get reportStepDetails;
  String get reportStepLocation;
  String get reportStepReview;
  String get reportSelectCategoryTitle;
  String get reportSelectCategoryHelp;
  String get reportCategorySearchButton;
  String get reportCategorySearchHint;
  String get reportCategorySearchClear;
  String get reportCategoryNoMatches;
  String reportReviewDepartment(String desk);
  String get reportSmartCaptureTitle;
  String get reportSmartCaptureHelp;
  String get reportSmartCapturePrivacy;
  String get reportSmartCaptureScanning;
  String get reportSmartCaptureSeverity;
  String get reportSmartCaptureScanPhoto;
  String get reportSmartCaptureOverride;
  String get reportSmartCaptureUnclear;
  String get reportYetiNeedsPhoto;
  String get reportYetiStatusReading;
  String get reportYetiStatusMatching;
  String get reportYetiStatusSummarizing;
  String get reportAiNotCivic;
  String get reportAiFailed;
  String get reportAiRetry;
  String get reportAiUncertain;
  String get reportAiConfirm;
  String get reportAiWasRight;
  String get reportAiPickPhoto;
  String reportSmartCaptureSuggestion(String category, int confidence);
  String reportSmartCaptureReviewTag(int confidence);
  String get reportCategoryOther;
  String get reportPhotoLabel;
  String get reportAddPhoto;
  String get reportChangePhoto;
  String get reportRemovePhoto;
  String get reportPhotoHint;
  String get reportPhotoMissing;
  String get reportPhotoTooLarge;
  String get reportPhotoFailed;
  String get reportPhotoCamera;
  String get reportPhotoGallery;
  String get reportMediaLabel;
  String get reportAddMedia;
  String get reportChoosePhotos;
  String get reportRecordVideo;
  String get reportChooseVideo;
  String get reportMediaHint;
  String get reportMediaMissing;
  String get reportPhotoLimit;
  String get reportVideoLimit;
  String get reportVideoTooLarge;
  String get reportVideoBadge;
  String get reportMediaFailed;
  String reportMediaCounter(int photos, int maxPhotos, int videos);
  String get reportEmergencyToggleTitle;
  String get reportEmergencyToggleSubtitle;
  String get reportEmergencyCallPrompt;
  String get reportEmergencyCall100;
  String get reportEmergencyCategorySubtitle;
  String get reportEmergencyBadge;
  String get reportQuickTagsTitle;
  String get reportQuickTagsHint;
  String get reportQuickTagsLimit;
  String get reportQuickTagsUrgentNotice;
  String get reportVoiceNoteTitle;
  String get reportVoiceNoteHint;
  String get reportVoiceNoteTapStop;
  String get reportVoiceNoteReady;
  String get reportVoiceNoteTranscribing;
  String get reportVoiceNoteDelete;
  String get reportVoiceNoteRetry;
  String get reportVoiceNoteLimit;
  String get reportVoiceNotePermission;
  String get reportVoiceNoteRecordFailed;
  String get reportVoiceNoteTranscriptFailed;
  String get reportVoiceNoteUnavailable;
  String get reportVoiceNoteEmptyTranscript;
  String get reportVoiceNoteLanguage;
  String get reportVoiceNoteLanguageNepali;
  String get reportVoiceNoteLanguageEnglish;
  String get reportVoiceNoteTranscriptReady;
  String get reportVoiceNoteDeleted;
  String reportVoiceNoteDuration(int seconds);
  String get reportDetailsLabel;
  String get reportDetailsHint;
  String get reportDetailsTooShort;
  String get reportMandatoryHint;
  String get reportReviewTitle;
  String get reportReviewHelp;
  String get reportReviewDescription;
  String get reportReviewNoLocation;
  String get reportReviewNoAddress;
  String get reportReviewLocation;
  String get reportReviewEditHint;
  String get reportDuplicateTitle;
  String get reportDuplicateSubtitle;
  String reportDuplicateDistance(int meters);
  String get reportDuplicateUpvote;
  String get reportDuplicateSubmitAnyway;
  String get reportDuplicateUpvoted;
  String get reportDuplicateUpvoteFailed;
  String get reportWardLabel;
  String get reportWardHint;
  String get reportWardInvalid;
  String get reportLocationMissing;
  String get reportMunicipalityLabel;
  String get reportMunicipalityHint;
  String get reportAddressLabel;
  String get reportAddressHint;
  String get reportReviewPrivacyTitle;
  String get reportReviewPrivacyNote;
  String get reportTrackingLabel;
  String get reportTrackingHint;
  String get reportTrackingCopy;
  String get reportTrackingCopied;
  String get reportBackToReview;
  String get reportDraftSaved;
  String get reportDraftRestored;
  String get reportNext;
  String get reportSend;
  String get reportSubmitFailed;
  String get reportAccountRemoved;
  String get reportSubmittedTitle;
  String reportSubmittedBody(String ward);
  String get reportSubmittedNoWard;
  String get reportQueuedTitle;
  String get reportQueuedBody;
  String get reportDone;

  // ── Process splash ───────────────────────────────────────────────────────
  String get processSigningIn;
  String get processWelcomeBack;
  String get processSendingReport;
  String get processUploadingMedia;
  String get processFindingWard;
  String get processFinishing;
  String get reportLocationTitle;
  String get reportLocationHelp;
  String get reportLocationAdd;
  String get reportLocationChange;
  String get reportLocationPickerTitle;
  String get reportLocationPickerHelp;
  String get reportLandmarkSearchHint;
  String get reportLandmarkSearchEmpty;
  String get reportLandmarkSearchFailed;
  String get reportLocationCurrent;
  String get reportLocationConfirm;
  String get reportLocationLocating;
  String get reportLocationFailed;
  String get reportLocationOffline;
  String get reportLocationRetry;
  String get reportLocationResolving;
  String get reportLocationPinned;
  String reportLocationCoordinates(String coordinates);
  String get reportStatusReported;
  String get reportStatusPending;
  String get reportRejected;
  String get offlineReportsTitle;
  String get offlineReportsEmpty;
  String offlineReportsWaiting(int count);
  String get offlineReportsSendNow;
  String get offlineReportsSentNothing;
  String offlineReportsSentMessage(int count);
  String get offlineReportsRemove;
  String get offlineReportsRemoveTitle;
  String get offlineReportsRemoveBody;

  // ── My reports: edit & withdraw ───────────────────────────────────────────
  String get myReportsTitle;
  String get myReportsSubtitle;
  String get myReportsEmptyTitle;
  String get myReportsEmptyBody;
  String get myReportsLoadFailed;
  String get reportStatusSubmitted;
  String get reportStatusUnderReview;
  String get reportStatusAccepted;
  String get reportStatusRejected;
  String get reportStatusAssigned;
  String get reportStatusResolved;
  String get reportStatusDisputed;
  String get reportStatusCancelled;
  String get reportEdit;
  String get reportWithdraw;
  String get reportLockedHint;
  String get reportActionsTitle;
  String get reportActionsWithdrawHint;
  String get feedViewDetails;
  String get reportNotifyMe;
  String get reportNotifyStop;
  String get reportNotifyEnabled;
  String get reportNotifyDisabled;
  String get reportNotifyFailed;
  String get reportEditTitle;
  String get reportEditHelp;
  String get reportEditSaved;
  String get reportEditFailed;
  String get reportWithdrawTitle;
  String get reportWithdrawBody;
  String get reportWithdrawReasonLabel;
  String get reportWithdrawReasonHint;
  String get reportWithdrawConfirm;
  String get reportDeleteNow;
  String get reportDeleteNowHint;
  String get reportDeleted;
  String get reportDeleteFailed;
  String get reportWithdrawn;
  String get reportWithdrawFailed;
  String get reportRestore;
  String reportRestoreHint(int days);
  String get reportRestoreExpired;
  String get reportRestored;
  String get reportRestoreFailed;
  String get reportReopen;
  String get reportReopenHint;
  String get reportReopenTitle;
  String get reportReopenHelp;
  String get reportReopenPhotoLabel;
  String get reportReopenAddPhoto;
  String get reportReopenPhotoRequired;
  String get reportReopenExplanationLabel;
  String get reportReopenExplanationHint;
  String get reportReopenExplanationShort;
  String get reportReopenConfirm;
  String get reportReopened;
  String get reportReopenFailed;
  String get reportReopenExpired;
  String get reportReopenOnceOnly;
  String reportEditedNote(String when);
  String get profileActivityOpen;
  String get profileActivityHint;

  // ── Settings & Appearance ─────────────────────────────────────────────────
  String get appearanceTitle;
  String get settingsTitle;
  String get themeTitle;
  String get themeSubtitle;
  String get themeSystem;
  String get themeSystemDesc;
  String get themeLight;
  String get themeLightDesc;
  String get themeDark;
  String get themeDarkDesc;
  String get languageTitle;
  String get languageSubtitle;
  String get languageEnglish;
  String get languageEnglishDesc;
  String get languageNepali;
  String get languageNepaliDesc;
  String get signOut;
  String versionText(String version);
  String get checkForUpdates;
  String get upToDate;
  String get privacyTitle;
  String get privacySubtitle;
  String get dataExportCardTitle;
  String get dataExportCardDesc;
  String get downloadMyData;
  String get dataExportFormatsLine;
  String get dataExportDeliveryLine;
  String get dataExportExpiryLine;
  String get dataExportFootnote;
  String get dataExportEmailSentBadge;
  String get dataExportRequestedBadge;
  String get dataExportExpiredBadge;
  String dataExportSuccessMessage(String email);
  String dataExportSentTo(String email);
  String dataExportExpiresIn(int hours, int minutes);
  String get dataExportExpiredNotice;
  String dataExportCounts(int reports, int comments);

  // ── Dashboard & Quick Settings ────────────────────────────────────────────
  String get settings;
  String get settingsSubtitle;
  String get appearanceShort;
  String get languageShort;
  String get systemShort;
  String get lightShort;
  String get darkShort;
  String get openSettings;
  String get neighbour;
  String get citizenAccount;
  String get citizenBadge;
  String get appTagline;

  // ── Citizen home feed ─────────────────────────────────────────────────────
  List<String> get homeTips;
  String get statusInProgress;
  String get statusReported;
  String get statusResolved;
  String hoursAgo(int hours);

  // ── Report status timeline ────────────────────────────────────────────────
  String get timelineTitle;
  String get timelineCommentContext;

  // ── Notifications (US-27 Phase 5) ────────────────────────────────────────
  String get notificationsTitle;
  String get notificationsMarkAllRead;
  String get notificationsMarkAllFailed;
  String get notificationsUpdateFailed;
  String get notificationsEmptyTitle;
  String get notificationsEmptyBody;
  String get notificationsLoadFailed;
  String get notificationsSignInRequired;
  String get notificationsMarkRead;
  String get notificationsUnread;
  String get notificationsRead;
  String get notificationsNoReport;
  String get timelineUntitled;
  String get timelineWaiting;
  String get phaseSubmitted;
  String get phaseAssigned;
  String get phaseInProgress;
  String get phaseResolved;
  String get phaseReopened;
  String get phaseReinspected;
  String get phaseResolvedAgain;
  String get timelineReopenedSection;
  String get shareTimeline;
  String get shareTimelineUnavailable;
  String timelineHandledBy(String officer);
  String get viewStatusTimeline;
  String get timelineEmptyTitle;
  String get timelineEmptyBody;
  String get timelineLoadFailed;
  String get timelineLinkCopied;
  String timelineShareTitle(String reportTitle);
  String daysAgo(int days);
  String get yesterdayLabel;

  // ── Ward desk & SLA accountability (US-29) ────────────────────────────────
  String get wardAccountabilityTitle;
  String get wardOfficeLabel;
  String get departmentDeskLabel;
  String get contactOfficeLabel;
  String get slaWindowLabel;
  String slaWithinHours(int hours);
  String slaTimeRemaining(String span);
  String slaOverdueBy(String span);
  String get slaLessThanMinute;
  String get slaOnTrackBadge;
  String get slaExtendedBadge;
  String get slaOverdueBadge;
  String get slaCompletedBadge;
  String get slaExtensionNoticeLabel;
  String get slaNumberCopied;
  String get deskRoads;
  String get deskSanitation;
  String get deskElectricity;
  String get deskWater;
  String get deskDrainage;
  String get deskParks;
  String get deskGeneral;

  // ── Ward notices & civic docket ───────────────────────────────────────────
  String get wardOfficeGeneric;
  String get officialNoticeBadge;
  String get officialNoticesTitle;
  String get communityCommentsTitle;
  String get viewFullTimeline;
  String wardNoticeAcknowledgedBadge(String ward);
  String wardNoticeAcceptedBody(String ward);
  String wardNoticeUnderReviewBody(String ward);
  String wardNoticeAssignedBadge(String ward);
  String wardNoticeAssignedBody(String ward, String? team, String? staff);
  String wardNoticeInProgressBadge(String ward);
  String wardNoticeInProgressBody(String ward, String? team, String? staff);
  String wardNoticeAwaitingBadge(String ward);
  String wardNoticeAwaitingBody(String ward);
  String wardNoticeResolvedBadge(String ward);
  String wardNoticeResolvedBody(String ward);
  String wardNoticeDisputedBadge(String ward);
  String wardNoticeDisputedBody(String ward);
  String wardNoticeRejectedBadge(String ward);
  String wardNoticeRejectedBody(String ward, String reason);
  String get wardNoticeNoReason;
  String get callOffice;

  // ── Location notices ──────────────────────────────────────────────────────
  String get locationTimeout;
  String get wardNotConfirmed;
  String updateCheckFailed(String error);

  // ── Staff workspace ───────────────────────────────────────────────────────
  String get staffWorkspaceSubtitle;
  String get staffSignedInLabel;
  String get staffWelcomeTitle;
  String get staffClearedBody;
  String get appAdmin;
  String get wardOfficerManagement;
  String get wardOfficerManagementDesc;
  String get todaysQueue;
  String get statOpen;
  String get statResolved;
  String get statAvgTime;
  String get queueRoadRepair;
  String get queueRoadRepairMeta;
  String get queueStreetlight;
  String get queueStreetlightMeta;
  String get queueWaste;
  String get queueWasteMeta;
  String get statusPriority;
  String get statusNew;
  String get statusOpen;
  String get signOutOfStaff;
  String get staffSignInTitle;
  String get staffBadgeShort;
  String get staffEnterPassword;
  String get staffForgotPassword;
  String get staffPasswordResetNeedsEmail;
  String staffPasswordResetSent(String email);
  String get staffSendCode;
  String get staffWorkEmail;
  String get staffWorkEmailHint;
  String get staffMobileNumberHint;
  String get staffNepaliMobileOnly;
  String get staffAccessIssued;
  String get staffSetPermanentPassword;
  String get staffTemporaryPasswordInstructions;
  String get staffNewPassword;
  String get staffChangePassword;
  String get staffPasswordChanged;
  String get staffPasswordMismatch;
  String get staffPasswordLengthHint;
  String get staffPasswordLengthError;
  String get staffConfirmNewPassword;
  String get staffReenterPassword;
  String get staffUpdateAndSignIn;
  String get staffCancelAndSignOut;

  // ── Admin ward officers ───────────────────────────────────────────────────
  String get wardOfficersTitle;
  String appAdminSubtitle(String admin);
  String get officersTab;
  String get auditTrailTab;
  String get searchOfficersHint;
  String get auditSearchHint;
  String get exportCsv;
  String get exportFailed;
  String get allWards;
  String get allStatuses;
  String get totalLabel;
  String get activeLabel;
  String get suspendedLabel;
  String officerCount(int count);
  String get noWardOfficersTitle;
  String get noOfficersMatchTitle;
  String get noWardOfficersBody;
  String get noOfficersMatchBody;
  String get clearFilters;
  String get addOfficer;
  String get recentActivity;
  String auditEntryCount(int count);
  String get noAuditEntriesTitle;
  String get noAuditEntriesBody;
  String get reassign;
  String get accountActive;
  String get accountSuspended;
  String get auditInfo;
  String get addWardOfficerTitle;
  String get addWardOfficerSubtitle;
  String get fullNameExample;
  String get emailAddressLabel;
  String get emailExample;
  String get phoneNumberLabel;
  String get phoneExample;
  String get assignedWardLabel;
  String get municipalityLabel;
  String get createOfficerLabel;
  String get officerEmailExists;
  String get reassignWardTitle;
  String reassignWardSubtitle(String name, String ward);
  String get newWardLabel;
  String get reasonLabel;
  String get reassignReasonHint;
  String get updateWardLabel;
  String get reassignReasonRequired;
  String get chooseDifferentWard;
  String get addReasonTitle;
  String addReasonSubtitle(String name);
  String get reasonHint;
  String get saveReasonLabel;
  String get reasonRequiredForAction;
  String get viewAudit;
  String get addReasonAction;
  String get couldNotLoadOfficerData;
  String get couldNotRefreshOfficerData;
  String get couldNotUpdateOfficerStatus;
  String get couldNotReassignOfficer;
  String get couldNotUpdateAuditReason;
  String auditReasonUpdated(String name);
  String officerAddedMessage(String name, String ward, String notification);
  String officerStatusChangedMessage(
    String name,
    String status,
    String notification,
  );
  String officerMovedMessage(String name, String ward, String notification);

  // ── Validation & Errors ───────────────────────────────────────────────────
  String get errRequired;
  String get errEmailOrPhone;
  String get errInvalidEmailOrPhone;
  String get errName;
  String get errNameLength;
  String get errEmail;
  String get errInvalidEmail;
  String get errPhone;
  String get errInvalidPhone;
  String get errNepaliPhone;
  String get errPasswordLength;
  String get errPasswordMatch;
  String get errOtpFormat;
  String get errOtpWrong;
  String get errOtpExpired;
  String get errNetwork;
  String get errTimeout;
  String get errTooManyAttempts;
  String get errUnknown;

  // ── Update Dialog ─────────────────────────────────────────────────────────
  String get updateRequired;
  String get updateAvailable;
  String get whatsNew;
  String get holdToCancel;
  String get downloadingUpdate;
  String get keepAppOpen;
  String get useWifi;

  // ── Municipality dashboard ────────────────────────────────────────────────
  String get muniDashboardTitle;
  String get muniOverview;
  String get muniSummaryTotal;
  String get muniSummaryEscalated;
  String get muniSummaryReopened;
  String get muniSummaryOpen;
  String get muniSummaryResolved;
  String get muniQuickActions;
  String get muniQuickEscalated;
  String get muniQuickReopened;
  String get muniReportsByWard;
  String get muniNoReportsYet;
  String get muniReportsTitle;
  String get muniReportsSubtitle;
  String get muniEscalatedTitle;
  String get muniEscalatedSubtitle;
  String get muniSearchHint;
  String get muniSortLabel;
  String get muniSortOldest;
  String get muniSortNewest;
  String get muniSortPriority;
  String get muniSortWard;
  String get muniFilterAll;
  String get muniFilterStatusAll;
  String get muniFilterEscalated;
  String get muniFilterReopened;
  String get muniFilterOpen;
  String get muniFilterResolved;
  String get muniFilterWard;
  String get muniFilterAllWards;
  String get muniFilterCategory;
  String get muniFilterAllCategories;
  String get muniFilterPriority;
  String get muniFilterAllPriorities;
  String get muniFilterDate;
  String get muniFilterAnyDate;
  String get muniClearFilters;
  String get muniNoMatch;
  String get muniNoMatchHint;
  String get muniLoadError;
  String get muniRetry;
  String get muniNothingEscalated;
  String get muniNothingEscalatedHint;
  String get muniView;
  String get muniBadgeEscalated;
  String get muniBadgeReopened;
  String get muniBadgeReinspection;
  String get muniSlaOverdue;
  String get muniSlaOnTrack;
  String get muniSlaDone;
  String get muniCaseTitle;
  String get muniOriginalIssue;
  String get muniCitizenReopen;
  String get muniCitizenNote;
  String get muniWardResolution;
  String get muniResolutionNote;
  String get muniEscalation;
  String get muniEscalationReason;
  String get muniEscalationNote;
  String get muniOfficerResponse;
  String get muniWardOfficer;
  String get muniProgressNotes;
  String get muniNoUpdates;
  String get muniViewTimeline;
  String get muniAddNote;
  String get muniAddNoteHint;
  String get muniSendNote;
  String get muniNoteSent;
  String get muniCloseReport;
  String get muniCloseReportHint;
  String get muniClosed;
  String get muniReassign;
  String get muniReassignHint;
  String get muniReassignNoteHint;
  String get muniReassignConfirm;
  String get muniReassigned;
  String get muniActionFailed;
  String get muniNoteTooShort;
  String get muniProfileTitle;
  String get muniAccountSection;
  String get muniAccessLevel;
  String get muniAccessValue;
  String get muniMunicipalityLabel;
  String get muniSignedIn;
  String get muniSignOut;
  String get muniPickWard;
  String get muniStatusUnderReview;
  String get muniStatusAccepted;
  String get muniStatusAssigned;
  String get muniStatusRejected;
  String get muniStatusAwaiting;
  String muniNewEscalations(int count);
  String muniEscalatedSection(int count);
  String muniReopenedSection(int count);
  String muniWaitingFor(String age);
  String muniWardLabel(int ward);
}

/// InheritedWidget that exposes [AppStrings] down the widget tree.
class AppStringsScope extends InheritedWidget {
  const AppStringsScope({
    super.key,
    required this.strings,
    required super.child,
  });

  final AppStrings strings;

  @override
  bool updateShouldNotify(AppStringsScope oldWidget) =>
      strings != oldWidget.strings;
}

/// Extension on [BuildContext] for ergonomic syntax: `context.l10n`.
extension BuildContextL10n on BuildContext {
  AppStrings get l10n => AppStrings.of(this);
}

/// English implementation of [AppStrings].
class EnglishStrings extends AppStrings {
  const EnglishStrings();
  static const EnglishStrings instance = EnglishStrings();

  @override
  String get appName => 'NagarSathi';
  @override
  String get cancel => 'Cancel';
  @override
  String get reportCancelTitle => 'Discard this report?';
  @override
  String get reportCancelMessage =>
      'Everything you entered in this form will be cleared.';
  @override
  String get reportKeepEditing => 'Keep editing';
  @override
  String get reportDiscard => 'Discard';
  @override
  String get confirm => 'Confirm';
  @override
  String get save => 'Save';
  @override
  String get retry => 'Retry';
  @override
  String get back => 'Back';
  @override
  String get close => 'Close';
  @override
  String get continueText => 'Continue';
  @override
  String get updateNow => 'Update now';
  @override
  String get comingSoon => 'Feature coming soon.';
  @override
  String get orText => 'or';
  @override
  String get optional => 'optional';
  @override
  String get success => 'Success';

  @override
  String get signIn => 'Sign in';
  @override
  String get signUp => 'Sign up';
  @override
  String get forgotPassword => 'Forgot password?';
  @override
  String get createAccount => 'Create your account';
  @override
  String get welcomeBack => 'Welcome back';
  @override
  String get emailOrPhone => 'Email or phone number';
  @override
  String get email => 'Email';
  @override
  String get phone => 'Phone';
  @override
  String get fullName => 'Full name';
  @override
  String get password => 'Password';
  @override
  String get confirmPassword => 'Confirm password';
  @override
  String get enterCode => 'Enter 6-digit code';
  @override
  String get sendCode => 'Send verification code';
  @override
  String get resendCode => 'Resend code';
  @override
  String get rememberMe => 'Remember me on this device';
  @override
  String get continueWithGoogle => 'Continue with Google';
  @override
  String get continueWithFacebook => 'Continue with Facebook';
  @override
  String get dontHaveAccount => "Don't have an account?";
  @override
  String get alreadyHaveAccount => 'Already have an account?';
  @override
  String get staffPortal => 'Staff portal';
  @override
  String get citizenPortal => 'Citizen sign-in';
  @override
  String get staffWorkspace => 'Staff workspace';
  @override
  String get staffBadge => 'Municipal Staff';
  @override
  String get tryAnotherWay => 'Sign in another way';
  @override
  String get usePassword => 'Use password';
  @override
  @override
  String get termsDisclaimer =>
      'By continuing you agree to NagarSathi terms and privacy policy.';
  @override
  String get resetPasswordTitle => 'Reset password';
  @override
  String get sendResetLink => 'Send reset instructions';
  @override
  String get newToNagarSathi => 'New to NagarSathi?';
  @override
  String get areYouStaff => 'Are you municipality staff? ';
  @override
  String get changeIdentifier => 'Change';
  @override
  String get verifyAndSignIn => 'Verify & sign in';
  @override
  String get emailOrPhoneHint => 'you@example.com or 98XXXXXXXX';
  @override
  String get passwordHint => 'Enter your password';
  @override
  String get otpHint => '6-digit code';
  @override
  String get noAccountFoundBanner => 'No account found with this email.';
  @override
  String get phoneOtpSoon =>
      'Use your email to sign in. Phone OTP is coming soon.';
  @override
  String get verificationCode => 'Verification code';
  @override
  @override
  String get passwordMethodSubtitle => 'Enter your account password';
  @override
  String get googleSignInSubtitle => 'Sign in with your Google account';
  @override
  String get facebookSignInSubtitle => 'Sign in with your Facebook account';
  @override
  String get emailSignInLink => 'Sign in with an email link';
  @override
  String get emailSignInLinkSubtitle =>
      'Send a secure sign-in link to your inbox';
  @override
  String get emailSignInLinkFailure =>
      'Could not send a sign-in link. Please try again.';
  @override
  String emailSignInLinkSent(String email) =>
      'A sign-in link was sent to $email. Open it on this device to sign in.';
  @override
  String get emailSignInLinkEnterEmail =>
      'Enter the email address that received this sign-in link.';
  @override
  String get credentialHelp =>
      'Wrong password, or signed up with Google/Facebook? Use "Try another way" below, or send a password reset link.';
  @override
  String get orContinueWith => 'or continue with';
  @override
  String get firebaseNoResponse =>
      'Firebase did not respond. Check your internet and try again.';
  @override
  String get signInFailure => 'Sign-in could not finish. Please try again.';
  @override
  String get sendCodeFailure => 'Could not send the code. Please try again.';
  @override
  String get facebookSignInFailure =>
      'Facebook sign-in failed. Please try again.';
  @override
  String get switchToLightMode => 'Switch to light mode';
  @override
  String get switchToDarkMode => 'Switch to dark mode';
  @override
  String continueAs(String name) => 'Continue as $name';
  @override
  String chooseSignInMethodFor(String identifier) =>
      'Choose how you would like to sign in to $identifier:';
  @override
  String verificationCodeSent(String email) =>
      'Verification code sent to $email';
  @override
  String passwordResetLinkSent(String email) =>
      'Password reset link sent to $email';
  @override
  String passwordResetSentCheckInbox(String email) =>
      'Reset link sent to $email. Check your inbox.';
  @override
  String get emailLinkAction => 'Email link';
  @override
  String get editEmail => 'Edit';
  @override
  String resendIn(int seconds) => 'Resend in ${seconds}s';
  @override
  String stepOfTotal(int step, int total) => '$step of $total';
  @override
  String otpSentNotice(String email) =>
      'We sent a 6-digit code to $email. It expires in 5 minutes.';
  @override
  String get pwdRuleLength => '8+ characters';
  @override
  String get pwdRuleNumber => 'Includes a number';
  @override
  String get pwdRuleSymbolOrUpper => 'Uppercase or symbol';
  @override
  String get pwdStrengthWeak => 'Too short';
  @override
  String get pwdStrengthFair => 'Fair';
  @override
  String get pwdStrengthGood => 'Good';
  @override
  String get pwdStrengthStrong => 'Strong';
  @override
  String get signUpPhoneHelper => 'Only used for urgent ward notices.';
  @override
  String get acceptTermsNotice => 'Accept the terms to continue.';
  @override
  String get agreeToTermsPrefix => 'I agree to the ';
  @override
  String get termsOfServiceLabel => 'Terms of Service';
  @override
  String get andLabel => ' and ';
  @override
  String get privacyPolicyLabel => 'Privacy Policy';
  @override
  String get profileSetupTitle => 'Complete your profile';
  @override
  String get profileSetupSubtitle =>
      'Your name and a unique username are all that is left.';
  @override
  String get username => 'Username';
  @override
  String get usernameHint => 'e.g. sita_sharma';
  @override
  String get usernameHelper => 'Other citizens see this. It must be unique.';
  @override
  String get profileSetupSave => 'Save and continue';
  @override
  String get profileSetupSignOut => 'Sign out';
  @override
  String get rememberMeHelper =>
      'Stay signed in so you do not type your password next time.';
  @override
  String get errUsername => 'Enter a username.';
  @override
  String get errUsernameLength => 'Use 3–20 characters.';
  @override
  String get errUsernameFormat =>
      'Start with a letter; use letters, numbers, dots or underscores.';
  @override
  String get usernameTaken => 'That username is already taken. Try another.';
  @override
  String get editProfile => 'Edit profile';
  @override
  String get shareProfile => 'Share profile';
  @override
  String get avatarColor => 'Avatar colour';
  @override
  String get verifyEmailTitle => 'Verify your email';
  @override
  String get verifyEmailBody =>
      'Confirm this email address before you continue. We will send a 6-digit code to the email on your account.';
  @override
  String get verifyEmailAction => 'Verify and continue';
  @override
  String get verifyEmailDone => 'Email verified. Welcome!';
  @override
  String get profileReports => 'Reports';
  @override
  String get profileWard => 'Ward';
  @override
  String get profileSince => 'Since';
  @override
  String get profileActivity => 'Civic activity';
  @override
  String get profileActivityEmptyTitle => 'No reports yet';
  @override
  String get profileActivityEmptyBody =>
      'Issues you report will show up here with their live status.';
  @override
  String get myReports => 'My Reports';
  @override
  String get myReportsFilterAll => 'All';
  @override
  String get myReportsFilterActive => 'Active';
  @override
  String get myReportsFilterResolved => 'Resolved';
  @override
  String get myReportsFilterClosed => 'Closed';
  @override
  String get myReportsSort => 'Sort';
  @override
  String get myReportsSortNewest => 'Newest first';
  @override
  String get myReportsSortOldest => 'Oldest first';
  @override
  String get myReportsSortUpdated => 'Recently updated';
  @override
  String get myReportsEmpty => 'No reports in this filter.';
  @override
  String profileCitizenSince(String year) => 'Citizen since $year';
  @override
  String get profileEditTitle => 'Edit profile';
  @override
  String get profileSaved => 'Profile updated.';
  @override
  String get profileLinkCopied => 'Profile link copied.';
  @override
  String usernameLocked(String days) =>
      'You can change your username again in $days ${days == '1' ? 'day' : 'days'}.';
  @override
  String get usernameChangeReady => 'You can change your username now.';
  @override
  String get chooseWardTitle => 'Choose your ward';
  @override
  String get chooseWardSubtitle =>
      "We couldn't read the ward from this spot. Pick it below and we'll save it.";
  @override
  String get saveWard => 'Save ward';

  @override
  String get mascotDefaultLogin =>
      'Hi neighbour! Sign in to report and track municipal issues.';
  @override
  String get mascotDefaultSignUp =>
      'Join NagarSathi to make your city cleaner and better.';
  @override
  String get mascotPasswordPrompt =>
      'At least 8 characters. I promise not to peek!';
  @override
  String get mascotForgotPrompt => 'Forgot it? Happens to everyone.';
  @override
  String get mascotForgotSent => 'Sent! Check your inbox in a moment.';
  @override
  String get mascotForgotFocused => 'Email or phone — either one works.';
  @override
  String get mascotStepYourDetails =>
      'Start with your email and a password only you know.';
  @override
  String get mascotStepSecure => 'Set a strong password for your account.';
  @override
  String get mascotStepVerify => 'Enter the 6-digit code sent to your email.';
  @override
  String get mascotAllSet => 'You are all set! Welcome to NagarSathi.';
  @override
  String get mascotTryAgain => 'Check your details and try once more.';
  @override
  String get mascotGoogleLoading => 'Opening Google… pick your account.';
  @override
  String get mascotCreatingAccount => 'Creating your citizen account…';
  @override
  String get mascotLoginReady => 'Namaste! Ready when you are.';
  @override
  String get mascotEmailSpotted => 'Email spotted. Looking good!';
  @override
  String get mascotPhoneSpotted => 'Phone number it is. Nice!';
  @override
  String get mascotTypeEither =>
      'Type an email or a phone number — I will sort it out.';
  @override
  String get mascotCheckingAccount => 'Checking your account…';
  @override
  String get mascotVerifyingCode => 'Verifying code…';
  @override
  String get mascotCheckingDetails => 'Checking your details…';
  @override
  String get mascotEnterPassword => 'Enter your password to sign in.';
  @override
  String get mascotPasswordPrivate => 'Your password stays private. Promise.';
  @override
  String get mascotAccountNotFound =>
      'I could not find an account with that email.';
  @override
  String get mascotOpeningGoogle => 'Opening Google… pick your account.';
  @override
  String get mascotOpeningFacebook => 'Opening Facebook… hold tight.';
  @override
  String get mascotOpeningCity => 'Welcome back! Opening your city…';

  @override
  String greeting(String name) => 'Namaste, $name';
  @override
  String get goodMorning => 'Good morning';
  @override
  String get goodAfternoon => 'Good afternoon';
  @override
  String get goodEvening => 'Good evening';
  @override
  String get setYourLocation => 'Set your location';
  @override
  String get locating => 'Locating…';
  @override
  String get reportHeroTitle => 'See an issue in your city?';
  @override
  String get reportHeroSubtitle =>
      'Report potholes, waste, water leaks and track fixes in real time.';
  @override
  String get reportNow => 'Report an issue';
  @override
  String get reportInOneTap => 'Report in one tap';
  @override
  String get aroundYou => 'Around you';
  @override
  String get aroundWardTitle => 'Around your ward';
  @override
  String get aroundWardEmpty => 'No reports in your ward yet.';
  @override
  String get aroundWardNoWard =>
      'Set your ward in your profile to see the reports filed there.';
  @override
  String get aroundWardSubtitle =>
      'Every report filed in your ward, with its live status.';
  @override
  String get seeAll => 'See all';
  @override
  String get noReportsYet => 'No reports around you yet.';
  @override
  String get yourWard => 'Your ward';
  @override
  String get wardReports => 'Ward reports';
  @override
  String get yourWardMunicipality => 'Your Ward, Your Municipality';
  @override
  String get yourWardInfo => 'Your Ward';
  @override
  String get yourMunicipalityInfo => 'Your Municipality';
  @override
  String get wardProfile => 'Ward profile';
  @override
  String get municipalityProfile => 'Municipality profile';
  @override
  String get services => 'Services';
  @override
  String get wardInfoSubtitle => 'Officials, office & committee';
  @override
  String get municipalityInfoSubtitle => 'Mayor, office & all wards';
  @override
  String get officialInfoLoadFailed => 'Could not load official information.';
  @override
  String get officialInfoSaved => 'Saved';
  @override
  String get officialInfoSaveFailed => 'Could not save. Check your connection.';
  @override
  String get officialInfoEditor => 'Ward & municipality info';
  @override
  String get officialInfoEditorDesc =>
      'Edit officials, office contacts, photos, budget and notices. Changes go live from Firestore.';
  @override
  String wardTitle(int number) => 'Ward $number';
  @override
  String wardCountLabel(int count) => '$count wards';
  @override
  String get wardOffice => 'Ward Office';
  @override
  String get wardChairperson => 'Ward Chairperson';
  @override
  String get party => 'Party';
  @override
  String get wardCommittee => 'Ward Committee';
  @override
  String get wardCommitteeMembers => 'Ward Committee Members';
  @override
  String get officeAddress => 'Office address';
  @override
  String get officePhone => 'Office phone';
  @override
  String get officeEmail => 'Office email';
  @override
  String get officeHours => 'Office hours';
  @override
  String get officeWebsite => 'Website';
  @override
  String get population => 'Population';
  @override
  String get area => 'Area';
  @override
  String get landmarks => 'Landmarks';
  @override
  String get notices => 'Notices';
  @override
  String get budgetAndProjects => 'Budget & projects';
  @override
  String get annualBudget => 'Annual budget';
  @override
  String get projectsAndPlans => 'Projects & plans';
  @override
  String get mapAndDirections => 'Map & directions';
  @override
  String get viewOnMap => 'View on map';
  @override
  String get getDirections => 'Get directions';
  @override
  String get sourceAndUpdated => 'Source & last updated';
  @override
  String get officialSource => 'Official source';
  @override
  String get lastUpdated => 'Last updated';
  @override
  String get keyOfficials => 'Key officials';
  @override
  String get municipalityOffice => 'Municipality office';
  @override
  String get departments => 'Departments';
  @override
  String get allWardsTitle => 'All wards';
  @override
  String get wards => 'Wards';
  @override
  String get yourReports => 'Your reports';
  @override
  String get yourReportsEmpty => 'You have not reported anything yet.';
  @override
  String get yourReportsEmptyAction => 'Report your first issue';
  @override
  String get categoryPothole => 'Pothole';
  @override
  String get categoryWaste => 'Waste';
  @override
  String get categoryStreetlight => 'Streetlight';
  @override
  String get categoryWater => 'Water leak';
  @override
  String get categorySewer => 'Sewer';
  @override
  String get categoryTree => 'Fallen tree';
  @override
  String get navHome => 'Home';
  @override
  String get navFeed => 'Feed';
  @override
  String get navReports => 'Reports';
  @override
  String get navPriority => 'Priority';
  @override
  String get navNotifications => 'Notifications';
  @override
  String get navProfile => 'Profile';
  @override
  String get navProgress => 'Progress';
  @override
  String get staffWardReports => 'Ward reports';
  @override
  String get staffProgress => 'Progress';
  @override
  String get staffWardLabel => 'Ward 4 · Lakeside';
  @override
  List<String> get staffTips => const [
    'Your ward queue, one tap away.',
    'Resolve what your neighbours reported.',
    'Keep ward progress moving today.',
  ];
  @override
  String get staffWardSnapshot => 'Ward snapshot';
  @override
  String get staffWardClear => 'Nothing waiting — your ward is clear.';
  @override
  String get staffAssignedWard => 'Assigned ward';
  @override
  String get staffUpdateQueue => 'Review ward queue';
  @override
  String get staffProfileTitle => 'Staff profile';
  @override
  String get staffAccessLevel => 'Access level';
  @override
  String get superAdminBadge => 'SUPER ADMIN';
  @override
  String get superAdminConsole => 'Super admin console';
  @override
  String get superAdminSubtitle =>
      'Create ward officers and keep an eye on the audit trail.';
  @override
  String get createWardOfficer => 'Create ward officer';
  @override
  String get openAuditTrail => 'Open audit trail';
  @override
  String get officersLabel => 'Officers';
  @override
  String get auditEventsLabel => 'Audit events';
  @override
  String get quickActions => 'Quick actions';
  @override
  String get navMap => 'Map';
  @override
  String get mapUnavailable =>
      'The map needs a connection right now. Check your network and open the Map tab again.';
  @override
  String get mapMyWard => 'My ward';
  @override
  String get mapCurrentWard => 'Current ward';
  @override
  String get mapWardSameHere => 'My ward · here';
  @override
  String get mapYouAreHome => 'You are home';
  @override
  String get mapFindingYou => 'Finding you…';
  @override
  String get mapNoWardHere => 'No ward here';
  @override
  String get mapWardUnknown => 'Not set yet';
  @override
  String get mapLocateMe => 'Show my location';
  @override
  String mapWardValue(int ward) => 'Ward $ward';
  @override
  String get mapRefreshWards => 'Reload ward boundaries';
  @override
  String get mapAllCategories => 'All categories';
  @override
  String get mapAllStatuses => 'All statuses';
  @override
  String mapFilterCount(int count) =>
      count == 1 ? '1 filter' : '$count filters';
  @override
  String get mapWindowWeek => 'Last 7 days';
  @override
  String get mapWindowMonth => 'Last 30 days';
  @override
  String get mapWindowAll => 'All time';
  @override
  String get mapClearFilters => 'Clear';
  @override
  String get mapLegend => 'MAP LEGEND';
  @override
  String get mapLegendMine => 'My ward';
  @override
  String get mapLegendHere => 'Current ward';
  @override
  String get mapLegendHomeSame => 'Home + current ward';
  @override
  String get mapLegendOtherWards => 'Other wards (dashed)';
  @override
  String get mapLegendDensity => 'Report density';
  @override
  String get mapNearby => 'NEARBY REPORTS';
  @override
  String get mapNearbyEmpty => 'No reports near you yet';
  @override
  String mapAway(String distance) => '$distance away';
  @override
  String get mapWardsTitle => 'Wards';
  @override
  String get mapSearchHint => 'Search a ward, e.g. Ward 10';
  @override
  String get mapSearchEmpty => 'No ward matches that search';
  @override
  String get mapWardReportsEmpty => 'No reports in this ward';
  @override
  String get mapNoMatches => 'No reports match these filters';
  @override
  String get mapZoomIn => 'Zoom in';
  @override
  String mapReportsHere(int count) =>
      count == 1 ? '1 report here' : '$count reports here';
  @override
  String get mapReportHere => 'Hold the map to report a problem there';
  @override
  String get mapSatellite => 'Satellite view';
  @override
  String get mapStandard => 'Standard map';
  @override
  String get mapFollowing => 'Following your location';
  @override
  String get mapFilters => 'Filters';
  @override
  String get mapLayers => 'Map settings';
  @override
  String get mapWindowLabel => 'TIME WINDOW';
  @override
  String get mapNearbyShort => 'Nearby';
  @override
  String mapNearbyCount(int count) => count == 1 ? '1 nearby' : '$count nearby';
  @override
  String get somethingBrokenNearby => 'Something broken nearby?';
  @override
  String get communityReporting => 'COMMUNITY REPORTING';
  @override
  String get reportHeroPrompt =>
      'Send a photo and a short note. It goes straight to the desk that fixes it.';
  @override
  String get findingYourWard => 'Finding your ward…';
  @override
  String get areYouFrom => 'Are you from';
  @override
  String get phoneLocationNotice =>
      "We used your phone's location. Reports you send will be routed to this ward office.";
  @override
  String get yesThatsMe => "Yes, that's me";
  @override
  String get notQuite => 'Not quite';
  @override
  String get categoryRoads => 'Roads';
  @override
  String get categoryGarbage => 'Garbage';
  @override
  String get categoryLights => 'Lights';
  @override
  String get categoryWaterHero => 'Water';
  @override
  String wardLabel(String number) => 'Ward $number';
  @override
  String get wardSavedSession => 'Ward saved for this session.';
  @override
  String get wardSavedProfile => 'Ward saved to your profile.';
  @override
  String get wardSyncFailed =>
      "Couldn't sync your ward. Tap the location pill to retry.";
  @override
  String get wardConfirmTitle => 'Confirm your ward';
  @override
  String wardConfirmSubtitle(String ward, String municipality) =>
      'Based on your location, you are in $ward, $municipality.';
  @override
  String get changeWard => 'Change ward';

  @override
  String get reportWizardTitle => 'Report an issue';
  @override
  String reportStepOf(int step) => 'Step $step of 4';
  @override
  String get reportStepCategory => 'Category';
  @override
  String get reportStepDetails => 'Photo & details';
  @override
  String get reportStepReview => 'Review';
  @override
  String get reportSelectCategoryTitle => 'What is the problem?';
  @override
  String get reportSelectCategoryHelp =>
      'Pick the closest match. It decides which ward desk handles it.';
  @override
  String get reportCategorySearchButton => 'Search categories';
  @override
  String get reportCategorySearchHint => 'Search categories';
  @override
  String get reportCategorySearchClear => 'Clear search';
  @override
  String get reportCategoryNoMatches => 'No category matches your search.';
  @override
  String reportReviewDepartment(String desk) => 'Handled by: $desk';
  @override
  String get reportSmartCaptureTitle => 'Yeti AI';
  @override
  String get reportSmartCaptureHelp =>
      'Analyze the photo for category and severity.';
  @override
  String get reportSmartCapturePrivacy =>
      'Sent securely to Yeti AI only to suggest details.';
  @override
  String get reportSmartCaptureScanning => 'Yeti AI is analyzing your photo…';
  @override
  String get reportSmartCaptureSeverity => 'Severity';
  @override
  String get reportSmartCaptureScanPhoto => 'Analyze with Yeti AI';
  @override
  String get reportSmartCaptureOverride =>
      'Not quite right? Pick a different category or severity.';
  @override
  String get reportSmartCaptureUnclear =>
      "Yeti AI couldn't read this photo clearly. Choose the category yourself.";
  @override
  String get reportYetiNeedsPhoto =>
      'Add a photo above, then analyze it with Yeti AI.';
  @override
  String get reportYetiStatusReading => 'Reading the photo…';
  @override
  String get reportYetiStatusMatching => 'Matching the category…';
  @override
  String get reportYetiStatusSummarizing => 'Writing a short summary…';
  @override
  String get reportAiNotCivic =>
      'This photo does not look like a civic issue. Choose the category yourself.';
  @override
  String get reportAiFailed =>
      "Yeti AI couldn't answer. Check your connection and try again.";
  @override
  String get reportAiRetry => 'Retry';
  @override
  String get reportAiUncertain => 'Best guess. Check it, then confirm.';
  @override
  String get reportAiConfirm => 'Confirm';
  @override
  String get reportAiWasRight => 'Was this right?';
  @override
  String get reportAiPickPhoto => 'Photo to analyze';
  @override
  String reportSmartCaptureSuggestion(String category, int confidence) =>
      'Yeti AI suggests $category · $confidence% confident';
  @override
  String reportSmartCaptureReviewTag(int confidence) =>
      'Suggested by Yeti AI · $confidence%';
  @override
  String get reportCategoryOther => 'Something else';
  @override
  String get reportPhotoLabel => 'Photo';
  @override
  String get reportAddPhoto => 'Add a photo';
  @override
  String get reportChangePhoto => 'Change photo';
  @override
  String get reportRemovePhoto => 'Remove';
  @override
  String get reportPhotoHint =>
      'A clear photo helps the ward team find it fast.';
  @override
  String get reportPhotoMissing => 'Add a photo of the problem to continue.';
  @override
  String get reportPhotoTooLarge => 'That photo is too large. Try another one.';
  @override
  String get reportPhotoFailed => "Couldn't read that photo. Try another.";
  @override
  String get reportPhotoCamera => 'Take a photo';
  @override
  String get reportPhotoGallery => 'Choose from gallery';
  @override
  String get reportMediaLabel => 'Photos & video';
  @override
  String get reportAddMedia => 'Add photos or video';
  @override
  String get reportChoosePhotos => 'Choose photos';
  @override
  String get reportRecordVideo => 'Record a video';
  @override
  String get reportChooseVideo => 'Choose a video';
  @override
  String get reportMediaHint => 'Up to 5 photos and one 15s video.';
  @override
  String get reportMediaMissing =>
      'Add at least one photo of the problem to continue.';
  @override
  String get reportPhotoLimit => 'You can add up to 5 photos.';
  @override
  String get reportVideoLimit => 'One video per report.';
  @override
  String get reportVideoTooLarge =>
      'That video is too large. Keep it under 20 MB.';
  @override
  String get reportVideoBadge => 'VIDEO';
  @override
  String get reportMediaFailed => "Couldn't read that file. Try another.";
  @override
  String get reportEmergencyToggleTitle => 'Emergency Hazard';
  @override
  String get reportEmergencyToggleSubtitle =>
      'Skip the queue for urgent hazards.';
  @override
  String get reportEmergencyCallPrompt =>
      'For life-threatening emergencies, call Police/Fire 100 immediately';
  @override
  String get reportEmergencyCall100 => 'Call 100';
  @override
  String get reportEmergencyCategorySubtitle =>
      'Emergency mode is active. Select one of the high-risk hazards below.';
  @override
  String get reportEmergencyBadge => 'EMERGENCY';
  @override
  String get reportQuickTagsTitle => 'Quick tags (optional)';
  @override
  String get reportQuickTagsHint =>
      'Pick up to 2 tags. Urgent Hazard flags this report as High priority.';
  @override
  String get reportQuickTagsLimit => 'You can select up to 2 quick tags.';
  @override
  String get reportQuickTagsUrgentNotice =>
      'Flagged as High priority for ward triage';
  @override
  String get reportVoiceNoteTitle => 'Add a voice note';
  @override
  String get reportVoiceNoteHint =>
      'Say what you see. Up to 60 seconds, and Sathi writes it into your '
      'description.';
  @override
  String get reportVoiceNoteTapStop => 'Tap the red button when you are done.';
  @override
  String get reportVoiceNoteReady =>
      'Voice note attached. Edit the words above if you want.';
  @override
  String get reportVoiceNoteTranscribing => 'Writing out what you said…';
  @override
  String get reportVoiceNoteDelete => 'Remove voice note';
  @override
  String get reportVoiceNoteRetry => 'Try writing it out again';
  @override
  String get reportVoiceNoteLimit => 'One voice note per report.';
  @override
  String get reportVoiceNotePermission =>
      'Microphone access is needed to record a note.';
  @override
  String get reportVoiceNoteRecordFailed =>
      'That recording did not save. Try again.';
  @override
  String get reportVoiceNoteTranscriptFailed =>
      'The audio is attached, but we could not write it out.';
  @override
  String get reportVoiceNoteUnavailable =>
      'Transcription is not set up in this build, so only the audio is '
      'attached.';
  @override
  String get reportVoiceNoteEmptyTranscript =>
      'We could not hear any words. Try recording again.';
  @override
  String get reportVoiceNoteLanguage => 'Speaking';
  @override
  String get reportVoiceNoteLanguageNepali => 'नेपाली';
  @override
  String get reportVoiceNoteLanguageEnglish => 'English';
  @override
  String get reportVoiceNoteTranscriptReady => 'Written into your description';
  @override
  String get reportVoiceNoteDeleted =>
      'Voice note removed, along with its transcript.';
  @override
  String reportVoiceNoteDuration(int seconds) {
    final minutes = seconds ~/ 60;
    final rest = (seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$rest';
  }

  @override
  String reportMediaCounter(int photos, int maxPhotos, int videos) =>
      '$photos/$maxPhotos photos${videos > 0 ? ' · $videos video' : ''}';
  @override
  String get reportDetailsLabel => 'What is wrong?';
  @override
  String get reportDetailsHint =>
      'For example: open manhole by the school gate since yesterday.';
  @override
  String get reportDetailsTooShort =>
      'Use at least 15 characters so the ward team understands.';
  @override
  String get reportMandatoryHint => 'Fields marked * are required.';
  @override
  String get reportReviewTitle => 'Check before sending';
  @override
  String get reportReviewHelp =>
      'This goes to your ward office together with your account name.';
  @override
  String get reportReviewDescription => 'Description';
  @override
  String get reportReviewNoLocation => 'No ward set yet';
  @override
  String get reportReviewNoAddress => 'No address added';
  @override
  String get reportReviewLocation => 'Location & ward';
  @override
  String get reportReviewEditHint =>
      'Tap Edit on any section to change it before sending.';
  @override
  String get reportDuplicateTitle => 'Possible Duplicate Found';
  @override
  String get reportDuplicateSubtitle =>
      'A neighbour already reported this nearby. Support it instead of filing a new report.';
  @override
  String reportDuplicateDistance(int meters) => '$meters m away';
  @override
  String get reportDuplicateUpvote => 'Upvote Existing Report';
  @override
  String get reportDuplicateSubmitAnyway =>
      'This is different — submit as a separate issue';
  @override
  String get reportDuplicateUpvoted => 'You are now supporting this report.';
  @override
  String get reportDuplicateUpvoteFailed =>
      'Could not add your support. Check your connection and try again.';
  @override
  String get reportStepLocation => 'Location';
  @override
  String get reportWardLabel => 'Ward number';
  @override
  String get reportWardHint => 'e.g. 10';
  @override
  String get reportWardInvalid => 'Enter a ward number between 1 and 99.';
  @override
  String get reportLocationMissing =>
      'Add a ward so the report reaches the right office.';
  @override
  String get reportMunicipalityLabel => 'Municipality';
  @override
  String get reportMunicipalityHint => 'e.g. Kathmandu Metropolitan City';
  @override
  String get reportAddressLabel => 'Address or landmark';
  @override
  String get reportAddressHint => 'e.g. Near the school gate, Baneshwor';
  @override
  String get reportReviewPrivacyTitle => 'Your privacy';
  @override
  String get reportReviewPrivacyNote =>
      'Your name, photos, video and location go only to the ward office handling this report. Media is kept in our secure cloud and is not posted publicly. You can cancel the report until the ward starts working on it.';
  @override
  String get reportTrackingLabel => 'Tracking ID';
  @override
  String get reportTrackingHint =>
      'Keep this code. Quote it when you call the ward office or follow up.';
  @override
  String get reportTrackingCopy => 'Copy ID';
  @override
  String get reportTrackingCopied => 'Tracking ID copied';
  @override
  String get reportBackToReview => 'Back to review';
  @override
  String get reportDraftSaved => 'Draft saved on this phone';
  @override
  String get reportDraftRestored => 'Draft restored';
  @override
  String get reportNext => 'Continue';
  @override
  String get reportSend => 'Send report';
  @override
  String get reportSubmitFailed =>
      "Couldn't send the report. Please try again.";
  @override
  String get reportAccountRemoved =>
      'Your account was deleted, so this report could not be sent. Sign in '
      'again to continue.';
  @override
  String get reportSubmittedTitle => 'Report sent';
  @override
  String reportSubmittedBody(String ward) =>
      'Sent to $ward. The ward team will review it shortly.';
  @override
  String get reportSubmittedNoWard =>
      'Saved with your account. Your ward team will review it shortly.';
  @override
  String get reportQueuedTitle => 'Saved on this phone';
  @override
  String get reportQueuedBody =>
      "You're offline. This report is saved and will be sent automatically when you're back online.";
  @override
  String get reportDone => 'Done';

  @override
  String get processSigningIn => 'Signing you in';
  @override
  String get processWelcomeBack => 'Welcome back';
  @override
  String get processSendingReport => 'Sending your report';
  @override
  String get processUploadingMedia => 'Uploading your photos';
  @override
  String get processFindingWard => 'Finding your ward office';
  @override
  String get processFinishing => 'Almost there…';
  @override
  String get reportLocationTitle => 'Location';
  @override
  String get reportLocationHelp =>
      'Pin the exact spot so the ward team can find it.';
  @override
  String get reportLocationAdd => 'Add location';
  @override
  String get reportLocationChange => 'Change';
  @override
  String get reportLocationPickerTitle => 'Pin the exact spot';
  @override
  String get reportLocationPickerHelp =>
      'Drag the map so the pin sits on the problem, then use this spot.';
  @override
  String get reportLandmarkSearchHint => 'Search a landmark or area';
  @override
  String get reportLandmarkSearchEmpty =>
      'No place found. Try a nearby landmark, or move the pin.';
  @override
  String get reportLandmarkSearchFailed =>
      "Search isn't available right now. Move the pin to the spot instead.";
  @override
  String get reportLocationCurrent => 'Use my current location';
  @override
  String get reportLocationConfirm => 'Use this spot';
  @override
  String get reportLocationLocating => 'Finding your location…';
  @override
  String get reportLocationFailed =>
      "Couldn't get your location. Pin it on the map instead.";
  @override
  String get reportLocationOffline =>
      'The map needs internet. Use your current location, or try again when you are online.';
  @override
  String get reportLocationRetry => 'Try again';
  @override
  String get reportLocationResolving => 'Reading the address…';
  @override
  String get reportLocationPinned => 'Pinned spot';
  @override
  String reportLocationCoordinates(String coordinates) => coordinates;
  @override
  String get reportStatusReported => 'With the ward';
  @override
  String get reportStatusPending => 'Waiting to send';
  @override
  String get reportRejected =>
      'The ward office rejected this report. It was not sent — please try again later.';
  @override
  String get offlineReportsTitle => 'Offline reports';
  @override
  String get offlineReportsEmpty =>
      'Nothing is waiting to send. Reports you file without a connection appear here.';
  @override
  String offlineReportsWaiting(int count) => count == 1
      ? '1 report waiting to send'
      : '$count reports waiting to send';
  @override
  String get offlineReportsSendNow => 'Send now';
  @override
  String get offlineReportsSentNothing =>
      "Couldn't send them yet. Check your connection and try again.";
  @override
  String offlineReportsSentMessage(int count) =>
      count == 1 ? 'Sent 1 report.' : 'Sent $count reports.';
  @override
  String get offlineReportsRemove => 'Remove';
  @override
  String get offlineReportsRemoveTitle => 'Remove this report?';
  @override
  String get offlineReportsRemoveBody =>
      'It will be deleted from this phone and never sent to the ward office.';

  @override
  String get myReportsTitle => 'My reports';
  @override
  String get myReportsSubtitle =>
      'Edit or withdraw a report until a ward accepts it.';
  @override
  String get myReportsEmptyTitle => 'No reports yet';
  @override
  String get myReportsEmptyBody =>
      'Issues you report will show up here with their live status.';
  @override
  String get myReportsLoadFailed =>
      "Couldn't load your reports. Pull down to try again.";
  @override
  String get reportStatusSubmitted => 'Submitted';
  @override
  String get reportStatusUnderReview => 'Under Review';
  @override
  String get reportStatusAccepted => 'Accepted';
  @override
  String get reportStatusRejected => 'Rejected';
  @override
  String get reportStatusAssigned => 'Assigned';
  @override
  String get reportStatusResolved => 'Resolved';
  @override
  String get reportStatusDisputed => 'Disputed / Re-opened';
  @override
  String get reportStatusCancelled => 'Cancelled';
  @override
  String get reportEdit => 'Edit';
  @override
  String get reportWithdraw => 'Withdraw';
  @override
  String get reportLockedHint =>
      'This report can no longer be changed because a ward has accepted it.';
  @override
  String get reportEditTitle => 'Edit report';
  @override
  String get reportActionsTitle => 'Manage report';
  @override
  String get reportActionsWithdrawHint =>
      'Hide it from the feed — restorable for 10 days';
  @override
  String get feedViewDetails => 'View details';
  @override
  String get reportNotifyMe => 'Notify me';
  @override
  String get reportNotifyStop => 'Stop notifications';
  @override
  String get reportNotifyEnabled => 'You will get updates as this report progresses.';
  @override
  String get reportNotifyDisabled => 'Notifications for this report are off.';
  @override
  String get reportNotifyFailed =>
      "Couldn't update notifications. Please try again.";
  @override
  String get reportEditHelp =>
      'Update the category, photo or details before the ward accepts it.';
  @override
  String get reportEditSaved => 'Report updated.';
  @override
  String get reportEditFailed =>
      "Couldn't update the report. Please try again.";
  @override
  String get feedTitle => 'Community feed';
  @override
  String get feedSubtitle => 'Live reports submitted across your city.';
  @override
  String get feedEmptyTitle => 'No reports yet';
  @override
  String get feedEmptyBody =>
      'Reports submitted by citizens will appear here as soon as they are filed.';
  @override
  String get feedFilterAll => 'All';
  @override
  String get feedFilterMyWard => 'My ward';
  @override
  String get feedSearchHint => 'Search reports, places or #code';
  @override
  String get feedSearchClear => 'Clear search';
  @override
  String get feedFilters => 'Filters';
  @override
  String get feedNearMe => 'Near me';
  @override
  String get feedCategoryFilter => 'Category';
  @override
  String get feedAllCategories => 'All categories';
  @override
  String get feedNoMatchesTitle => 'No reports match';
  @override
  String get feedNoMatchesBody => 'Try another area, category or search term.';
  @override
  String get feedClearFilters => 'Clear filters';
  @override
  String get feedLocationUnavailable =>
      'Turn on location to see reports near you.';
  @override
  String feedDistanceAway(double km) => km < 1
      ? '${(km * 1000).round()} m away'
      : '${km.toStringAsFixed(1)} km away';
  @override
  String get feedYou => 'You';
  @override
  String get feedCitizen => 'Citizen';
  @override
  String get feedAnonymousCitizen => 'Anonymous Citizen';
  @override
  String get postAnonymously => 'Post anonymously';
  @override
  String get postAnonymouslyHint =>
      'Your name, phone number and email stay hidden.';
  @override
  String get feedLoadFailed => "Couldn't load the feed. Pull down to retry.";
  @override
  String get feedJustNow => 'Just now';
  @override
  String feedMinutesAgo(int minutes) => '${minutes}m ago';
  @override
  String feedHoursAgo(int hours) => '${hours}h ago';
  @override
  String feedDaysAgo(int days) => '${days}d ago';
  @override
  String get feedShareReport => 'Share report';
  @override
  String get feedLike => 'Like';
  @override
  String get feedUnlike => 'Unlike';
  @override
  String get feedLikeFailed => "Couldn't update that like. Try again.";
  @override
  String feedLikesCount(int count) => count == 1 ? '1 like' : '$count likes';
  @override
  String get feedUpvote => 'Upvote';
  @override
  String get feedRemoveUpvote => 'Remove upvote';
  @override
  String get feedUpvoteFailed => "Couldn't update that upvote. Try again.";
  @override
  String feedUpvotesCount(int count) =>
      count == 1 ? '1 upvote' : '$count upvotes';
  @override
  String get feedDownvote => 'Downvote';
  @override
  String get feedRemoveDownvote => 'Remove downvote';
  @override
  String get feedVoteFailed => "Couldn't update that vote. Try again.";
  @override
  String feedDownvotesCount(int count) =>
      count == 1 ? '1 downvote' : '$count downvotes';
  @override
  String get feedComments => 'Comments';
  @override
  String get feedComment => 'Comment';
  @override
  String get feedCommentHint => 'Add a comment…';
  @override
  String get feedCommentSend => 'Post';
  @override
  String get feedCommentFailed => "Couldn't post that comment. Try again.";
  @override
  String get feedCommentDeleted => 'Comment deleted';
  @override
  String get feedDeleteComment => 'Delete';
  @override
  String get feedNoCommentsYet =>
      'No comments yet. Be the first to say something.';
  @override
  String feedViewAllComments(int count) =>
      count == 1 ? 'View 1 comment' : 'View all $count comments';

  @override
  String get reportWithdrawTitle => 'Withdraw this report?';
  @override
  String get reportWithdrawBody =>
      'It leaves the community feed right away and stays in My reports for 10 days, where you can restore it. You can only withdraw before the ward accepts it.';
  @override
  String get reportWithdrawReasonLabel => 'Reason (optional)';
  @override
  String get reportWithdrawReasonHint => 'Why are you withdrawing it?';
  @override
  String get reportWithdrawConfirm => 'Withdraw for 10 days';
  @override
  String get reportDeleteNow => 'Delete permanently now';
  @override
  String get reportDeleteNowHint =>
      'The report, its photos and clips are removed from NagarSathi right away. This cannot be undone.';
  @override
  String get reportWithdrawn =>
      'Report withdrawn. You can restore it from My reports for 10 days.';
  @override
  String get reportWithdrawFailed =>
      "Couldn't withdraw the report. Please try again.";
  @override
  String get reportDeleted => 'Report permanently deleted.';
  @override
  String get reportDeleteFailed =>
      "Couldn't delete the report. Please try again.";
  @override
  String get reportRestore => 'Restore to feed';
  @override
  String reportRestoreHint(int days) => days == 1
      ? 'Back on the feed — 1 day left'
      : 'Back on the feed — $days days left';
  @override
  String get reportRestoreExpired =>
      'Withdrawn. The 10-day restore window has ended.';
  @override
  String get reportRestored => 'Report restored to the feed.';
  @override
  String get reportRestoreFailed =>
      "Couldn't restore the report. Please try again.";
  @override
  String get reportReopen => 'Re-open Issue';
  @override
  String get reportReopenHint =>
      'Problem not fixed? Re-open within the time limit.';
  @override
  String get reportReopenTitle => 'Re-open this issue';
  @override
  String get reportReopenHelp =>
      'Add a fresh photo that shows the problem is still there, and explain why the resolution is not enough.';
  @override
  String get reportReopenPhotoLabel => 'Fresh photo';
  @override
  String get reportReopenAddPhoto => 'Add fresh photo';
  @override
  String get reportReopenPhotoRequired =>
      'Add a fresh photo that shows the problem remains.';
  @override
  String get reportReopenExplanationLabel => 'Why is this still unresolved?';
  @override
  String get reportReopenExplanationHint =>
      'Briefly explain what is still wrong…';
  @override
  String get reportReopenExplanationShort =>
      'Please explain in at least 10 characters.';
  @override
  String get reportReopenConfirm => 'Re-open issue';
  @override
  String get reportReopened =>
      'Report re-opened and returned to the ward priority queue.';
  @override
  String get reportReopenFailed =>
      "Couldn't re-open the report. Please try again.";
  @override
  String get reportReopenExpired =>
      'The re-open window for this report has ended.';
  @override
  String get reportReopenOnceOnly =>
      'This report was already re-opened once. It cannot be re-opened again.';
  @override
  String reportEditedNote(String when) => 'Edited $when';
  @override
  String get profileActivityOpen => 'Open my reports';
  @override
  String get profileActivityHint =>
      'Edit or withdraw a report until a ward accepts it.';

  @override
  String get appearanceTitle => 'Appearance';
  @override
  String get settingsTitle => 'Settings';
  @override
  String get themeTitle => 'Theme';
  @override
  String get themeSubtitle =>
      'Choose how NagarSathi looks. System follows your device setting automatically.';
  @override
  String get themeSystem => 'System';
  @override
  String get themeSystemDesc => 'Match your device setting';
  @override
  String get themeLight => 'Light';
  @override
  String get themeLightDesc => 'Warm cream background';
  @override
  String get themeDark => 'Dark';
  @override
  String get themeDarkDesc => 'Easier on the eyes at night';
  @override
  String get languageTitle => 'Language';
  @override
  String get languageSubtitle =>
      'Choose your preferred language for NagarSathi.';
  @override
  String get languageEnglish => 'English';
  @override
  String get languageEnglishDesc => 'English · Default';
  @override
  String get languageNepali => 'नेपाली';
  @override
  String get languageNepaliDesc => 'नेपाली भाषा · Nepali';
  @override
  String get signOut => 'Sign out';
  @override
  String versionText(String version) => 'NagarSathi · version $version';
  @override
  String get checkForUpdates => 'Check for updates';
  @override
  String get upToDate => 'NagarSathi is up to date.';
  @override
  String get privacyTitle => 'Privacy';
  @override
  String get privacySubtitle =>
      'Download an archive of your profile, reports, and comments.';
  @override
  String get dataExportCardTitle => 'Personal data archive';
  @override
  String get dataExportCardDesc =>
      'Generates machine-readable JSON and human-readable PDF of all your '
      'reports and comments.';
  @override
  String get downloadMyData => 'Download My Data';
  @override
  String get dataExportFormatsLine => 'Formats: JSON & PDF archive';
  @override
  String get dataExportDeliveryLine =>
      'Encrypted link sent to email within 15 minutes';
  @override
  String get dataExportExpiryLine =>
      'Download link expires automatically after 48 hours';
  @override
  String get dataExportFootnote =>
      'Your export package is encrypted and sent only to your registered '
      'email address. Download links expire automatically after 48 hours.';
  @override
  String get dataExportEmailSentBadge => 'EMAIL SENT';
  @override
  String get dataExportRequestedBadge => 'REQUESTED';
  @override
  String get dataExportExpiredBadge => 'EXPIRED';
  @override
  String dataExportSuccessMessage(String email) =>
      'Export requested! Your encrypted JSON & PDF download link will arrive '
      'at $email within 15 minutes (expires in 48 hours).';
  @override
  String dataExportSentTo(String email) => 'Sent to $email';
  @override
  String dataExportExpiresIn(int hours, int minutes) =>
      'Expires in ${hours}h ${minutes}m';
  @override
  String get dataExportExpiredNotice =>
      'Link expired after 48 hours. Request a new export anytime.';
  @override
  String dataExportCounts(int reports, int comments) =>
      '$reports report(s) · $comments comment(s)';

  @override
  String get settings => 'Settings';
  @override
  String get settingsSubtitle => 'Choose how NagarSathi looks and speaks.';
  @override
  String get appearanceShort => 'Appearance';
  @override
  String get languageShort => 'Language';
  @override
  String get systemShort => 'System';
  @override
  String get lightShort => 'Light';
  @override
  String get darkShort => 'Dark';
  @override
  String get openSettings => 'Open settings';
  @override
  String get neighbour => 'neighbour';
  @override
  String get citizenAccount => 'citizen account';
  @override
  String get citizenBadge => 'CITIZEN';
  @override
  String get appTagline => 'NagarSathi · your city, by your side';

  @override
  List<String> get homeTips => const [
    'What needs fixing in your city today?',
    'Spotted a pothole? I am all ears.',
    'A small report can make a big difference.',
    'Streetlight out? Garbage piling up? Tell me.',
    'Your ward gets better every time you report.',
  ];
  @override
  String get statusInProgress => 'In progress';
  @override
  String get statusReported => 'Reported';
  @override
  String get statusResolved => 'Resolved';
  @override
  String get timelineTitle => 'Status timeline';
  @override
  String get timelineUntitled => 'Report';
  @override
  String get timelineWaiting => 'Not reached yet';
  @override
  String get phaseSubmitted => 'Submitted';
  @override
  String get phaseAssigned => 'Assigned to ward';
  @override
  String get phaseInProgress => 'In progress';
  @override
  String get phaseResolved => 'Resolved';
  @override
  String get phaseReopened => 'Re-opened';
  @override
  String get phaseReinspected => 'Re-inspected';
  @override
  String get phaseResolvedAgain => 'Resolved again';
  @override
  String get timelineReopenedSection => 'Reopened issue';
  @override
  String get shareTimeline => 'Share timeline';
  @override
  String get timelineCommentContext => 'Official ward comment update';
  @override
  String get notificationsTitle => 'Notifications';
  @override
  String get notificationsMarkAllRead => 'Mark all as read';
  @override
  String get notificationsMarkAllFailed =>
      'Could not mark notifications as read. Try again.';
  @override
  String get notificationsUpdateFailed =>
      'Could not update the notification. Try again.';
  @override
  String get notificationsEmptyTitle => 'No notifications yet';
  @override
  String get notificationsEmptyBody =>
      'Updates about your reports and reports you support will appear here.';
  @override
  String get notificationsLoadFailed =>
      'Could not load notifications. Check your connection and try again.';
  @override
  String get notificationsSignInRequired =>
      'Sign in to see your notifications.';
  @override
  String get notificationsMarkRead => 'Mark as read';
  @override
  String get notificationsUnread => 'New';
  @override
  String get notificationsRead => 'Read';
  @override
  String get notificationsNoReport =>
      'This notification is not linked to a report.';
  @override
  String get shareTimelineUnavailable =>
      'The public timeline link is not available yet.';
  @override
  String timelineHandledBy(String officer) => 'Handled by $officer';
  @override
  String get viewStatusTimeline => 'View status timeline';
  @override
  String get wardAccountabilityTitle => 'Handling ward desk & SLA';
  @override
  String get wardOfficeLabel => 'Ward office';
  @override
  String get departmentDeskLabel => 'Department desk';
  @override
  String get contactOfficeLabel => 'Office contact';
  @override
  String get slaWindowLabel => 'Expected response';
  @override
  String slaWithinHours(int hours) => 'Within $hours hours';
  @override
  String slaTimeRemaining(String span) => '$span remaining';
  @override
  String slaOverdueBy(String span) => 'Overdue by $span';
  @override
  String get slaLessThanMinute => '< 1m';
  @override
  String get slaOnTrackBadge => 'On track';
  @override
  String get slaExtendedBadge => 'SLA Extended';
  @override
  String get slaOverdueBadge => 'Response overdue';
  @override
  String get slaCompletedBadge => 'Responded';
  @override
  String get slaExtensionNoticeLabel => 'Extension notice';
  @override
  String get slaNumberCopied => 'Office number copied';
  @override
  String get deskRoads => 'Roads & Infrastructure Desk';
  @override
  String get deskSanitation => 'Sanitation & Waste Desk';
  @override
  String get deskElectricity => 'Street Lighting & Electrical Desk';
  @override
  String get deskWater => 'Water Supply Desk';
  @override
  String get deskDrainage => 'Drainage & Sewerage Desk';
  @override
  String get deskParks => 'Parks & Environment Desk';
  @override
  String get deskGeneral => 'General Ward Desk';
  @override
  String get wardOfficeGeneric => 'Ward office';
  @override
  String get officialNoticeBadge => 'Official Notice';
  @override
  String get officialNoticesTitle => 'Official ward notices';
  @override
  String get communityCommentsTitle => 'Community comments';
  @override
  String get viewFullTimeline => 'View timeline & notices';
  @override
  String wardNoticeAcknowledgedBadge(String ward) => '$ward acknowledged';
  @override
  String wardNoticeAcceptedBody(String ward) =>
      '$ward has acknowledged and accepted this report.';
  @override
  String wardNoticeUnderReviewBody(String ward) =>
      '$ward has acknowledged this report and placed it under review.';
  @override
  String wardNoticeAssignedBadge(String ward) => 'Assigned · $ward';
  @override
  String wardNoticeAssignedBody(String ward, String? team, String? staff) {
    final owner = [
      if (team != null && team.isNotEmpty) team,
      if (staff != null && staff.isNotEmpty) staff,
    ].join(' · ');
    return owner.isEmpty
        ? '$ward assigned a field team to handle this report.'
        : '$ward assigned $owner to handle this report.';
  }

  @override
  String wardNoticeInProgressBadge(String ward) => 'In progress · $ward';
  @override
  String wardNoticeInProgressBody(String ward, String? team, String? staff) {
    final owner = [
      if (team != null && team.isNotEmpty) team,
      if (staff != null && staff.isNotEmpty) staff,
    ].join(' · ');
    return owner.isEmpty
        ? '$ward has started work on this report.'
        : 'Work is underway by $owner ($ward).';
  }

  @override
  String wardNoticeAwaitingBadge(String ward) => 'Verification · $ward';
  @override
  String wardNoticeAwaitingBody(String ward) =>
      'Field team finished work. Awaiting final approval from $ward.';
  @override
  String wardNoticeResolvedBadge(String ward) => 'Resolved · $ward';
  @override
  String wardNoticeResolvedBody(String ward) =>
      '$ward has resolved and closed this report.';
  @override
  String wardNoticeDisputedBadge(String ward) => 'Disputed · $ward';
  @override
  String wardNoticeDisputedBody(String ward) =>
      'The citizen re-opened this report. $ward will check it again.';
  @override
  String wardNoticeRejectedBadge(String ward) => 'Rejected · $ward';
  @override
  String wardNoticeRejectedBody(String ward, String reason) =>
      '$ward rejected this report: $reason';
  @override
  String get wardNoticeNoReason => 'No reason recorded';
  @override
  String get callOffice => 'Call office';
  @override
  String get timelineEmptyTitle => 'No timeline recorded yet';
  @override
  String get timelineEmptyBody =>
      'Updates appear here when the ward office records them.';
  @override
  String get timelineLoadFailed =>
      'We could not load this timeline. Check your connection and try again.';
  @override
  String get timelineLinkCopied => 'Timeline link copied.';
  @override
  String timelineShareTitle(String reportTitle) =>
      'Status of "$reportTitle" on NagarSathi';
  @override
  String hoursAgo(int hours) => '$hours hours ago';
  @override
  String daysAgo(int days) => '$days days ago';
  @override
  String get yesterdayLabel => 'Yesterday';

  @override
  String get locationTimeout =>
      'Finding your ward took too long. Please try again.';
  @override
  String get wardNotConfirmed =>
      'No problem. Tap the location pill to try again.';
  @override
  String updateCheckFailed(String error) =>
      'Could not check for updates: $error';

  @override
  String get staffWorkspaceSubtitle => 'Your municipal queue at a glance.';
  @override
  String get staffSignedInLabel => 'SIGNED IN';
  @override
  String get staffWelcomeTitle => 'Welcome, staff member';
  @override
  String get staffClearedBody =>
      'You are cleared for citizen requests and ward updates.';
  @override
  String get appAdmin => 'App admin';
  @override
  String get wardOfficerManagement => 'Ward officer management';
  @override
  String get wardOfficerManagementDesc =>
      'Create accounts, suspend or reactivate access, reassign wards and '
      'review the audit trail.';
  @override
  String get todaysQueue => "Today's queue";
  @override
  String get statOpen => 'Open';
  @override
  String get statResolved => 'Resolved';
  @override
  String get statAvgTime => 'Avg time';
  @override
  String get queueRoadRepair => 'Road repair';
  @override
  String get queueRoadRepairMeta => 'Ward 4 · Lakeside Road';
  @override
  String get queueStreetlight => 'Streetlight';
  @override
  String get queueStreetlightMeta => 'Ward 2 · Durbar Marg';
  @override
  String get queueWaste => 'Waste pickup';
  @override
  String get queueWasteMeta => 'Ward 7 · Baneshwor';
  @override
  String get statusPriority => 'Priority';
  @override
  String get statusNew => 'New';
  @override
  String get statusOpen => 'Open';
  @override
  String get signOutOfStaff => 'Sign out';
  @override
  String get staffSignInTitle => 'Staff sign in';
  @override
  String get staffBadgeShort => 'STAFF';
  @override
  String get staffEnterPassword => 'Enter your password';
  @override
  String get staffForgotPassword => 'Forgot password?';
  @override
  String get staffPasswordResetNeedsEmail =>
      'Enter your work email first, then tap Forgot password.';
  @override
  String staffPasswordResetSent(String email) =>
      'If $email has an account, a reset link is on its way. Check that inbox.';
  @override
  String get staffSendCode => 'Send code';
  @override
  String get staffWorkEmail => 'Work email address';
  @override
  String get staffWorkEmailHint => 'you@municipality.gov.np';
  @override
  String get staffMobileNumberHint => '98XXXXXXXX or +977 98XXXXXXXX';
  @override
  String get staffNepaliMobileOnly => 'Nepali mobile numbers only (+977).';
  @override
  String get staffAccessIssued => 'Access is issued by your municipality.';
  @override
  String get staffSetPermanentPassword => 'Set a permanent password';
  @override
  String get staffTemporaryPasswordInstructions =>
      'You are signing in with a temporary password. Please set your new '
      'permanent password to continue.';
  @override
  String get staffNewPassword => 'New password';
  @override
  String get staffChangePassword => 'Change password';
  @override
  String get staffPasswordChanged => 'Your password has been updated.';
  @override
  String get staffPasswordMismatch => 'Both passwords must match.';
  @override
  String get staffPasswordLengthHint => 'At least 6 characters';
  @override
  String get staffPasswordLengthError =>
      'Password must be at least 6 characters';
  @override
  String get staffConfirmNewPassword => 'Confirm new password';
  @override
  String get staffReenterPassword => 'Re-enter your new password';
  @override
  String get staffUpdateAndSignIn => 'Update & sign in';
  @override
  String get staffCancelAndSignOut => 'Cancel & sign out';

  @override
  String get wardOfficersTitle => 'Ward officers';
  @override
  String appAdminSubtitle(String admin) => 'App admin · $admin';
  @override
  String get officersTab => 'Officers';
  @override
  String get auditTrailTab => 'Audit trail';
  @override
  String get searchOfficersHint => 'Search name, email, phone or ward';
  @override
  String get auditSearchHint => 'Search officer, action or reason';
  @override
  String get exportCsv => 'Export CSV';
  @override
  String get exportFailed => 'Could not export the report.';
  @override
  String get allWards => 'All wards';
  @override
  String get allStatuses => 'All statuses';
  @override
  String get totalLabel => 'Total';
  @override
  String get activeLabel => 'Active';
  @override
  String get suspendedLabel => 'Suspended';
  @override
  String officerCount(int count) =>
      count == 1 ? '1 officer' : '$count officers';
  @override
  String get noWardOfficersTitle => 'No ward officers yet';
  @override
  String get noOfficersMatchTitle => 'No officers match';
  @override
  String get noWardOfficersBody =>
      'Create the first officer account to start assigning wards and '
      'tracking admin actions.';
  @override
  String get noOfficersMatchBody =>
      'Try a different search or clear the ward and status filters.';
  @override
  String get clearFilters => 'Clear filters';
  @override
  String get addOfficer => 'Add officer';
  @override
  String get recentActivity => 'Recent activity';
  @override
  String auditEntryCount(int count) =>
      count == 1 ? '1 entry' : '$count entries';
  @override
  String get noAuditEntriesTitle => 'No audit entries yet';
  @override
  String get noAuditEntriesBody =>
      'Create, suspend, reactivate or reassign an officer and the action '
      'will appear here.';
  @override
  String get reassign => 'Reassign';
  @override
  String get accountActive => 'Account active';
  @override
  String get accountSuspended => 'Account suspended';
  @override
  String get auditInfo =>
      'Every admin action is recorded. Add a reason to any entry so the '
      'decision is clear to the next reviewer.';
  @override
  String get addWardOfficerTitle => 'Add ward officer';
  @override
  String get addWardOfficerSubtitle =>
      'Create an account and assign the officer to a ward. '
      'A confirmation email is sent automatically.';
  @override
  String get fullNameExample => 'e.g. Anita Sharma';
  @override
  String get emailAddressLabel => 'Email address';
  @override
  String get emailExample => 'officer@nagarsathi.gov';
  @override
  String get phoneNumberLabel => 'Phone number';
  @override
  String get phoneExample => '+977 98XXXXXXXX';
  @override
  String get assignedWardLabel => 'Assigned ward';
  @override
  String get municipalityLabel => 'Municipality';
  @override
  String get createOfficerLabel => 'Create officer';
  @override
  String get officerEmailExists => 'An officer with this email already exists';
  @override
  String get reassignWardTitle => 'Reassign ward';
  @override
  String reassignWardSubtitle(String name, String ward) =>
      'Move $name from $ward to a new ward.';
  @override
  String get newWardLabel => 'New ward';
  @override
  String get reasonLabel => 'Reason';
  @override
  String get reassignReasonHint => 'e.g. Ward coverage rebalanced';
  @override
  String get updateWardLabel => 'Update ward';
  @override
  String get reassignReasonRequired => 'Enter a reason for reassignment';
  @override
  String get chooseDifferentWard =>
      'Choose a ward different from the current one.';
  @override
  String get addReasonTitle => 'Add a reason';
  @override
  String addReasonSubtitle(String name) => 'Update the audit entry for $name.';
  @override
  String get reasonHint => 'Why did this action happen?';
  @override
  String get saveReasonLabel => 'Save reason';
  @override
  String get reasonRequiredForAction => 'Enter a reason for this action';
  @override
  String get viewAudit => 'View audit';
  @override
  String get addReasonAction => 'Add reason';
  @override
  String get couldNotLoadOfficerData =>
      'Could not load ward officer data. Please try again.';
  @override
  String get couldNotRefreshOfficerData =>
      'Could not refresh ward officer data.';
  @override
  String get couldNotUpdateOfficerStatus =>
      'Could not update the officer status.';
  @override
  String get couldNotReassignOfficer => 'Could not reassign the officer.';
  @override
  String get couldNotUpdateAuditReason => 'Could not update the audit reason.';
  @override
  String auditReasonUpdated(String name) => 'Audit reason updated for $name.';
  @override
  String officerAddedMessage(String name, String ward, String notification) =>
      '$name added to $ward. $notification';
  @override
  String officerStatusChangedMessage(
    String name,
    String status,
    String notification,
  ) => '$name is now $status. $notification';
  @override
  String officerMovedMessage(String name, String ward, String notification) =>
      '$name moved to $ward. $notification';

  @override
  String get errRequired => 'This field is required';
  @override
  String get errEmailOrPhone => 'Enter your email or phone number';
  @override
  String get errInvalidEmailOrPhone => 'Enter a valid email or phone number';
  @override
  String get errName => 'Enter your full name';
  @override
  String get errNameLength => 'Enter a valid name';
  @override
  String get errEmail => 'Enter your email address';
  @override
  String get errInvalidEmail => 'Enter a valid email address';
  @override
  String get errPhone => 'Enter your phone number';
  @override
  String get errInvalidPhone => 'Enter a valid phone number';
  @override
  String get errNepaliPhone => 'Enter a valid Nepali mobile number';
  @override
  String get errPasswordLength => 'Password must be at least 8 characters';
  @override
  String get errPasswordMatch => 'Passwords do not match';
  @override
  String get errOtpFormat => 'Enter the 6-digit code';
  @override
  String get errOtpWrong => 'That code is incorrect.';
  @override
  String get errOtpExpired => 'That code has expired. Request a new one.';
  @override
  String get errNetwork => 'Check your internet connection and try again.';
  @override
  String get errTimeout => 'Request timed out. Please try again.';
  @override
  String get errTooManyAttempts => 'Too many attempts. Please try again later.';
  @override
  String get errUnknown => 'Something went wrong. Please try again.';

  @override
  String get updateRequired => 'Update required';
  @override
  String get updateAvailable => 'Update available';
  @override
  String get whatsNew => "What's new";
  @override
  String get holdToCancel => 'Press and hold outside to dismiss';
  @override
  String get downloadingUpdate => 'Downloading update…';
  @override
  String get keepAppOpen => 'Keep NagarSathi open';
  @override
  String get useWifi => 'Use Wi-Fi if you can';

  @override
  String get languageCode => 'en';

  @override
  String get wardZoneManagement => 'Ward zones';
  @override
  String get wardZoneManagementDesc =>
      'Upload KMC or LMC ward boundaries and validate them before activation.';
  @override
  String get deleteCitizenAccount => 'Delete citizen account';
  @override
  String get deleteCitizenAccountDesc =>
      'Remove a citizen with their reports, comments and photos.';
  @override
  String get deleteCitizenAccountWarning =>
      'This permanently deletes the sign-in account, profile, reports, '
      'comments, likes and uploaded photos. It cannot be undone.';
  @override
  String get deleteCitizenAccountHint => 'Citizen email or Firebase uid';
  @override
  String get deleteCitizenConfirm => 'Delete permanently';
  @override
  String get deleteCitizenDone => 'Citizen account and reports deleted.';
  @override
  String get deleteCitizenFailed =>
      'Could not delete that citizen account. Please try again.';
  @override
  String get deleteFeedPost => 'Delete feed post';
  @override
  String get deleteFeedPostDesc =>
      'Remove one report from the feed with its comments and photos.';
  @override
  String get deleteFeedPostWarning =>
      'This permanently deletes the feed post, its comments and its uploaded '
      'photos. It cannot be undone.';
  @override
  String get deleteFeedPostHint => 'Tracking code or report ID';
  @override
  String get deleteFeedPostConfirm => 'Delete permanently';
  @override
  String get deleteFeedPostDone => 'Feed post deleted.';
  @override
  String get deleteFeedPostFailed =>
      'Could not delete that feed post. Please try again.';
  @override
  String get wardZonesTitle => 'Ward zones';
  @override
  String get wardZonesSubtitle =>
      'Upload a GeoJSON or KML file for one municipality. Boundaries are '
      'checked for malformed rings, overlaps and gaps before activation, and '
      'citizens pick up the new wards immediately.';
  @override
  String get wardZoneUpload => 'Upload GeoJSON / KML';
  @override
  String get wardZoneClear => 'Deactivate boundaries';
  @override
  String get wardZoneClearConfirm =>
      'Citizens will no longer resolve a ward from the map until new '
      'boundaries are activated. Existing reports are not changed.';
  @override
  String get wardZoneActivate => 'Activate boundaries';
  @override
  String get wardZoneNone =>
      'No boundaries are active for this municipality yet. Upload a file to '
      'start routing reports by ward polygon.';
  @override
  String get wardZoneIssues => 'Fix these before activating';
  @override
  String get wardZoneReady => 'Ready to activate';
  @override
  String get wardZoneMapTitle => 'Boundary preview';
  @override
  String get wardZoneListTitle => 'Wards in this set';
  @override
  String get wardZoneValidationFailed =>
      'Could not update the ward boundaries. Check your connection and '
      'try again.';
  @override
  String get wardZoneFileError =>
      'Could not read that file. Choose a GeoJSON or KML file and try again.';
  @override
  String get wardZoneCleared => 'Ward boundaries deactivated.';
  @override
  String wardZoneReadyBody(int count) =>
      '$count ward boundaries passed validation.';
  @override
  String wardZoneActiveSummary(int version, int count) =>
      'v$version · $count active';
  @override
  String wardZoneActivated(int version) =>
      'Ward boundaries activated (version $version). Citizens now use them.';
  @override
  String wardZoneArea(String area) => '$area km²';
  @override
  String wardZonePoints(int points) => '$points points';
  @override
  String get wardZoneAllWards => 'All wards';
  @override
  String get wardZoneFitAll => 'Fit all';
  @override
  String get wardZoneFullscreen => 'Expand map';
  @override
  String get wardZoneInspectHint =>
      'Tap a ward below or on the map to zoom to its boundary.';
  @override
  String get wardZoneInspecting => 'Focused';
  @override
  String wardZoneRings(int count) =>
      count == 1 ? '$count polygon' : '$count polygons';

  @override
  String get categoryManagement => 'Issue categories';
  @override
  String get categoryManagementDesc =>
      'Add, rename or deactivate the subcategories under each ward desk.';
  @override
  String get categoryManagementTitle => 'Issue categories';
  @override
  String get categoryManagementSubtitle =>
      'Categories have two levels: a ward desk and the subcategories under it. '
      'Changes reach open citizen apps immediately.';
  @override
  String get categoryAdd => 'Add category';
  @override
  String get categoryRename => 'Rename category';
  @override
  String get categoryNameEn => 'English name';
  @override
  String get categoryNameNe => 'Nepali name';
  @override
  String get categoryDesk => 'Ward desk';
  @override
  String get categoryIcon => 'Icon';
  @override
  String get categoryInactive => 'Inactive';
  @override
  String get categoryBuiltIn => 'Built-in';
  @override
  String get categoryReset => 'Restore built-in categories';
  @override
  String get categoryResetConfirm =>
      'The built-in subcategories become active again and any added '
      'subcategories are removed from the catalogue. Reports already filed '
      'keep their category.';
  @override
  String get categorySaved => 'Category catalogue saved.';
  @override
  String get categorySaveFailed =>
      'Could not save the catalogue. Check your connection and try again.';
  @override
  String get categoryNoItems => 'No categories yet. Add the first one.';
  @override
  String get categorySubcategories => 'Subcategories';
  @override
  String get categoryAddSubcategory => 'Add subcategory';
  @override
  String get categoryRenameSubcategory => 'Rename subcategory';
  @override
  String get categoryNoSubcategories =>
      'No subcategories under this group yet.';
  @override
  String get categoryGroupOff => 'Group off';

  // ── Municipality dashboard ────────────────────────────────────────────────
  @override
  String get muniDashboardTitle => 'Municipality dashboard';
  @override
  String get muniOverview => 'Municipality overview';
  @override
  String get muniSummaryTotal => 'Total reports';
  @override
  String get muniSummaryEscalated => 'Escalated';
  @override
  String get muniSummaryReopened => 'Re-opened';
  @override
  String get muniSummaryOpen => 'Open';
  @override
  String get muniSummaryResolved => 'Resolved';
  @override
  String get muniQuickActions => 'Quick actions';
  @override
  String get muniQuickEscalated => 'Escalated reports';
  @override
  String get muniQuickReopened => 'Re-opened reports';
  @override
  String get muniReportsByWard => 'Reports by ward';
  @override
  String get muniNoReportsYet => 'No reports in this municipality yet.';
  @override
  String get muniReportsTitle => 'Reports';
  @override
  String get muniReportsSubtitle => 'All wards in your municipality';
  @override
  String get muniEscalatedTitle => 'Escalated';
  @override
  String get muniEscalatedSubtitle => 'Reports sent up by wards';
  @override
  String get muniSearchHint => 'Search code, description or ward';
  @override
  String get muniSortLabel => 'Sort';
  @override
  String get muniSortOldest => 'Oldest waiting';
  @override
  String get muniSortNewest => 'Newest';
  @override
  String get muniSortPriority => 'Priority';
  @override
  String get muniSortWard => 'Ward';
  @override
  String get muniFilterAll => 'All';
  @override
  String get muniFilterStatusAll => 'All statuses';
  @override
  String get muniFilterEscalated => 'Escalated';
  @override
  String get muniFilterReopened => 'Re-opened';
  @override
  String get muniFilterOpen => 'Open';
  @override
  String get muniFilterResolved => 'Resolved';
  @override
  String get muniFilterWard => 'Ward';
  @override
  String get muniFilterAllWards => 'All wards';
  @override
  String get muniFilterCategory => 'Category';
  @override
  String get muniFilterAllCategories => 'All categories';
  @override
  String get muniFilterPriority => 'Priority';
  @override
  String get muniFilterAllPriorities => 'All priorities';
  @override
  String get muniFilterDate => 'Date range';
  @override
  String get muniFilterAnyDate => 'Any date';
  @override
  String get muniClearFilters => 'Clear filters';
  @override
  String get muniNoMatch => 'No reports match these filters';
  @override
  String get muniNoMatchHint =>
      'Change or clear the filters to see more reports.';
  @override
  String get muniLoadError => 'Could not load municipality reports.';
  @override
  String get muniRetry => 'Retry';
  @override
  String get muniNothingEscalated => 'Nothing escalated right now';
  @override
  String get muniNothingEscalatedHint =>
      'When a ward escalates a re-opened report, it appears here.';
  @override
  String get muniView => 'View';
  @override
  String get muniBadgeEscalated => 'Escalated';
  @override
  String get muniBadgeReopened => 'Re-opened';
  @override
  String get muniBadgeReinspection => 'Re-inspection';
  @override
  String get muniSlaOverdue => 'SLA overdue';
  @override
  String get muniSlaOnTrack => 'SLA on track';
  @override
  String get muniSlaDone => 'SLA closed';
  @override
  String get muniCaseTitle => 'Report details';
  @override
  String get muniOriginalIssue => 'Original issue';
  @override
  String get muniCitizenReopen => 'Citizen re-open';
  @override
  String get muniCitizenNote => 'Citizen note';
  @override
  String get muniWardResolution => 'Ward resolution';
  @override
  String get muniResolutionNote => 'Resolution note';
  @override
  String get muniEscalation => 'Escalation';
  @override
  String get muniEscalationReason => 'Reason';
  @override
  String get muniEscalationNote => 'Note';
  @override
  String get muniOfficerResponse => 'Ward reply';
  @override
  String get muniWardOfficer => 'Ward officer';
  @override
  String get muniProgressNotes => 'Updates';
  @override
  String get muniNoUpdates => 'No updates yet.';
  @override
  String get muniViewTimeline => 'View timeline';
  @override
  String get muniAddNote => 'Add note for ward';
  @override
  String get muniAddNoteHint => 'Write a note or instruction for the ward';
  @override
  String get muniSendNote => 'Send note';
  @override
  String get muniNoteSent => 'Note sent to the ward.';
  @override
  String get muniCloseReport => 'Close report';
  @override
  String get muniCloseReportHint => 'Write the reason for closing this report';
  @override
  String get muniClosed => 'Report closed. The citizen was told.';
  @override
  String get muniReassign => 'Reassign ward';
  @override
  String get muniReassignHint => 'Choose the new ward';
  @override
  String get muniReassignNoteHint => 'Write a note for the new ward';
  @override
  String get muniReassignConfirm => 'Move report';
  @override
  String get muniReassigned => 'Report moved to another ward.';
  @override
  String get muniActionFailed => 'Could not save. Try again.';
  @override
  String get muniNoteTooShort => 'Write at least 5 characters.';
  @override
  String get muniProfileTitle => 'Profile';
  @override
  String get muniAccountSection => 'Account';
  @override
  String get muniAccessLevel => 'Access level';
  @override
  String get muniAccessValue => 'Municipality';
  @override
  String get muniMunicipalityLabel => 'Municipality';
  @override
  String get muniSignedIn => 'Signed in';
  @override
  String get muniSignOut => 'Sign out';
  @override
  String get muniPickWard => 'Choose a ward';
  @override
  String get muniStatusUnderReview => 'Under review';
  @override
  String get muniStatusAccepted => 'Accepted';
  @override
  String get muniStatusAssigned => 'Assigned';
  @override
  String get muniStatusRejected => 'Rejected';
  @override
  String get muniStatusAwaiting => 'Awaiting approval';
  @override
  String muniNewEscalations(int count) => count == 1
      ? '1 new escalation from a ward'
      : '$count new escalations from wards';
  @override
  String muniEscalatedSection(int count) =>
      'Escalated to municipality ($count)';
  @override
  String muniReopenedSection(int count) => 'Re-opened reports ($count)';
  @override
  String muniWaitingFor(String age) => 'Waiting $age';
  @override
  String muniWardLabel(int ward) => 'Ward $ward';
}

/// Nepali (देवनागरी) implementation of [AppStrings].
class NepaliStrings extends AppStrings {
  const NepaliStrings();
  static const NepaliStrings instance = NepaliStrings();

  @override
  String get appName => 'नगरसाथी';
  @override
  String get cancel => 'रद्द गर्नुहोस्';
  @override
  String get reportCancelTitle => 'यो रिपोर्ट रद्द गर्ने हो?';
  @override
  String get reportCancelMessage => 'यो फारममा भर्नुभएको सबै जानकारी हटाइनेछ।';
  @override
  String get reportKeepEditing => 'सम्पादन जारी राख्नुहोस्';
  @override
  String get reportDiscard => 'रद्द गर्नुहोस्';
  @override
  String get confirm => 'पुष्टि गर्नुहोस्';
  @override
  String get save => 'बचत गर्नुहोस्';
  @override
  String get retry => 'पुन: प्रयास गर्नुहोस्';
  @override
  String get back => 'पछाडि';
  @override
  String get close => 'बन्द गर्नुहोस्';
  @override
  String get continueText => 'अगाडि बढ्नुहोस्';
  @override
  String get updateNow => 'अहिले अपडेट गर्नुहोस्';
  @override
  String get comingSoon => 'यो सुविधा छिट्टै उपलब्ध हुनेछ।';
  @override
  String get orText => 'वा';
  @override
  String get optional => 'ऐच्छिक';
  @override
  String get success => 'सफल भयो';

  @override
  String get signIn => 'साइन इन गर्नुहोस्';
  @override
  String get signUp => 'साइन अप गर्नुहोस्';
  @override
  String get forgotPassword => 'पासवर्ड बिर्सनुभयो?';
  @override
  String get createAccount => 'नयाँ खाता खोल्नुहोस्';
  @override
  String get welcomeBack => 'पुन: स्वागत छ';
  @override
  String get emailOrPhone => 'इमेल वा फोन नम्बर';
  @override
  String get email => 'इमेल';
  @override
  String get phone => 'फोन';
  @override
  String get fullName => 'पूरा नाम';
  @override
  String get password => 'पासवर्ड';
  @override
  String get confirmPassword => 'पासवर्ड पुष्टि गर्नुहोस्';
  @override
  String get enterCode => '६ अंकको कोड राख्नुहोस्';
  @override
  String get sendCode => 'प्रमाणीकरण कोड पठाउनुहोस्';
  @override
  String get resendCode => 'कोड पुनः पठाउनुहोस्';
  @override
  String get rememberMe => 'यो डिभाइसमा मलाई सम्झिराख्नुहोस्';
  @override
  String get continueWithGoogle => 'गुगलबाट जारी राख्नुहोस्';
  @override
  String get continueWithFacebook => 'फेसबुकबाट जारी राख्नुहोस्';
  @override
  String get dontHaveAccount => 'खाता छैन?';
  @override
  String get alreadyHaveAccount => 'पहिले नै खाता छ?';
  @override
  String get staffPortal => 'कर्मचारी पोर्टल';
  @override
  String get citizenPortal => 'नागरिक साइन इन';
  @override
  String get staffWorkspace => 'कर्मचारी कार्यक्षेत्र';
  @override
  String get staffBadge => 'नगरपालिका कर्मचारी';
  @override
  String get tryAnotherWay => 'अर्को तरिकाबाट साइन इन गर्नुहोस्';
  @override
  String get usePassword => 'पासवर्ड प्रयोग गर्नुहोस्';
  @override
  @override
  String get termsDisclaimer =>
      'अगाडि बढेर तपाईं नगरसाथीका सर्तहरू र गोपनीयता नीतिमा सहमत हुनुहुन्छ।';
  @override
  String get resetPasswordTitle => 'पासवर्ड रिसेट गर्नुहोस्';
  @override
  String get sendResetLink => 'रिसेट निर्देशन पठाउनुहोस्';
  @override
  String get newToNagarSathi => 'नगरसाथीमा नयाँ हुनुहुन्छ?';
  @override
  String get areYouStaff => 'तपाईं नगरपालिका कर्मचारी हुनुहुन्छ? ';
  @override
  String get changeIdentifier => 'बदल्नुहोस्';
  @override
  String get verifyAndSignIn => 'प्रमाणीकरण गरी साइन इन गर्नुहोस्';
  @override
  String get emailOrPhoneHint => 'इमेल वा ९८XXXXXXXX';
  @override
  String get passwordHint => 'आफ्नो पासवर्ड राख्नुहोस्';
  @override
  String get otpHint => '६-अंकको कोड';
  @override
  String get noAccountFoundBanner => 'यो इमेलबाट कुनै खाता भेटिएन।';
  @override
  String get phoneOtpSoon =>
      'साइन इन गर्न इमेल प्रयोग गर्नुहोस्। फोन OTP छिट्टै आउनेछ।';
  @override
  String get verificationCode => 'प्रमाणीकरण कोड';
  @override
  @override
  String get passwordMethodSubtitle => 'आफ्नो खाताको पासवर्ड राख्नुहोस्';
  @override
  String get googleSignInSubtitle => 'आफ्नो Google खाताबाट साइन इन गर्नुहोस्';
  @override
  String get facebookSignInSubtitle =>
      'आफ्नो Facebook खाताबाट साइन इन गर्नुहोस्';
  @override
  String get emailSignInLink => 'इमेल लिङ्कबाट साइन इन गर्नुहोस्';
  @override
  String get emailSignInLinkSubtitle =>
      'तपाईंको इनबक्समा सुरक्षित साइन-इन लिङ्क पठाउनुहोस्';
  @override
  String get emailSignInLinkFailure =>
      'साइन-इन लिङ्क पठाउन सकिएन। कृपया फेरि प्रयास गर्नुहोस्।';
  @override
  String emailSignInLinkSent(String email) =>
      '$email मा साइन-इन लिङ्क पठाइयो। साइन इन गर्न यही डिभाइसमा खोल्नुहोस्।';
  @override
  String get emailSignInLinkEnterEmail =>
      'यो साइन-इन लिङ्क प्राप्त गर्ने इमेल ठेगाना राख्नुहोस्।';
  @override
  String get credentialHelp =>
      'पासवर्ड गलत छ वा Google/Facebook बाट खाता खोल्नुभएको हो? तलको “अर्को तरिकाबाट साइन इन गर्नुहोस्” छान्नुहोस् वा पासवर्ड रिसेट लिङ्क पठाउनुहोस्।';
  @override
  String get orContinueWith => 'वा यसबाट जारी राख्नुहोस्';
  @override
  String get firebaseNoResponse =>
      'Firebase बाट जवाफ आएन। इन्टरनेट जाँचेर फेरि प्रयास गर्नुहोस्।';
  @override
  String get signInFailure => 'साइन इन पूरा भएन। कृपया फेरि प्रयास गर्नुहोस्।';
  @override
  String get sendCodeFailure => 'कोड पठाउन सकिएन। कृपया फेरि प्रयास गर्नुहोस्।';
  @override
  String get facebookSignInFailure =>
      'Facebook साइन इन असफल भयो। कृपया फेरि प्रयास गर्नुहोस्।';
  @override
  String get switchToLightMode => 'उज्यालो मोडमा बदल्नुहोस्';
  @override
  String get switchToDarkMode => 'गाढा मोडमा बदल्नुहोस्';
  @override
  String continueAs(String name) => '$name को रूपमा जारी राख्नुहोस्';
  @override
  String chooseSignInMethodFor(String identifier) =>
      '$identifier मा साइन इन गर्ने तरिका छान्नुहोस्:';
  @override
  String verificationCodeSent(String email) =>
      '$email मा प्रमाणीकरण कोड पठाइयो';
  @override
  String passwordResetLinkSent(String email) =>
      '$email मा पासवर्ड रिसेट लिङ्क पठाइयो';
  @override
  String passwordResetSentCheckInbox(String email) =>
      '$email मा रिसेट लिङ्क पठाइयो। इनबक्स हेर्नुहोस्।';
  @override
  String get emailLinkAction => 'इमेल लिङ्क';
  @override
  String get editEmail => 'बदल्नुहोस्';
  @override
  String resendIn(int seconds) =>
      '${AppLocale.ne.formatDigits(seconds.toString())} सेकेन्डमा पुनः पठाउनुहोस्';
  @override
  String stepOfTotal(int step, int total) =>
      '${AppLocale.ne.formatDigits(step.toString())} / ${AppLocale.ne.formatDigits(total.toString())}';
  @override
  String otpSentNotice(String email) =>
      '$email मा ६-अंकको कोड पठाइएको छ। यो ५ मिनेटमा समाप्त हुन्छ।';
  @override
  String get pwdRuleLength => 'कम्तिमा ८ अक्षर';
  @override
  String get pwdRuleNumber => 'एउटा अंक (०–९)';
  @override
  String get pwdRuleSymbolOrUpper => 'ठूलो अक्षर वा चिन्ह';
  @override
  String get pwdStrengthWeak => 'धेरै छोटो';
  @override
  String get pwdStrengthFair => 'सामान्य';
  @override
  String get pwdStrengthGood => 'राम्रो';
  @override
  String get pwdStrengthStrong => 'बलियो';
  @override
  String get signUpPhoneHelper =>
      'अत्यावश्यक वडा सूचनाका लागि मात्र प्रयोग गरिनेछ।';
  @override
  String get acceptTermsNotice => 'अगाडि बढ्न सर्तहरू स्वीकार गर्नुहोस्।';
  @override
  String get agreeToTermsPrefix => 'म ';
  @override
  String get termsOfServiceLabel => 'सेवाका सर्तहरू';
  @override
  String get andLabel => ' र ';
  @override
  String get privacyPolicyLabel => 'गोपनीयता नीति';
  @override
  String get profileSetupTitle => 'आफ्नो प्रोफाइल पूरा गर्नुहोस्';
  @override
  String get profileSetupSubtitle =>
      'अब नाम र एउटा अद्वितीय प्रयोगकर्ता नाम मात्र बाँकी छ।';
  @override
  String get username => 'प्रयोगकर्ता नाम';
  @override
  String get usernameHint => 'जस्तै: sita_sharma';
  @override
  String get usernameHelper =>
      'अरू नागरिकले यही देख्छन्। यो अद्वितीय हुनुपर्छ।';
  @override
  String get profileSetupSave => 'सुरक्षित गरी अगाडि बढ्नुहोस्';
  @override
  String get profileSetupSignOut => 'साइन आउट';
  @override
  String get rememberMeHelper =>
      'साइन इन रहिरहनुहोस्, अर्को पटक पासवर्ड लेख्नु पर्दैन।';
  @override
  String get errUsername => 'प्रयोगकर्ता नाम लेख्नुहोस्।';
  @override
  String get errUsernameLength =>
      '${AppLocale.ne.formatDigits('3')}–${AppLocale.ne.formatDigits('20')} अक्षर प्रयोग गर्नुहोस्।';
  @override
  String get errUsernameFormat =>
      'पहिलो अक्षर अंग्रेजी अक्षर हुनुपर्छ; अक्षर, अंक, बिन्दु वा अन्डरस्कोर मात्र।';
  @override
  String get usernameTaken =>
      'यो प्रयोगकर्ता नाम पहिले नै लिइसकिएको छ। अर्को प्रयास गर्नुहोस्।';
  @override
  String get editProfile => 'प्रोफाइल सम्पादन';
  @override
  String get shareProfile => 'प्रोफाइल साझा गर्नुहोस्';
  @override
  String get avatarColor => 'अवतार रंग';
  @override
  String get verifyEmailTitle => 'आफ्नो इमेल प्रमाणित गर्नुहोस्';
  @override
  String get verifyEmailBody =>
      'अगाडि बढ्नुअघि यो इमेल ठेगाना प्रमाणित गर्नुहोस्। तपाईंको खाताको इमेलमा ६-अंकको कोड पठाइनेछ।';
  @override
  String get verifyEmailAction => 'प्रमाणित गरी जारी राख्नुहोस्';
  @override
  String get verifyEmailDone => 'इमेल प्रमाणित भयो। स्वागत छ!';
  @override
  String get profileReports => 'रिपोर्टहरू';
  @override
  String get profileWard => 'वडा';
  @override
  String get profileSince => 'देखि';
  @override
  String get profileActivity => 'नागरिक गतिविधि';
  @override
  String get profileActivityEmptyTitle => 'अहिलेसम्म कुनै रिपोर्ट छैन';
  @override
  String get profileActivityEmptyBody =>
      'तपाईंले दर्ता गर्नुभएका समस्या र तिनको अवस्था यहाँ देखिनेछ।';
  @override
  String get myReports => 'मेरा रिपोर्टहरू';
  @override
  String get myReportsFilterAll => 'सबै';
  @override
  String get myReportsFilterActive => 'सक्रिय';
  @override
  String get myReportsFilterResolved => 'समाधान भएको';
  @override
  String get myReportsFilterClosed => 'बन्द';
  @override
  String get myReportsSort => 'क्रम';
  @override
  String get myReportsSortNewest => 'नयाँ पहिले';
  @override
  String get myReportsSortOldest => 'पुरानो पहिले';
  @override
  String get myReportsSortUpdated => 'हालै अद्यावधिक';
  @override
  String get myReportsEmpty => 'यो सूचीमा कुनै रिपोर्ट छैन।';
  @override
  String profileCitizenSince(String year) => '$year देखि नागरिक';
  @override
  String get profileEditTitle => 'प्रोफाइल सम्पादन';
  @override
  String get profileSaved => 'प्रोफाइल अद्यावधिक भयो।';
  @override
  String get profileLinkCopied => 'प्रोफाइल लिंक कपी भयो।';
  @override
  String usernameLocked(String days) =>
      '$days दिनपछि प्रयोगकर्ता नाम फेरि परिवर्तन गर्न सक्नुहुन्छ।';
  @override
  String get usernameChangeReady =>
      'अब प्रयोगकर्ता नाम परिवर्तन गर्न सक्नुहुन्छ।';
  @override
  String get chooseWardTitle => 'आफ्नो वडा छान्नुहोस्';
  @override
  String get chooseWardSubtitle =>
      'यो स्थानबाट वडा पढ्न सकिएन। तलबाट छान्नुहोस्, हामी सुरक्षित गर्नेछौं।';
  @override
  String get saveWard => 'वडा सुरक्षित गर्नुहोस्';

  @override
  String get mascotDefaultLogin =>
      'नमस्ते साथी! समस्या दर्ता गर्न र प्रगति हेर्न साइन इन गर्नुहोस्।';
  @override
  String get mascotDefaultSignUp =>
      'आफ्नो नगरलाई सुन्दर बनाउन नगरसाथीमा जोडिनुहोस्।';
  @override
  String get mascotPasswordPrompt =>
      'कम्तिमा ८ अक्षरहरू। म हेर्दिनँ, ढुक्क हुनुहोस्!';
  @override
  String get mascotForgotPrompt =>
      'बिर्सनुभयो? केही छैन, सबैलाई बिर्सने बानी हुन्छ।';
  @override
  String get mascotForgotSent => 'पठाइयो! एकैछिनमा आफ्नो इनबक्स हेर्नुहोस्।';
  @override
  String get mascotForgotFocused => 'इमेल वा फोन — जे भए पनि हुन्छ।';
  @override
  String get mascotStepYourDetails =>
      'इमेल र तपाईंलाई मात्र थाहा हुने पासवर्डबाट सुरु गर्नुहोस्।';
  @override
  String get mascotStepSecure =>
      'आफ्नो खाता सुरक्षित गर्न बलियो पासवर्ड राख्नुहोस्।';
  @override
  String get mascotStepVerify =>
      'तपाईंको इमेलमा पठाइएको ६ अंकको कोड राख्नुहोस्।';
  @override
  String get mascotAllSet => 'सबै तयार भयो! नगरसाथीमा स्वागत छ।';
  @override
  String get mascotTryAgain => 'विवरण जाँचेर फेरि प्रयास गर्नुहोस्।';
  @override
  String get mascotGoogleLoading => 'गुगल खुल्दैछ… आफ्नो खाता छान्नुहोस्।';
  @override
  String get mascotCreatingAccount => 'तपाईंको नागरिक खाता बनाइँदैछ…';
  @override
  String get mascotLoginReady => 'नमस्ते! तपाईं तयार भएपछि सुरु गरौँ।';
  @override
  String get mascotEmailSpotted => 'इमेल भेटियो। राम्रो छ!';
  @override
  String get mascotPhoneSpotted => 'फोन नम्बर भेटियो। राम्रो छ!';
  @override
  String get mascotTypeEither => 'इमेल वा फोन नम्बर लेख्नुहोस् — म मिलाउनेछु।';
  @override
  String get mascotCheckingAccount => 'खाता जाँच्दैछ…';
  @override
  String get mascotVerifyingCode => 'कोड प्रमाणीकरण हुँदैछ…';
  @override
  String get mascotCheckingDetails => 'विवरण जाँच्दैछ…';
  @override
  String get mascotEnterPassword => 'साइन इन गर्न आफ्नो पासवर्ड राख्नुहोस्।';
  @override
  String get mascotPasswordPrivate =>
      'तपाईंको पासवर्ड गोप्य रहन्छ। ढुक्क हुनुहोस्।';
  @override
  String get mascotAccountNotFound => 'यो इमेलबाट कुनै खाता भेटिएन।';
  @override
  String get mascotOpeningGoogle => 'गुगल खुल्दैछ… आफ्नो खाता छान्नुहोस्।';
  @override
  String get mascotOpeningFacebook => 'फेसबुक खुल्दैछ… केही क्षण पर्खनुहोस्।';
  @override
  String get mascotOpeningCity => 'पुन: स्वागत छ! तपाईंको नगर खुल्दैछ…';

  @override
  String greeting(String name) => 'नमस्ते, $name';
  @override
  String get goodMorning => 'शुभ प्रभात';
  @override
  String get goodAfternoon => 'शुभ दिउँसो';
  @override
  String get goodEvening => 'शुभ साँझ';
  @override
  String get setYourLocation => 'आफ्नो स्थान छान्नुहोस्';
  @override
  String get locating => 'स्थान खोजिँदैछ…';
  @override
  String get reportHeroTitle => 'तपाईंको नगरमा समस्या देख्नुभयो?';
  @override
  String get reportHeroSubtitle =>
      'खाल्डाखुल्डी, फोहोर, पानी चुहावट तत्काल दर्ता गर्नुहोस् र समाधान ट्र्याक गर्नुहोस्।';
  @override
  String get reportNow => 'समस्या दर्ता गर्नुहोस्';
  @override
  String get reportInOneTap => 'एकै ट्यापमा रिपोर्ट गर्नुहोस्';
  @override
  String get aroundYou => 'तपाईंको वरिपरि';
  @override
  String get aroundWardTitle => 'तपाईंको वार्ड वरिपरि';
  @override
  String get aroundWardEmpty => 'तपाईंको वार्डमा हाल कुनै रिपोर्ट छैन।';
  @override
  String get aroundWardNoWard =>
      'त्यहाँका रिपोर्ट हेर्न प्रोफाइलमा आफ्नो वार्ड सेट गर्नुहोस्।';
  @override
  String get aroundWardSubtitle =>
      'तपाईंको वार्डमा दर्ता भएका सबै रिपोर्ट र तिनको अवस्था।';
  @override
  String get seeAll => 'सबै हेर्नुहोस्';
  @override
  String get noReportsYet => 'तपाईंको क्षेत्रमा हाल कुनै रिपोर्ट छैन।';
  @override
  String get yourWard => 'तपाईंको वार्ड';
  @override
  String get wardReports => 'वडा रिपोर्ट';
  @override
  String get yourWardMunicipality => 'तपाईंको वडा, तपाईंको नगरपालिका';
  @override
  String get yourWardInfo => 'तपाईंको वडा';
  @override
  String get yourMunicipalityInfo => 'तपाईंको नगरपालिका';
  @override
  String get wardProfile => 'वडा प्रोफाइल';
  @override
  String get municipalityProfile => 'नगरपालिका प्रोफाइल';
  @override
  String get services => 'सेवाहरू';
  @override
  String get wardInfoSubtitle => 'पदाधिकारी, कार्यालय र वडा समिति';
  @override
  String get municipalityInfoSubtitle => 'प्रमुख, कार्यालय र सबै वडा';
  @override
  String get officialInfoLoadFailed => 'आधिकारिक विवरण लोड हुन सकेन।';
  @override
  String get officialInfoSaved => 'सुरक्षित भयो';
  @override
  String get officialInfoSaveFailed =>
      'सुरक्षित हुन सकेन। इन्टरनेट जाँच्नुहोस्।';
  @override
  String get officialInfoEditor => 'वडा तथा नगरपालिका विवरण';
  @override
  String get officialInfoEditorDesc =>
      'पदाधिकारी, कार्यालय सम्पर्क, फोटो, बजेट र सूचना सम्पादन गर्नुहोस्। परिवर्तन Firestore बाट लागू हुन्छ।';
  @override
  String wardTitle(int number) => 'वडा नं. $number';
  @override
  String wardCountLabel(int count) => '$count वडा';
  @override
  String get wardOffice => 'वडा कार्यालय';
  @override
  String get wardChairperson => 'वडा अध्यक्ष';
  @override
  String get party => 'दल';
  @override
  String get wardCommittee => 'वडा समिति';
  @override
  String get wardCommitteeMembers => 'वडा समिति सदस्यहरू';
  @override
  String get officeAddress => 'कार्यालय ठेगाना';
  @override
  String get officePhone => 'कार्यालय फोन';
  @override
  String get officeEmail => 'कार्यालय इमेल';
  @override
  String get officeHours => 'कार्यालय समय';
  @override
  String get officeWebsite => 'वेबसाइट';
  @override
  String get population => 'जनसंख्या';
  @override
  String get area => 'क्षेत्रफल';
  @override
  String get landmarks => 'स्थलचिन्ह';
  @override
  String get notices => 'सूचनाहरू';
  @override
  String get budgetAndProjects => 'बजेट तथा आयोजना';
  @override
  String get annualBudget => 'वार्षिक बजेट';
  @override
  String get projectsAndPlans => 'आयोजना तथा योजना';
  @override
  String get mapAndDirections => 'नक्सा तथा दिशा';
  @override
  String get viewOnMap => 'नक्सामा हेर्नुहोस्';
  @override
  String get getDirections => 'बाटो देखाउनुहोस्';
  @override
  String get sourceAndUpdated => 'स्रोत तथा अन्तिम अद्यावधिक';
  @override
  String get officialSource => 'आधिकारिक स्रोत';
  @override
  String get lastUpdated => 'अन्तिम अद्यावधिक';
  @override
  String get keyOfficials => 'प्रमुख पदाधिकारी';
  @override
  String get municipalityOffice => 'नगरपालिका कार्यालय';
  @override
  String get departments => 'विभागहरू';
  @override
  String get allWardsTitle => 'सबै वडा';
  @override
  String get wards => 'वडा';
  @override
  String get yourReports => 'तपाईंका रिपोर्ट';
  @override
  String get yourReportsEmpty =>
      'तपाईंले अहिलेसम्म कुनै रिपोर्ट दर्ता गर्नुभएको छैन।';
  @override
  String get yourReportsEmptyAction => 'पहिलो रिपोर्ट दर्ता गर्नुहोस्';
  @override
  String get categoryPothole => 'सडक खाल्डो';
  @override
  String get categoryWaste => 'फोहोरमैला';
  @override
  String get categoryStreetlight => 'सडक बत्ती';
  @override
  String get categoryWater => 'पानी चुहावट';
  @override
  String get categorySewer => 'ढल निकास';
  @override
  String get categoryTree => 'ढलेको रुख';
  @override
  String get navHome => 'गृहपृष्ठ';
  @override
  String get navFeed => 'फिड';
  @override
  String get navReports => 'मेरो रिपोर्ट';
  @override
  String get navPriority => 'प्राथमिकता';
  @override
  String get navNotifications => 'सूचनाहरू';
  @override
  String get navProfile => 'प्रोफाइल';
  @override
  String get navProgress => 'प्रगति';
  @override
  String get staffWardReports => 'वडा रिपोर्ट';
  @override
  String get staffProgress => 'प्रगति';
  @override
  String get staffWardLabel => 'वडा ४ · लेकसाइड';
  @override
  List<String> get staffTips => const [
    'तपाईंको वडा कार्यसूची एक ट्यापमै।',
    'छिमेकीले रिपोर्ट गरेका समस्या समाधान गर्नुहोस्।',
    'आजै वडाको प्रगति अघि बढाउनुहोस्।',
  ];
  @override
  String get staffWardSnapshot => 'वडा सारांश';
  @override
  String get staffWardClear => 'केही बाँकी छैन — तपाईंको वडा सफा छ।';
  @override
  String get staffAssignedWard => 'तोकिएको वडा';
  @override
  String get staffUpdateQueue => 'वडा कार्यसूची हेर्नुहोस्';
  @override
  String get staffProfileTitle => 'कर्मचारी प्रोफाइल';
  @override
  String get staffAccessLevel => 'पहुँच स्तर';
  @override
  String get superAdminBadge => 'सुपर एडमिन';
  @override
  String get superAdminConsole => 'सुपर एडमिन कन्सोल';
  @override
  String get superAdminSubtitle =>
      'वडा अधिकृत बनाउनुहोस् र अडिट रेकर्डमा नजर राख्नुहोस्।';
  @override
  String get createWardOfficer => 'वडा अधिकृत बनाउनुहोस्';
  @override
  String get openAuditTrail => 'अडिट रेकर्ड खोल्नुहोस्';
  @override
  String get officersLabel => 'अधिकृतहरू';
  @override
  String get auditEventsLabel => 'अडिट घटना';
  @override
  String get quickActions => 'छिटो कार्यहरू';
  @override
  String get navMap => 'नक्सा';
  @override
  String get mapUnavailable =>
      'नक्सा अहिले इन्टरनेट बिना देखिँदैन। सञ्जाल जाँच गरेर नक्सा ट्याब फेरि खोल्नुहोस्।';
  @override
  String get mapMyWard => 'मेरो वडा';
  @override
  String get mapCurrentWard => 'हालको वडा';
  @override
  String get mapWardSameHere => 'मेरो वडा · यहीँ';
  @override
  String get mapYouAreHome => 'तपाईं आफ्नै वडामा हुनुहुन्छ';
  @override
  String get mapFindingYou => 'तपाईंको स्थान खोजिँदै…';
  @override
  String get mapNoWardHere => 'वडा भेटिएन';
  @override
  String get mapWardUnknown => 'अझै तोकिएको छैन';
  @override
  String get mapLocateMe => 'मेरो स्थान देखाउनुहोस्';
  @override
  String mapWardValue(int ward) => 'वडा ${AppLocale.ne.formatDigits(ward)}';
  @override
  String get mapRefreshWards => 'वडा सीमा पुनः लोड गर्नुहोस्';
  @override
  String get mapAllCategories => 'सबै श्रेणी';
  @override
  String get mapAllStatuses => 'सबै अवस्था';
  @override
  String mapFilterCount(int count) =>
      '${AppLocale.ne.formatDigits(count)} फिल्टर';
  @override
  String get mapWindowWeek => 'पछिल्लो ७ दिन';
  @override
  String get mapWindowMonth => 'पछिल्लो ३० दिन';
  @override
  String get mapWindowAll => 'सबै समय';
  @override
  String get mapClearFilters => 'हटाउनुहोस्';
  @override
  String get mapLegend => 'नक्सा संकेत';
  @override
  String get mapLegendMine => 'मेरो वडा';
  @override
  String get mapLegendHere => 'हालको वडा';
  @override
  String get mapLegendHomeSame => 'घर + हालको वडा';
  @override
  String get mapLegendOtherWards => 'अन्य वडाहरू (ड्यास)';
  @override
  String get mapLegendDensity => 'रिपोर्ट घनत्व';
  @override
  String get mapNearby => 'नजिकका रिपोर्ट';
  @override
  String get mapNearbyEmpty => 'नजिकै अझै रिपोर्ट छैन';
  @override
  String mapAway(String distance) => '$distance टाढा';
  @override
  String get mapWardsTitle => 'वडाहरू';
  @override
  String get mapSearchHint => 'वडा खोज्नुहोस्, जस्तै वडा १०';
  @override
  String get mapSearchEmpty => 'त्यो खोजसँग मिल्ने वडा छैन';
  @override
  String get mapWardReportsEmpty => 'यो वडामा रिपोर्ट छैन';
  @override
  String get mapNoMatches => 'यी फिल्टरसँग मिल्ने रिपोर्ट छैन';
  @override
  String get mapZoomIn => 'जुम इन';
  @override
  String mapReportsHere(int count) =>
      'यहाँ ${AppLocale.ne.formatDigits(count)} रिपोर्ट';
  @override
  String get mapReportHere => 'समस्या रिपोर्ट गर्न नक्सा होल्ड गर्नुहोस्';
  @override
  String get mapSatellite => 'स्याटेलाइट दृश्य';
  @override
  String get mapStandard => 'सामान्य नक्सा';
  @override
  String get mapFollowing => 'तपाईंको स्थान पछ्याउँदै';
  @override
  String get mapFilters => 'फिल्टर';
  @override
  String get mapLayers => 'नक्सा सेटिङ';
  @override
  String get mapWindowLabel => 'समय अवधि';
  @override
  String get mapNearbyShort => 'नजिकका';
  @override
  String mapNearbyCount(int count) =>
      'नजिकै ${AppLocale.ne.formatDigits(count)}';
  @override
  String get somethingBrokenNearby => 'वरिपरि केही बिग्रिएको छ?';
  @override
  String get communityReporting => 'सामुदायिक रिपोर्टिङ';
  @override
  String get reportHeroPrompt =>
      'फोटो र छोटो विवरण पठाउनुहोस्। यो सिधै समस्या समाधान गर्ने शाखामा पुग्छ।';
  @override
  String get findingYourWard => 'तपाईंको वडा खोजिँदैछ…';
  @override
  String get areYouFrom => 'तपाईं यहाँबाट हुनुहुन्छ?';
  @override
  String get phoneLocationNotice =>
      'हामीले तपाईंको फोनको लोकेसन प्रयोग गर्यौं। रिपोर्टहरू यो वडा कार्यालयमा पठाइनेछ।';
  @override
  String get yesThatsMe => 'हो, म यहीँबाट हुँ';
  @override
  String get notQuite => 'होइन, फरक छ';
  @override
  String get categoryRoads => 'सडक';
  @override
  String get categoryGarbage => 'फोहोरमैला';
  @override
  String get categoryLights => 'सडक बत्ती';
  @override
  String get categoryWaterHero => 'खानेपानी';
  @override
  String wardLabel(String number) =>
      'वडा नं. ${AppLocale.ne.formatDigits(number)}';
  @override
  String get wardSavedSession => 'यो सत्रको लागि वडा सुरक्षित गरियो।';
  @override
  String get wardSavedProfile => 'तपाईंको प्रोफाइलमा वडा सुरक्षित गरियो।';
  @override
  String get wardSyncFailed =>
      'वडा सिङ्क गर्न सकिएन। पुनः प्रयास गर्न थिच्नुहोस्।';
  @override
  String get wardConfirmTitle => 'आफ्नो वडा पुष्टि गर्नुहोस्';
  @override
  String wardConfirmSubtitle(String ward, String municipality) =>
      'तपाईंको स्थान अनुसार तपाईं ${AppLocale.ne.formatDigits(ward)}, $municipality मा हुनुहुन्छ।';
  @override
  String get changeWard => 'वडा बदल्नुहोस्';

  @override
  String get reportWizardTitle => 'समस्या रिपोर्ट गर्नुहोस्';
  @override
  String reportStepOf(int step) => 'चरण ${AppLocale.ne.formatDigits(step)} / ४';
  @override
  String get reportStepCategory => 'वर्ग';
  @override
  String get reportStepDetails => 'फोटो र विवरण';
  @override
  String get reportStepReview => 'समीक्षा';
  @override
  String get reportSelectCategoryTitle => 'समस्या के हो?';
  @override
  String get reportSelectCategoryHelp =>
      'सबैभन्दा मिल्दो छान्नुहोस्। यसले कुन वडा शाखाले हेर्ने भन्ने निर्धारण गर्छ।';
  @override
  String get reportCategorySearchButton => 'वर्ग खोज्नुहोस्';
  @override
  String get reportCategorySearchHint => 'वर्ग खोज्नुहोस्';
  @override
  String get reportCategorySearchClear => 'खोज खाली गर्नुहोस्';
  @override
  String get reportCategoryNoMatches => 'तपाईंको खोजसँग कुनै वर्ग मिलेन।';
  @override
  String reportReviewDepartment(String desk) => 'हेर्ने शाखा: $desk';
  @override
  String get reportSmartCaptureTitle => 'Yeti AI';
  @override
  String get reportSmartCaptureHelp =>
      'फोटो विश्लेषण गरी वर्ग र गम्भीरता सुझाव पाउनुहोस्।';
  @override
  String get reportSmartCapturePrivacy =>
      'विवरण सुझावका लागि मात्र Yeti AI मा सुरक्षित पठाइन्छ।';
  @override
  String get reportSmartCaptureScanning =>
      'Yeti AI ले तपाईंको फोटो विश्लेषण गर्दैछ…';
  @override
  String get reportSmartCaptureSeverity => 'गम्भीरता';
  @override
  String get reportSmartCaptureScanPhoto => 'Yeti AI ले विश्लेषण गर्नुहोस्';
  @override
  String get reportSmartCaptureOverride =>
      'मिलेन? अर्को वर्ग वा गम्भीरता छान्नुहोस्।';
  @override
  String get reportSmartCaptureUnclear =>
      'Yeti AI ले यो फोटो स्पष्ट पढ्न सकेन। वर्ग आफैं छान्नुहोस्।';
  @override
  String get reportYetiNeedsPhoto =>
      'माथि फोटो थप्नुहोस्, त्यसपछि Yeti AI ले विश्लेषण गर्नेछ।';
  @override
  String get reportYetiStatusReading => 'फोटो पढ्दैछ…';
  @override
  String get reportYetiStatusMatching => 'वर्ग मिलाउँदैछ…';
  @override
  String get reportYetiStatusSummarizing => 'छोटो विवरण लेख्दैछ…';
  @override
  String get reportAiNotCivic =>
      'यो फोटो नागरिक समस्याको जस्तो देखिँदैन। वर्ग आफैं छान्नुहोस्।';
  @override
  String get reportAiFailed =>
      'Yeti AI ले जवाफ दिन सकेन। इन्टरनेट जाँच गरी फेरि प्रयास गर्नुहोस्।';
  @override
  String get reportAiRetry => 'फेरि प्रयास';
  @override
  String get reportAiUncertain => 'अनुमान मात्र। जाँच गरी पुष्टि गर्नुहोस्।';
  @override
  String get reportAiConfirm => 'पुष्टि गर्नुहोस्';
  @override
  String get reportAiWasRight => 'यो सही थियो?';
  @override
  String get reportAiPickPhoto => 'विश्लेषण गर्ने फोटो';
  @override
  String reportSmartCaptureSuggestion(String category, int confidence) =>
      'Yeti AI सुझाव: $category · $confidence% विश्वास';
  @override
  String reportSmartCaptureReviewTag(int confidence) =>
      'Yeti AI सुझाव · $confidence%';
  @override
  String get reportCategoryOther => 'अन्य';
  @override
  String get reportPhotoLabel => 'फोटो';
  @override
  String get reportAddPhoto => 'फोटो थप्नुहोस्';
  @override
  String get reportChangePhoto => 'फोटो बदल्नुहोस्';
  @override
  String get reportRemovePhoto => 'हटाउनुहोस्';
  @override
  String get reportPhotoHint =>
      'स्पष्ट फोटोले वडा टोलीलाई छिटो भेट्न मद्दत गर्छ।';
  @override
  String get reportPhotoMissing => 'अगाडि बढ्न समस्याको फोटो थप्नुहोस्।';
  @override
  String get reportPhotoTooLarge =>
      'यो फोटो धेरै ठूलो छ। अर्को फोटो प्रयास गर्नुहोस्।';
  @override
  String get reportPhotoFailed => 'यो फोटो पढ्न सकिएन। अर्को प्रयास गर्नुहोस्।';
  @override
  String get reportPhotoCamera => 'फोटो खिच्नुहोस्';
  @override
  String get reportPhotoGallery => 'ग्यालरीबाट छान्नुहोस्';
  @override
  String get reportMediaLabel => 'फोटो र भिडियो';
  @override
  String get reportAddMedia => 'फोटो वा भिडियो थप्नुहोस्';
  @override
  String get reportChoosePhotos => 'फोटोहरू छान्नुहोस्';
  @override
  String get reportRecordVideo => 'भिडियो रेकर्ड गर्नुहोस्';
  @override
  String get reportChooseVideo => 'भिडियो छान्नुहोस्';
  @override
  String get reportMediaHint => '५ वटासम्म फोटो र १५ सेकेन्डको एउटा भिडियो।';
  @override
  String get reportMediaMissing =>
      'अगाडि बढ्न समस्याको कम्तीमा एक फोटो थप्नुहोस्।';
  @override
  String get reportPhotoLimit => 'तपाईं ५ वटासम्म फोटो थप्न सक्नुहुन्छ।';
  @override
  String get reportVideoLimit => 'एक रिपोर्टमा एउटा मात्र भिडियो हुन्छ।';
  @override
  String get reportVideoTooLarge =>
      'यो भिडियो धेरै ठूलो छ। २० MB भित्र राख्नुहोस्।';
  @override
  String get reportVideoBadge => 'भिडियो';
  @override
  String get reportMediaFailed => 'यो फाइल पढ्न सकिएन। अर्को प्रयास गर्नुहोस्।';
  @override
  String get reportEmergencyToggleTitle => 'आपतकालीन खतरा';
  @override
  String get reportEmergencyToggleSubtitle =>
      'आपतकालीन अवस्थामा लाम नबसी शीघ्र सेवा।';
  @override
  String get reportEmergencyCallPrompt =>
      'ज्यादै गम्भीर वा ज्यान जोखिमको आपतकालीन अवस्थामा तुरुन्तै प्रहरी/दमकल १०० मा फोन गर्नुहोस्';
  @override
  String get reportEmergencyCall100 => '१०० मा फोन';
  @override
  String get reportEmergencyCategorySubtitle =>
      'आपतकालीन मोड सक्रिय छ। तलको उच्च-जोखिम खतरामध्ये एक छान्नुहोस्।';
  @override
  String get reportEmergencyBadge => 'आपतकालीन';
  @override
  String get reportQuickTagsTitle => 'द्रुत ट्यागहरू (ऐच्छिक)';
  @override
  String get reportQuickTagsHint =>
      'अधिकतम २ ट्याग छान्नुहोस्। Urgent Hazard ले उच्च प्राथमिकता जनाउँछ।';
  @override
  String get reportQuickTagsLimit => 'अधिकतम २ द्रुत ट्याग मात्र छान्न सकिन्छ।';
  @override
  String get reportQuickTagsUrgentNotice =>
      'वडा छनोटका लागि उच्च प्राथमिकतामा चिन्हित';
  @override
  String get reportVoiceNoteTitle => 'आवाज टिप्पणी थप्नुहोस्';
  @override
  String get reportVoiceNoteHint =>
      'तपाईंले देखेको कुरा बोल्नुहोस्। ६० सेकेन्डसम्म, साथीले विवरणमा '
      'लेखिदिन्छ।';
  @override
  String get reportVoiceNoteTapStop => 'सकिएपछि रातो बटन थिच्नुहोस्।';
  @override
  String get reportVoiceNoteReady =>
      'आवाज टिप्पणी जोडियो। माथिको पाठ चाहेमा सम्पादन गर्न सक्नुहुन्छ।';
  @override
  String get reportVoiceNoteTranscribing => 'तपाईंले भनेको लेख्दै…';
  @override
  String get reportVoiceNoteDelete => 'आवाज टिप्पणी हटाउनुहोस्';
  @override
  String get reportVoiceNoteRetry => 'फेरि लेख्ने प्रयास गर्नुहोस्';
  @override
  String get reportVoiceNoteLimit =>
      'एक रिपोर्टमा एउटा मात्र आवाज टिप्पणी हुन्छ।';
  @override
  String get reportVoiceNotePermission =>
      'आवाज टिप्पणी रेकर्ड गर्न माइक्रोफोन अनुमति चाहिन्छ।';
  @override
  String get reportVoiceNoteRecordFailed =>
      'रेकर्डिङ सुरक्षित भएन। फेरि प्रयास गर्नुहोस्।';
  @override
  String get reportVoiceNoteTranscriptFailed => 'आवाज जोडियो, तर लेख्न सकिएन।';
  @override
  String get reportVoiceNoteUnavailable =>
      'यो बिल्डमा स्वतः लेख्ने सुविधा छैन, आवाज मात्र जोडिनेछ।';
  @override
  String get reportVoiceNoteEmptyTranscript =>
      'कुनै शब्द सुनिएन। फेरि रेकर्ड गर्नुहोस्।';
  @override
  String get reportVoiceNoteLanguage => 'बोल्ने भाषा';
  @override
  String get reportVoiceNoteLanguageNepali => 'नेपाली';
  @override
  String get reportVoiceNoteLanguageEnglish => 'English';
  @override
  String get reportVoiceNoteTranscriptReady => 'तपाईंको विवरणमा लेखियो';
  @override
  String get reportVoiceNoteDeleted => 'आवाज टिप्पणी र यसको पाठ हटाइयो।';
  @override
  String reportVoiceNoteDuration(int seconds) {
    final minutes = seconds ~/ 60;
    final rest = (seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$rest';
  }

  @override
  String reportMediaCounter(int photos, int maxPhotos, int videos) =>
      '$photos/$maxPhotos फोटो${videos > 0 ? ' · $videos भिडियो' : ''}';
  @override
  String get reportDetailsLabel => 'के समस्या छ?';
  @override
  String get reportDetailsHint =>
      'उदाहरण: हिजोदेखि विद्यालयको गेटअगाडि खुला म्यानहोल।';
  @override
  String get reportDetailsTooShort =>
      'वडा टोलीले बुझ्न कम्तीमा १५ अक्षर लेख्नुहोस्।';
  @override
  String get reportMandatoryHint => '* चिन्ह भएका फाँटहरू अनिवार्य छन्।';
  @override
  String get reportReviewTitle => 'पठाउनुअघि जाँच्नुहोस्';
  @override
  String get reportReviewHelp =>
      'यो तपाईंको खाताको नामसहित वडा कार्यालयमा जान्छ।';
  @override
  String get reportReviewDescription => 'विवरण';
  @override
  String get reportReviewNoLocation => 'वडा सेट गरिएको छैन';
  @override
  String get reportReviewNoAddress => 'ठेगाना लेखिएको छैन';
  @override
  String get reportReviewLocation => 'स्थान र वडा';
  @override
  String get reportReviewEditHint =>
      'पठाउनुअघि कुनै पनि भाग बदल्न "सम्पादन" थिच्नुहोस्।';
  @override
  String get reportDuplicateTitle => 'सम्भावित दोहोरो रिपोर्ट भेटियो';
  @override
  String get reportDuplicateSubtitle =>
      'छिमेकीले यही समस्यालाई नजिकै रिपोर्ट गरिसकेका छन्। नयाँ नबनाई त्यसलाई समर्थन गर्नुहोस्।';
  @override
  String reportDuplicateDistance(int meters) => '$meters मिटर टाढा';
  @override
  String get reportDuplicateUpvote => 'भएको रिपोर्टलाई अपभोट गर्नुहोस्';
  @override
  String get reportDuplicateSubmitAnyway =>
      'यो फरक समस्या हो — छुट्टै रिपोर्ट पठाउनुहोस्';
  @override
  String get reportDuplicateUpvoted => 'तपाईंले यो रिपोर्टलाई समर्थन गर्नुभयो।';
  @override
  String get reportDuplicateUpvoteFailed =>
      'समर्थन थप्न सकिएन। इन्टरनेट जाँच गरेर फेरि प्रयास गर्नुहोस्।';
  @override
  String get reportStepLocation => 'स्थान';
  @override
  String get reportWardLabel => 'वडा नम्बर';
  @override
  String get reportWardHint => 'जस्तै: १०';
  @override
  String get reportWardInvalid => '१ देखि ९९ सम्मको वडा नम्बर लेख्नुहोस्।';
  @override
  String get reportLocationMissing =>
      'रिपोर्ट सही कार्यालयमा पुग्न वडा नम्बर लेख्नुहोस्।';
  @override
  String get reportMunicipalityLabel => 'नगरपालिका';
  @override
  String get reportMunicipalityHint => 'जस्तै: काठमाडौं महानगरपालिका';
  @override
  String get reportAddressLabel => 'ठेगाना वा चिनारी';
  @override
  String get reportAddressHint => 'जस्तै: विद्यालयको गेटअगाडि, बानेश्वर';
  @override
  String get reportReviewPrivacyTitle => 'तपाईंको गोपनीयता';
  @override
  String get reportReviewPrivacyNote =>
      'तपाईंको नाम, फोटो, भिडियो र स्थान यो रिपोर्ट हेर्ने वडा कार्यालयलाई मात्र देखाइन्छ। मिडिया हाम्रो सुरक्षित क्लाउडमा राखिन्छ, सार्वजनिक गरिँदैन। वडाले काम सुरु नगरेसम्म तपाईं रिपोर्ट रद्द गर्न सक्नुहुन्छ।';
  @override
  String get reportTrackingLabel => 'ट्र्याकिङ आईडी';
  @override
  String get reportTrackingHint =>
      'यो कोड सुरक्षित राख्नुहोस्। वडा कार्यालयमा फोन गर्दा वा पछि सोधपुछ गर्दा यही कोड भन्नुहोस्।';
  @override
  String get reportTrackingCopy => 'आईडी कपी';
  @override
  String get reportTrackingCopied => 'ट्र्याकिङ आईडी कपी भयो';
  @override
  String get reportBackToReview => 'समीक्षामा फर्कनुहोस्';
  @override
  String get reportDraftSaved => 'मस्यौदा यो फोनमा सुरक्षित छ';
  @override
  String get reportDraftRestored => 'मस्यौदा पुनःस्थापित भयो';
  @override
  String get reportNext => 'अगाडि बढ्नुहोस्';
  @override
  String get reportSend => 'रिपोर्ट पठाउनुहोस्';
  @override
  String get reportSubmitFailed =>
      'रिपोर्ट पठाउन सकिएन। कृपया पुनः प्रयास गर्नुहोस्।';
  @override
  String get reportAccountRemoved =>
      'तपाईंको खाता मेटिएको हुनाले रिपोर्ट पठाउन सकिएन। जारी राख्न फेरि साइन इन '
      'गर्नुहोस्।';
  @override
  String get reportSubmittedTitle => 'रिपोर्ट पठाइयो';
  @override
  String reportSubmittedBody(String ward) =>
      '$ward मा पठाइयो। वडा टोलीले चाँडै समीक्षा गर्नेछ।';
  @override
  String get reportSubmittedNoWard =>
      'तपाईंको खातामा सुरक्षित भयो। वडा टोलीले चाँडै समीक्षा गर्नेछ।';
  @override
  String get reportQueuedTitle => 'यो फोनमा सुरक्षित भयो';
  @override
  String get reportQueuedBody =>
      'तपाईं अफलाइन हुनुहुन्छ। रिपोर्ट यहीँ सुरक्षित छ र इन्टरनेट आएपछि स्वतः पठाइनेछ।';
  @override
  String get reportDone => 'भयो';

  @override
  String get processSigningIn => 'तपाईंलाई साइन इन गर्दै';
  @override
  String get processWelcomeBack => 'पुन: स्वागत छ';
  @override
  String get processSendingReport => 'तपाईंको रिपोर्ट पठाइँदै';
  @override
  String get processUploadingMedia => 'तपाईंका फोटो अपलोड हुँदै';
  @override
  String get processFindingWard => 'तपाईंको वार्ड कार्यालय खोज्दै';
  @override
  String get processFinishing => 'लगभग सकियो…';
  @override
  String get reportLocationTitle => 'स्थान';
  @override
  String get reportLocationHelp =>
      'वडा टोलीले भेट्न सक्ने ठ्याक्कै स्थान देखाउनुहोस्।';
  @override
  String get reportLocationAdd => 'स्थान थप्नुहोस्';
  @override
  String get reportLocationChange => 'बदल्नुहोस्';
  @override
  String get reportLocationPickerTitle => 'ठ्याक्कै स्थान देखाउनुहोस्';
  @override
  String get reportLocationPickerHelp =>
      'नक्सा सारेर पिन समस्यामा राख्नुहोस्, त्यसपछि यही स्थान प्रयोग गर्नुहोस्।';
  @override
  String get reportLandmarkSearchHint => 'चिनारी वा क्षेत्र खोज्नुहोस्';
  @override
  String get reportLandmarkSearchEmpty =>
      'कुनै स्थान भेटिएन। नजिकैको चिनारी खोज्नुहोस् वा पिन सार्नुहोस्।';
  @override
  String get reportLandmarkSearchFailed =>
      'अहिले खोजी उपलब्ध छैन। पिन सारेर स्थान राख्नुहोस्।';
  @override
  String get reportLocationCurrent => 'मेरो हालको स्थान प्रयोग गर्नुहोस्';
  @override
  String get reportLocationConfirm => 'यही स्थान प्रयोग गर्नुहोस्';
  @override
  String get reportLocationLocating => 'तपाईंको स्थान खोज्दै…';
  @override
  String get reportLocationFailed =>
      'तपाईंको स्थान भेटिएन। नक्सामा पिन राख्नुहोस्।';
  @override
  String get reportLocationOffline =>
      'नक्साका लागि इन्टरनेट चाहिन्छ। मेरो हालको स्थान प्रयोग गर्नुहोस् वा इन्टरनेट जोडिएपछि फेरि प्रयास गर्नुहोस्।';
  @override
  String get reportLocationRetry => 'फेरि प्रयास गर्नुहोस्';
  @override
  String get reportLocationResolving => 'ठेगाना पढ्दै…';
  @override
  String get reportLocationPinned => 'पिन गरिएको स्थान';
  @override
  String reportLocationCoordinates(String coordinates) => coordinates;
  @override
  String get reportStatusReported => 'वडामा पठाइयो';
  @override
  String get reportStatusPending => 'पठाउन बाँकी';
  @override
  String get reportRejected =>
      'वडा कार्यालयले यो रिपोर्ट अस्वीकार गर्‍यो। यो पठाइएन — कृपया पछि पुनः प्रयास गर्नुहोस्।';
  @override
  String get offlineReportsTitle => 'अफलाइन रिपोर्टहरू';
  @override
  String get offlineReportsEmpty =>
      'पठाउन बाँकी केही छैन। इन्टरनेट बिना पठाएका रिपोर्टहरू यहाँ देखिन्छन्।';
  @override
  String offlineReportsWaiting(int count) => '$count रिपोर्ट पठाउन बाँकी';
  @override
  String get offlineReportsSendNow => 'अहिले पठाउनुहोस्';
  @override
  String get offlineReportsSentNothing =>
      'अझै पठाउन सकिएन। इन्टरनेट जाँच गरेर पुनः प्रयास गर्नुहोस्।';
  @override
  String offlineReportsSentMessage(int count) => '$count रिपोर्ट पठाइयो।';
  @override
  String get offlineReportsRemove => 'हटाउनुहोस्';
  @override
  String get offlineReportsRemoveTitle => 'यो रिपोर्ट हटाउने?';
  @override
  String get offlineReportsRemoveBody =>
      'यो फोनबाट मेटिनेछ र वडा कार्यालयमा कहिल्यै पठाइने छैन।';

  @override
  String get myReportsTitle => 'मेरा रिपोर्टहरू';
  @override
  String get myReportsSubtitle =>
      'वडाले स्वीकार नगरेसम्म रिपोर्ट सम्पादन वा फिर्ता गर्न सक्नुहुन्छ।';
  @override
  String get myReportsEmptyTitle => 'अहिलेसम्म कुनै रिपोर्ट छैन';
  @override
  String get myReportsEmptyBody =>
      'तपाईंले पठाएका समस्या यहाँ तिनको पछिल्लो स्थितिसहित देखिनेछन्।';
  @override
  String get myReportsLoadFailed =>
      'तपाईंका रिपोर्टहरू लोड गर्न सकिएन। तल तानेर पुनः प्रयास गर्नुहोस्।';
  @override
  String get reportStatusSubmitted => 'पेश गरिएको';
  @override
  String get reportStatusUnderReview => 'समीक्षामा';
  @override
  String get reportStatusAccepted => 'स्वीकृत';
  @override
  String get reportStatusRejected => 'अस्वीकृत';
  @override
  String get reportStatusAssigned => 'जिम्मा दिइएको';
  @override
  String get reportStatusResolved => 'समाधान भएको';
  @override
  String get reportStatusDisputed => 'विवादित / पुनः खोलिएको';
  @override
  String get reportStatusCancelled => 'रद्द गरिएको';
  @override
  String get reportEdit => 'सम्पादन';
  @override
  String get reportWithdraw => 'फिर्ता लिनुहोस्';
  @override
  String get reportLockedHint =>
      'वडाले यो रिपोर्ट स्वीकार गरिसकेकाले अब परिवर्तन गर्न सकिँदैन।';
  @override
  String get reportEditTitle => 'रिपोर्ट सम्पादन';
  @override
  String get reportActionsTitle => 'रिपोर्ट व्यवस्थापन';
  @override
  String get reportActionsWithdrawHint =>
      'फिडबाट हटाउनुहोस् — १० दिनसम्म फर्काउन सकिन्छ';
  @override
  String get feedViewDetails => 'विस्तार हेर्नुहोस्';
  @override
  String get reportNotifyMe => 'मलाई जानकारी दिनुहोस्';
  @override
  String get reportNotifyStop => 'सूचना बन्द गर्नुहोस्';
  @override
  String get reportNotifyEnabled =>
      'यो रिपोर्ट अगाडि बढ्दा तपाईंलाई जानकारी मिल्नेछ।';
  @override
  String get reportNotifyDisabled => 'यो रिपोर्टका सूचना बन्द भए।';
  @override
  String get reportNotifyFailed =>
      'सूचना सेटिङ अद्यावधिक गर्न सकिएन। कृपया पुनः प्रयास गर्नुहोस्।';
  @override
  String get reportEditHelp =>
      'वडाले स्वीकार गर्नुअघि श्रेणी, फोटो वा विवरण अद्यावधिक गर्नुहोस्।';
  @override
  String get reportEditSaved => 'रिपोर्ट अद्यावधिक भयो।';
  @override
  String get reportEditFailed =>
      'रिपोर्ट अद्यावधिक गर्न सकिएन। कृपया पुनः प्रयास गर्नुहोस्।';
  @override
  String get feedTitle => 'सामुदायिक फिड';
  @override
  String get feedSubtitle => 'तपाईंको शहरभरिबाट पेश गरिएका रिपोर्टहरू।';
  @override
  String get feedEmptyTitle => 'अझै रिपोर्ट छैन';
  @override
  String get feedEmptyBody =>
      'नागरिकहरूले पेश गरेका रिपोर्टहरू यहाँ देखिनेछन्।';
  @override
  String get feedFilterAll => 'सबै';
  @override
  String get feedFilterMyWard => 'मेरो वडा';
  @override
  String get feedSearchHint => 'रिपोर्ट, स्थान वा #कोड खोज्नुहोस्';
  @override
  String get feedSearchClear => 'खोज खाली गर्नुहोस्';
  @override
  String get feedFilters => 'फिल्टरहरू';
  @override
  String get feedNearMe => 'मेरो नजिक';
  @override
  String get feedCategoryFilter => 'श्रेणी';
  @override
  String get feedAllCategories => 'सबै श्रेणी';
  @override
  String get feedNoMatchesTitle => 'कुनै रिपोर्ट भेटिएन';
  @override
  String get feedNoMatchesBody =>
      'अर्को क्षेत्र, श्रेणी वा खोज शब्द प्रयास गर्नुहोस्।';
  @override
  String get feedClearFilters => 'फिल्टर हटाउनुहोस्';
  @override
  String get feedLocationUnavailable =>
      'नजिकका रिपोर्ट हेर्न स्थान खोल्नुहोस्।';
  @override
  String feedDistanceAway(double km) => km < 1
      ? '${(km * 1000).round()} मिटर टाढा'
      : '${km.toStringAsFixed(1)} किमी टाढा';
  @override
  String get feedYou => 'तपाईं';
  @override
  String get feedCitizen => 'नागरिक';
  @override
  String get feedAnonymousCitizen => 'अज्ञात नागरिक';
  @override
  String get postAnonymously => 'गुमनाम रूपमा पोस्ट गर्नुहोस्';
  @override
  String get postAnonymouslyHint => 'तपाईंको नाम, फोन नम्बर र इमेल लुकाइन्छ।';
  @override
  String get feedLoadFailed =>
      'फिड लोड गर्न सकिएन। पुन: प्रयास गर्न तान्नुहोस्।';
  @override
  String get feedJustNow => 'अहिले भर्खर';
  @override
  String feedMinutesAgo(int minutes) => '$minutes मिनेट अघि';
  @override
  String feedHoursAgo(int hours) => '$hours घण्टा अघि';
  @override
  String feedDaysAgo(int days) => '$days दिन अघि';
  @override
  String get feedShareReport => 'रिपोर्ट साझा गर्नुहोस्';
  @override
  String get feedLike => 'मन पर्यो';
  @override
  String get feedUnlike => 'मन परेन';
  @override
  String get feedLikeFailed =>
      'लाइक अद्यावधिक गर्न सकिएन। फेरि प्रयास गर्नुहोस्।';
  @override
  String feedLikesCount(int count) =>
      '${AppLocale.ne.formatDigits(count)} मन पर्यो';
  @override
  String get feedUpvote => 'मत दिनुहोस्';
  @override
  String get feedRemoveUpvote => 'मत फिर्ता लिनुहोस्';
  @override
  String get feedUpvoteFailed =>
      'मत अद्यावधिक गर्न सकिएन। फेरि प्रयास गर्नुहोस्।';
  @override
  String feedUpvotesCount(int count) =>
      '${AppLocale.ne.formatDigits(count)} मत';
  @override
  String get feedDownvote => 'विपक्षमा मत दिनुहोस्';
  @override
  String get feedRemoveDownvote => 'विपक्ष मत फिर्ता लिनुहोस्';
  @override
  String get feedVoteFailed =>
      'मत अद्यावधिक गर्न सकिएन। फेरि प्रयास गर्नुहोस्।';
  @override
  String feedDownvotesCount(int count) =>
      '${AppLocale.ne.formatDigits(count)} डाउनभोट';
  @override
  String get feedComments => 'टिप्पणीहरू';
  @override
  String get feedComment => 'टिप्पणी';
  @override
  String get feedCommentHint => 'टिप्पणी लेख्नुहोस्…';
  @override
  String get feedCommentSend => 'पठाउनुहोस्';
  @override
  String get feedCommentFailed => 'टिप्पणी पठाउन सकिएन। फेरि प्रयास गर्नुहोस्।';
  @override
  String get feedCommentDeleted => 'टिप्पणी हटाइयो';
  @override
  String get feedDeleteComment => 'हटाउनुहोस्';
  @override
  String get feedNoCommentsYet =>
      'अझै टिप्पणी छैन। पहिलो टिप्पणी तपाईंको हुन सक्छ।';
  @override
  String feedViewAllComments(int count) =>
      'सबै ${AppLocale.ne.formatDigits(count)} टिप्पणी हेर्नुहोस्';

  @override
  String get reportWithdrawTitle => 'यो रिपोर्ट फिर्ता लिने हो?';
  @override
  String get reportWithdrawBody =>
      'यो रिपोर्ट तुरुन्तै सामुदायिक फिडबाट हट्छ र १० दिनसम्म “मेरा रिपोर्ट” मा रहन्छ, जहाँबाट फर्काउन सक्नुहुन्छ। वडाले स्वीकार गर्नुअघि मात्र फिर्ता लिन सकिन्छ।';
  @override
  String get reportWithdrawReasonLabel => 'कारण ( ऐच्छिक )';
  @override
  String get reportWithdrawReasonHint => 'किन फिर्ता लिँदै हुनुहुन्छ?';
  @override
  String get reportWithdrawConfirm => '१० दिनका लागि फिर्ता लिनुहोस्';
  @override
  String get reportDeleteNow => 'अहिले स्थायी रूपमा मेटाउनुहोस्';
  @override
  String get reportDeleteNowHint =>
      'रिपोर्ट, त्यसका फोटो र क्लिपहरू तुरुन्तै नगरसाथीबाट हटाइनेछन्। यो फर्काउन सकिँदैन।';
  @override
  String get reportWithdrawn =>
      'रिपोर्ट फिर्ता लिइयो। १० दिनसम्म “मेरा रिपोर्ट” बाट फर्काउन सक्नुहुन्छ।';
  @override
  String get reportWithdrawFailed =>
      'रिपोर्ट फिर्ता लिन सकिएन। कृपया पुनः प्रयास गर्नुहोस्।';
  @override
  String get reportDeleted => 'रिपोर्ट स्थायी रूपमा मेटाइयो।';
  @override
  String get reportDeleteFailed =>
      'रिपोर्ट मेटाउन सकिएन। कृपया पुनः प्रयास गर्नुहोस्।';
  @override
  String get reportRestore => 'फिडमा फर्काउनुहोस्';
  @override
  String reportRestoreHint(int days) =>
      'फिडमा फर्काउनुहोस् — ${AppLocale.ne.formatDigits(days)} दिन बाँकी';
  @override
  String get reportRestoreExpired =>
      'फिर्ता लिइयो। १० दिनको पुनःस्थापन अवधि सकियो।';
  @override
  String get reportRestored => 'रिपोर्ट फिडमा फर्काइयो।';
  @override
  String get reportRestoreFailed =>
      'रिपोर्ट फर्काउन सकिएन। कृपया पुनः प्रयास गर्नुहोस्।';
  @override
  String get reportReopen => 'समस्या पुनः खोल्नुहोस्';
  @override
  String get reportReopenHint =>
      'समस्या समाधान भएन? समय सीमाभित्र यो रिपोर्ट पुनः खोल्नुहोस्।';
  @override
  String get reportReopenTitle => 'यो समस्या पुनः खोल्ने';
  @override
  String get reportReopenHelp =>
      'समस्या अझै बाँकी छ भन्ने नयाँ फोटो थप्नुहोस् र समाधान किन पर्याप्त छैन भनेर लेख्नुहोस्।';
  @override
  String get reportReopenPhotoLabel => 'नयाँ फोटो';
  @override
  String get reportReopenAddPhoto => 'नयाँ फोटो थप्नुहोस्';
  @override
  String get reportReopenPhotoRequired =>
      'समस्या अझै बाँकी छ भन्ने नयाँ फोटो थप्नुहोस्।';
  @override
  String get reportReopenExplanationLabel => 'यो अझै समाधान किन भएन?';
  @override
  String get reportReopenExplanationHint =>
      'अझै के कमी छ, छोटकरीमा लेख्नुहोस्…';
  @override
  String get reportReopenExplanationShort =>
      'कृपया कम्तीमा १० अक्षरमा कारण लेख्नुहोस्।';
  @override
  String get reportReopenConfirm => 'समस्या पुनः खोल्नुहोस्';
  @override
  String get reportReopened =>
      'रिपोर्ट पुनः खोलियो र वडा कार्यालयको प्राथमिकतामा पठाइयो।';
  @override
  String get reportReopenFailed =>
      'रिपोर्ट पुनः खोल्न सकिएन। कृपया पुनः प्रयास गर्नुहोस्।';
  @override
  String get reportReopenExpired => 'यो रिपोर्ट पुनः खोल्ने समय सकियो।';
  @override
  String get reportReopenOnceOnly =>
      'यो रिपोर्ट पहिले नै एक पटक पुनः खोलिएको छ। यसलाई फेरि खोल्न सकिँदैन।';
  @override
  String reportEditedNote(String when) => '$when मा सम्पादित';
  @override
  String get profileActivityOpen => 'मेरा रिपोर्ट खोल्नुहोस्';
  @override
  String get profileActivityHint =>
      'वडाले स्वीकार नगरेसम्म रिपोर्ट सम्पादन वा फिर्ता गर्न सक्नुहुन्छ।';

  @override
  String get appearanceTitle => 'स्वरूप';
  @override
  String get settingsTitle => 'सेटिङहरू';
  @override
  String get themeTitle => 'थिम';
  @override
  String get themeSubtitle =>
      'नगरसाथीको स्वरूप छान्नुहोस्। सिस्टमले डिभाइस अनुसार मिलाउनेछ।';
  @override
  String get themeSystem => 'सिस्टम';
  @override
  String get themeSystemDesc => 'डिभाइसको सेटिङ अनुसार';
  @override
  String get themeLight => 'उज्यालो';
  @override
  String get themeLightDesc => 'हल्का र सफा पृष्ठभूमि';
  @override
  String get themeDark => 'गाढा';
  @override
  String get themeDarkDesc => 'रातिको लागि आँखालाई सहज';
  @override
  String get languageTitle => 'भाषा';
  @override
  String get languageSubtitle =>
      'नगरसाथीको लागि आफ्नो मनपर्ने भाषा छान्नुहोस्।';
  @override
  String get languageEnglish => 'English';
  @override
  String get languageEnglishDesc => 'English · Default';
  @override
  String get languageNepali => 'नेपाली';
  @override
  String get languageNepaliDesc => 'नेपाली भाषा · Nepali';
  @override
  String get signOut => 'साइन आउट';
  @override
  String versionText(String version) =>
      'नगरसाथी · संस्करण ${AppLocale.ne.formatDigits(version)}';
  @override
  String get checkForUpdates => 'अपडेट जाँच गर्नुहोस्';
  @override
  String get upToDate => 'नगरसाथी अद्यावधिक छ।';
  @override
  String get privacyTitle => 'गोपनीयता';
  @override
  String get privacySubtitle =>
      'तपाईंको प्रोफाइल, रिपोर्ट र टिप्पणीहरूको सुरक्षित संग्रह डाउनलोड गर्नुहोस्।';
  @override
  String get dataExportCardTitle => 'व्यक्तिगत डाटा संग्रह';
  @override
  String get dataExportCardDesc =>
      'तपाईंको सबै रिपोर्ट र टिप्पणीहरूको मेसिनले पढ्ने JSON र मानिसले पढ्ने '
      'PDF फाइल तयार गर्छ।';
  @override
  String get downloadMyData => 'मेरो डाटा डाउनलोड गर्नुहोस्';
  @override
  String get dataExportFormatsLine => 'ढाँचाहरू: JSON र PDF संग्रह';
  @override
  String get dataExportDeliveryLine =>
      '१५ मिनेटभित्र इमेलमा इन्क्रिप्ट गरिएको लिङ्क पठाइन्छ';
  @override
  String get dataExportExpiryLine =>
      'डाउनलोड लिङ्क ४८ घण्टापछि स्वतः निष्क्रिय हुन्छ';
  @override
  String get dataExportFootnote =>
      'तपाईंको निर्यात प्याकेज इन्क्रिप्ट गरी दर्ता भएको इमेलमा मात्र पठाइन्छ। '
      'डाउनलोड लिङ्कहरू ४८ घण्टापछि स्वतः निष्क्रिय हुन्छन्।';
  @override
  String get dataExportEmailSentBadge => 'इमेल पठाइयो';
  @override
  String get dataExportRequestedBadge => 'अनुरोध गरियो';
  @override
  String get dataExportExpiredBadge => 'म्याद सकियो';
  @override
  String dataExportSuccessMessage(String email) =>
      'निर्यात अनुरोध पठाइयो! तपाईंको इन्क्रिप्ट गरिएको JSON र PDF लिङ्क १५ '
      'मिनेटभित्र $email मा पुग्नेछ (४८ घण्टामा निष्क्रिय हुनेछ)।';
  @override
  String dataExportSentTo(String email) => '$email मा पठाइयो';
  @override
  String dataExportExpiresIn(int hours, int minutes) =>
      '${AppLocale.ne.formatDigits(hours)} घण्टा '
      '${AppLocale.ne.formatDigits(minutes)} मिनेटमा निष्क्रिय';
  @override
  String get dataExportExpiredNotice =>
      '४८ घण्टापछि लिङ्क निष्क्रिय भयो। जतिबेला पनि नयाँ प्रति माग्न सक्नुहुन्छ।';
  @override
  String dataExportCounts(int reports, int comments) =>
      '${AppLocale.ne.formatDigits(reports)} रिपोर्ट · '
      '${AppLocale.ne.formatDigits(comments)} टिप्पणी';

  @override
  String get settings => 'सेटिङहरू';
  @override
  String get settingsSubtitle => 'नगरसाथीको रूप र भाषा छान्नुहोस्।';
  @override
  String get appearanceShort => 'स्वरूप';
  @override
  String get languageShort => 'भाषा';
  @override
  String get systemShort => 'सिस्टम';
  @override
  String get lightShort => 'उज्यालो';
  @override
  String get darkShort => 'गाढा';
  @override
  String get openSettings => 'सेटिङ खोल्नुहोस्';
  @override
  String get neighbour => 'छिमेकी';
  @override
  String get citizenAccount => 'नागरिक खाता';
  @override
  String get citizenBadge => 'नागरिक';
  @override
  String get appTagline => 'नगरसाथी · तपाईंको नगर, तपाईंको साथमा';

  @override
  List<String> get homeTips => const [
    'आज तपाईंको नगरमा के बनाउनुपर्ने छ?',
    'सडक खाल्डो देख्नुभयो? म सुन्न तयार छु।',
    'सानो रिपोर्टले ठुलो फरक पार्न सक्छ।',
    'सडक बत्ती बन्द? फोहोर जम्मा हुँदै? मलाई भन्नुहोस्।',
    'तपाईंले रिपोर्ट गर्दा तपाईंको वडा अझ राम्रो बन्छ।',
  ];
  @override
  String get statusInProgress => 'कार्य भइरहेको';
  @override
  String get statusReported => 'रिपोर्ट गरियो';
  @override
  String get statusResolved => 'समाधान भयो';
  @override
  String get timelineTitle => 'स्थिति समयरेखा';
  @override
  String get timelineUntitled => 'रिपोर्ट';
  @override
  String get timelineWaiting => 'अझै पुगिएको छैन';
  @override
  String get phaseSubmitted => 'पेश गरियो';
  @override
  String get phaseAssigned => 'वडामा तोकियो';
  @override
  String get phaseInProgress => 'कार्य भइरहेको';
  @override
  String get phaseResolved => 'समाधान भयो';
  @override
  String get phaseReopened => 'पुनः खोलियो';
  @override
  String get phaseReinspected => 'पुनः निरीक्षण भयो';
  @override
  String get phaseResolvedAgain => 'फेरि समाधान भयो';
  @override
  String get timelineReopenedSection => 'पुनः खोलिएको समस्या';
  @override
  String get shareTimeline => 'समयरेखा साझा गर्नुहोस्';
  @override
  String get timelineCommentContext => 'वडा अधिकारीको आधिकारिक टिप्पणी अपडेट';
  @override
  String get notificationsTitle => 'सूचनाहरू';
  @override
  String get notificationsMarkAllRead => 'सबै पढिएको चिन्ह लगाउनुहोस्';
  @override
  String get notificationsMarkAllFailed =>
      'सूचनाहरू पढिएको चिन्ह लगाउन सकिएन। फेरि प्रयास गर्नुहोस्।';
  @override
  String get notificationsUpdateFailed =>
      'सूचना अपडेट गर्न सकिएन। फेरि प्रयास गर्नुहोस्।';
  @override
  String get notificationsEmptyTitle => 'अहिलेसम्म कुनै सूचना छैन';
  @override
  String get notificationsEmptyBody =>
      'तपाईंको रिपोर्ट र तपाईंले समर्थन गरेका रिपोर्टका अपडेट यहाँ देखिनेछन्।';
  @override
  String get notificationsLoadFailed =>
      'सूचनाहरू लोड गर्न सकिएन। इन्टरनेट जाँच गरेर फेरि प्रयास गर्नुहोस्।';
  @override
  String get notificationsSignInRequired => 'सूचना हेर्न साइन इन गर्नुहोस्।';
  @override
  String get notificationsMarkRead => 'पढिएको चिन्ह लगाउनुहोस्';
  @override
  String get notificationsUnread => 'नयाँ';
  @override
  String get notificationsRead => 'पढिएको';
  @override
  String get notificationsNoReport => 'यो सूचना कुनै रिपोर्टसँग जोडिएको छैन।';
  @override
  String get shareTimelineUnavailable =>
      'सार्वजनिक समयरेखा लिंक अझै उपलब्ध छैन।';
  @override
  String timelineHandledBy(String officer) => '$officer द्वारा सम्हालिएको';
  @override
  String get viewStatusTimeline => 'स्थिति समयरेखा हेर्नुहोस्';
  @override
  String get wardAccountabilityTitle => 'जिम्मेवार वडा डेस्क र SLA';
  @override
  String get wardOfficeLabel => 'वडा कार्यालय';
  @override
  String get departmentDeskLabel => 'विभाग डेस्क';
  @override
  String get contactOfficeLabel => 'कार्यालय सम्पर्क';
  @override
  String get slaWindowLabel => 'अपेक्षित प्रतिक्रिया';
  @override
  String slaWithinHours(int hours) => '$hours घण्टाभित्र';
  @override
  String slaTimeRemaining(String span) => '$span बाँकी';
  @override
  String slaOverdueBy(String span) => '$span ढिला';
  @override
  String get slaLessThanMinute => '< १ मिनेट';
  @override
  String get slaOnTrackBadge => 'समयभित्र';
  @override
  String get slaExtendedBadge => 'SLA म्याद थपिएको';
  @override
  String get slaOverdueBadge => 'प्रतिक्रिया ढिला';
  @override
  String get slaCompletedBadge => 'प्रतिक्रिया सम्पन्न';
  @override
  String get slaExtensionNoticeLabel => 'म्याद थप सूचना';
  @override
  String get slaNumberCopied => 'कार्यालय नम्बर कपी गरियो';
  @override
  String get deskRoads => 'सडक तथा पूर्वाधार डेस्क';
  @override
  String get deskSanitation => 'सरसफाइ तथा फोहोर डेस्क';
  @override
  String get deskElectricity => 'सडक बत्ती तथा विद्युत डेस्क';
  @override
  String get deskWater => 'खानेपानी आपूर्ति डेस्क';
  @override
  String get deskDrainage => 'ढल निकास डेस्क';
  @override
  String get deskParks => 'पार्क तथा वातावरण डेस्क';
  @override
  String get deskGeneral => 'सामान्य वडा डेस्क';
  @override
  String get wardOfficeGeneric => 'वडा कार्यालय';
  @override
  String get officialNoticeBadge => 'आधिकारिक सूचना';
  @override
  String get officialNoticesTitle => 'आधिकारिक वडा सूचनाहरू';
  @override
  String get communityCommentsTitle => 'समुदायका टिप्पणीहरू';
  @override
  String get viewFullTimeline => 'समयरेखा र सूचनाहरू हेर्नुहोस्';
  @override
  String wardNoticeAcknowledgedBadge(String ward) => '$ward ले स्वीकार गर्‍यो';
  @override
  String wardNoticeAcceptedBody(String ward) =>
      '$ward ले यो प्रतिवेदन स्वीकार गरी कारबाही अगाडि बढाएको छ।';
  @override
  String wardNoticeUnderReviewBody(String ward) =>
      '$ward ले यो प्रतिवेदन प्राप्त गरी समीक्षा गरिरहेको छ।';
  @override
  String wardNoticeAssignedBadge(String ward) => 'खटाइयो · $ward';
  @override
  String wardNoticeAssignedBody(String ward, String? team, String? staff) {
    final owner = [
      if (team != null && team.isNotEmpty) team,
      if (staff != null && staff.isNotEmpty) staff,
    ].join(' · ');
    return owner.isEmpty
        ? '$ward ले मर्मत टोली खटाएको छ।'
        : '$ward ले $owner लाई खटाएको छ।';
  }

  @override
  String wardNoticeInProgressBadge(String ward) => 'कार्य जारी · $ward';
  @override
  String wardNoticeInProgressBody(String ward, String? team, String? staff) {
    final owner = [
      if (team != null && team.isNotEmpty) team,
      if (staff != null && staff.isNotEmpty) staff,
    ].join(' · ');
    return owner.isEmpty
        ? '$ward ले मर्मत कार्य सुरु गरेको छ।'
        : '$owner ($ward) द्वारा कार्य जारी छ।';
  }

  @override
  String wardNoticeAwaitingBadge(String ward) => 'प्रमाणीकरण · $ward';
  @override
  String wardNoticeAwaitingBody(String ward) =>
      'फिल्ड टोलीले कार्य सम्पन्न गर्‍यो। $ward को अन्तिम स्वीकृतिको प्रतीक्षामा।';
  @override
  String wardNoticeResolvedBadge(String ward) => 'समाधान भयो · $ward';
  @override
  String wardNoticeResolvedBody(String ward) =>
      '$ward ले यो समस्या समाधान गरी प्रतिवेदन बन्द गरेको छ।';
  @override
  String wardNoticeDisputedBadge(String ward) => 'विवादित · $ward';
  @override
  String wardNoticeDisputedBody(String ward) =>
      'नागरिकले यो रिपोर्ट पुनः खोलेका छन्। $ward ले फेरि जाँच गर्नेछ।';
  @override
  String wardNoticeRejectedBadge(String ward) => 'अस्वीकृत · $ward';
  @override
  String wardNoticeRejectedBody(String ward, String reason) =>
      '$ward ले यो प्रतिवेदन अस्वीकार गर्‍यो: $reason';
  @override
  String get wardNoticeNoReason => 'कारण उल्लेख छैन';
  @override
  String get callOffice => 'कार्यालयमा कल गर्नुहोस्';
  @override
  String get timelineEmptyTitle => 'अझै समयरेखा अभिलेख गरिएको छैन';
  @override
  String get timelineEmptyBody =>
      'वडा कार्यालयले अभिलेख गर्दा अपडेट यहाँ देखिनेछ।';
  @override
  String get timelineLoadFailed =>
      'यो समयरेखा लोड गर्न सकिएन। जडान जाँच्नुहोस् र फेरि प्रयास गर्नुहोस्।';
  @override
  String get timelineLinkCopied => 'समयरेखा लिंक कपी भयो।';
  @override
  String timelineShareTitle(String reportTitle) =>
      'NagarSathi मा "$reportTitle" को स्थिति';
  @override
  String hoursAgo(int hours) => '${AppLocale.ne.formatDigits(hours)} घण्टा अघि';
  @override
  String daysAgo(int days) => '${AppLocale.ne.formatDigits(days)} दिन अघि';
  @override
  String get yesterdayLabel => 'हिजो';

  @override
  String get locationTimeout =>
      'तपाईंको वडा खोज्न धेरै समय लाग्यो। कृपया फेरि प्रयास गर्नुहोस्।';
  @override
  String get wardNotConfirmed =>
      'केही छैन। पुनः प्रयास गर्न स्थान पिलमा थिच्नुहोस्।';
  @override
  String updateCheckFailed(String error) => 'अपडेट जाँच्न सकिएन: $error';

  @override
  String get staffWorkspaceSubtitle => 'तपाईंको नगरपालिका कार्यसूची एकै नजरमा।';
  @override
  String get staffSignedInLabel => 'साइन इन';
  @override
  String get staffWelcomeTitle => 'स्वागत छ, कर्मचारी';
  @override
  String get staffClearedBody =>
      'तपाईं नागरिक अनुरोध र वडा अपडेटका लागि अधिकृत हुनुहुन्छ।';
  @override
  String get appAdmin => 'एप प्रशासक';
  @override
  String get wardOfficerManagement => 'वडा अधिकृत व्यवस्थापन';
  @override
  String get wardOfficerManagementDesc =>
      'खाता बनाउनुहोस्, पहुँच निलम्बन वा पुनः सक्रिय गर्नुहोस्, वडा परिवर्तन '
      'गर्नुहोस् र अडिट रेकर्ड हेर्नुहोस्।';
  @override
  String get todaysQueue => 'आजको कार्यसूची';
  @override
  String get statOpen => 'खुला';
  @override
  String get statResolved => 'समाधान';
  @override
  String get statAvgTime => 'औसत समय';
  @override
  String get queueRoadRepair => 'सडक मर्मत';
  @override
  String get queueRoadRepairMeta => 'वडा ४ · लेकसाइड रोड';
  @override
  String get queueStreetlight => 'सडक बत्ती';
  @override
  String get queueStreetlightMeta => 'वडा २ · दरबारमार्ग';
  @override
  String get queueWaste => 'फोहोर संकलन';
  @override
  String get queueWasteMeta => 'वडा ७ · बानेश्वर';
  @override
  String get statusPriority => 'प्राथमिकता';
  @override
  String get statusNew => 'नयाँ';
  @override
  String get statusOpen => 'खुला';
  @override
  String get signOutOfStaff => 'साइन आउट';
  @override
  String get staffSignInTitle => 'कर्मचारी साइन इन';
  @override
  String get staffBadgeShort => 'कर्मचारी';
  @override
  String get staffEnterPassword => 'पासवर्ड राख्नुहोस्';
  @override
  String get staffForgotPassword => 'पासवर्ड बिर्सनुभयो?';
  @override
  String get staffPasswordResetNeedsEmail =>
      'पहिले आफ्नो कार्य इमेल राख्नुहोस्, त्यसपछि पासवर्ड बिर्सनुभयो? थिच्नुहोस्।';
  @override
  String staffPasswordResetSent(String email) =>
      '$email मा खाता भए रिसेट लिंक पठाइँदै छ। इनबक्स हेर्नुहोस्।';
  @override
  String get staffSendCode => 'कोड पठाउनुहोस्';
  @override
  String get staffWorkEmail => 'कार्यालयको इमेल ठेगाना';
  @override
  String get staffWorkEmailHint => 'you@municipality.gov.np';
  @override
  String get staffMobileNumberHint => '९८XXXXXXXX वा +९७७ ९८XXXXXXXX';
  @override
  String get staffNepaliMobileOnly => 'नेपालका मोबाइल नम्बर मात्र (+९७७)।';
  @override
  String get staffAccessIssued => 'पहुँच तपाईंको नगरपालिकाले प्रदान गर्छ।';
  @override
  String get staffSetPermanentPassword => 'स्थायी पासवर्ड राख्नुहोस्';
  @override
  String get staffTemporaryPasswordInstructions =>
      'तपाईं अस्थायी पासवर्डबाट साइन इन गर्दै हुनुहुन्छ। जारी राख्न नयाँ '
      'स्थायी पासवर्ड राख्नुहोस्।';
  @override
  String get staffNewPassword => 'नयाँ पासवर्ड';
  @override
  String get staffChangePassword => 'पासवर्ड परिवर्तन गर्नुहोस्';
  @override
  String get staffPasswordChanged => 'तपाईंको पासवर्ड अद्यावधिक भयो।';
  @override
  String get staffPasswordMismatch => 'दुवै पासवर्ड मिल्नुपर्छ।';
  @override
  String get staffPasswordLengthHint => 'कम्तीमा ६ अक्षर';
  @override
  String get staffPasswordLengthError => 'पासवर्ड कम्तीमा ६ अक्षरको हुनुपर्छ';
  @override
  String get staffConfirmNewPassword => 'नयाँ पासवर्ड पुष्टि गर्नुहोस्';
  @override
  String get staffReenterPassword => 'नयाँ पासवर्ड फेरि राख्नुहोस्';
  @override
  String get staffUpdateAndSignIn => 'अपडेट गरी साइन इन गर्नुहोस्';
  @override
  String get staffCancelAndSignOut => 'रद्द गरी साइन आउट गर्नुहोस्';

  @override
  String get wardOfficersTitle => 'वडा अधिकृतहरू';
  @override
  String appAdminSubtitle(String admin) => 'एप प्रशासक · $admin';
  @override
  String get officersTab => 'अधिकृतहरू';
  @override
  String get auditTrailTab => 'अडिट रेकर्ड';
  @override
  String get searchOfficersHint => 'नाम, इमेल, फोन वा वडा खोज्नुहोस्';
  @override
  String get auditSearchHint => 'अधिकारी, कार्य वा कारण खोज्नुहोस्';
  @override
  String get exportCsv => 'CSV निर्यात गर्नुहोस्';
  @override
  String get exportFailed => 'प्रतिवेदन निर्यात गर्न सकिएन।';
  @override
  String get allWards => 'सबै वडा';
  @override
  String get allStatuses => 'सबै स्थिति';
  @override
  String get totalLabel => 'कुल';
  @override
  String get activeLabel => 'सक्रिय';
  @override
  String get suspendedLabel => 'निलम्बित';
  @override
  String officerCount(int count) =>
      count == 1 ? '१ अधिकृत' : '${AppLocale.ne.formatDigits(count)} अधिकृत';
  @override
  String get noWardOfficersTitle => 'अहिलेसम्म कुनै वडा अधिकृत छैन';
  @override
  String get noOfficersMatchTitle => 'कुनै अधिकृत भेटिएन';
  @override
  String get noWardOfficersBody =>
      'वडा तोक्न र प्रशासकीय कार्य ट्र्याक गर्न पहिलो अधिकृत खाता बनाउनुहोस्।';
  @override
  String get noOfficersMatchBody =>
      'फरक खोजी गर्नुहोस् वा वडा र स्थिति फिल्टर हटाउनुहोस्।';
  @override
  String get clearFilters => 'फिल्टर हटाउनुहोस्';
  @override
  String get addOfficer => 'अधिकृत थप्नुहोस्';
  @override
  String get recentActivity => 'हालैका गतिविधि';
  @override
  String auditEntryCount(int count) => count == 1
      ? '१ प्रविष्टि'
      : '${AppLocale.ne.formatDigits(count)} प्रविष्टि';
  @override
  String get noAuditEntriesTitle => 'अहिलेसम्म कुनै अडिट प्रविष्टि छैन';
  @override
  String get noAuditEntriesBody =>
      'अधिकृत बनाउनुहोस्, निलम्बन वा पुनः सक्रिय गर्नुहोस्, वा वडा परिवर्तन '
      'गर्नुहोस् — कार्य यहाँ देखिनेछ।';
  @override
  String get reassign => 'वडा परिवर्तन';
  @override
  String get accountActive => 'खाता सक्रिय';
  @override
  String get accountSuspended => 'खाता निलम्बित';
  @override
  String get auditInfo =>
      'हरेक प्रशासकीय कार्य रेकर्ड गरिन्छ। अर्को समीक्षकलाई निर्णय स्पष्ट होस् '
      'भनेर कुनै पनि प्रविष्टिमा कारण थप्नुहोस्।';
  @override
  String get addWardOfficerTitle => 'वडा अधिकृत थप्नुहोस्';
  @override
  String get addWardOfficerSubtitle =>
      'खाता बनाउनुहोस् र अधिकृतलाई वडा तोक्नुहोस्। '
      'पुष्टिकरण इमेल स्वतः पठाइनेछ।';
  @override
  String get fullNameExample => 'जस्तै: अनिता शर्मा';
  @override
  String get emailAddressLabel => 'इमेल ठेगाना';
  @override
  String get emailExample => 'officer@nagarsathi.gov';
  @override
  String get phoneNumberLabel => 'फोन नम्बर';
  @override
  String get phoneExample => '+977 98XXXXXXXX';
  @override
  String get assignedWardLabel => 'तोकिएको वडा';
  @override
  String get municipalityLabel => 'नगरपालिका';
  @override
  String get createOfficerLabel => 'अधिकृत बनाउनुहोस्';
  @override
  String get officerEmailExists => 'यो इमेल भएको अधिकृत पहिले नै छ';
  @override
  String get reassignWardTitle => 'वडा परिवर्तन गर्नुहोस्';
  @override
  String reassignWardSubtitle(String name, String ward) =>
      '$name लाई $ward बाट नयाँ वडामा सार्नुहोस्।';
  @override
  String get newWardLabel => 'नयाँ वडा';
  @override
  String get reasonLabel => 'कारण';
  @override
  String get reassignReasonHint => 'जस्तै: वडा जिम्मेवारी पुनः मिलाइयो';
  @override
  String get updateWardLabel => 'वडा अद्यावधिक गर्नुहोस्';
  @override
  String get reassignReasonRequired => 'वडा परिवर्तनको कारण लेख्नुहोस्';
  @override
  String get chooseDifferentWard => 'हालको भन्दा फरक वडा छान्नुहोस्।';
  @override
  String get addReasonTitle => 'कारण थप्नुहोस्';
  @override
  String addReasonSubtitle(String name) =>
      '$name को अडिट प्रविष्टि अद्यावधिक गर्नुहोस्।';
  @override
  String get reasonHint => 'यो कार्य किन भयो?';
  @override
  String get saveReasonLabel => 'कारण सुरक्षित गर्नुहोस्';
  @override
  String get reasonRequiredForAction => 'यो कार्यको कारण लेख्नुहोस्';
  @override
  String get viewAudit => 'अडिट हेर्नुहोस्';
  @override
  String get addReasonAction => 'कारण थप्नुहोस्';
  @override
  String get couldNotLoadOfficerData =>
      'वडा अधिकृतको विवरण लोड गर्न सकिएन। कृपया फेरि प्रयास गर्नुहोस्।';
  @override
  String get couldNotRefreshOfficerData =>
      'वडा अधिकृतको विवरण ताजा गर्न सकिएन।';
  @override
  String get couldNotUpdateOfficerStatus =>
      'अधिकृतको स्थिति अद्यावधिक गर्न सकिएन।';
  @override
  String get couldNotReassignOfficer => 'अधिकृतको वडा परिवर्तन गर्न सकिएन।';
  @override
  String get couldNotUpdateAuditReason => 'अडिट कारण अद्यावधिक गर्न सकिएन।';
  @override
  String auditReasonUpdated(String name) =>
      '$name को अडिट कारण अद्यावधिक गरियो।';
  @override
  String officerAddedMessage(String name, String ward, String notification) =>
      '$name लाई $ward मा थपियो। $notification';
  @override
  String officerStatusChangedMessage(
    String name,
    String status,
    String notification,
  ) => '$name अब $status छ। $notification';
  @override
  String officerMovedMessage(String name, String ward, String notification) =>
      '$name लाई $ward मा सारियो। $notification';

  @override
  String get errRequired => 'यो विवरण आवश्यक छ';
  @override
  String get errEmailOrPhone => 'आफ्नो इमेल वा फोन नम्बर राख्नुहोस्';
  @override
  String get errInvalidEmailOrPhone => 'मान्य इमेल वा फोन नम्बर राख्नुहोस्';
  @override
  String get errName => 'आफ्नो पूरा नाम राख्नुहोस्';
  @override
  String get errNameLength => 'मान्य नाम राख्नुहोस्';
  @override
  String get errEmail => 'आफ्नो इमेल ठेगाना राख्नुहोस्';
  @override
  String get errInvalidEmail => 'मान्य इमेल ठेगाना राख्नुहोस्';
  @override
  String get errPhone => 'आफ्नो फोन नम्बर राख्नुहोस्';
  @override
  String get errInvalidPhone => 'मान्य फोन नम्बर राख्नुहोस्';
  @override
  String get errNepaliPhone => 'मान्य नेपाली मोबाइल नम्बर राख्नुहोस्';
  @override
  String get errPasswordLength => 'पासवर्ड कम्तिमा ८ अक्षरको हुनुपर्छ';
  @override
  String get errPasswordMatch => 'पासवर्डहरू मिलेनन्';
  @override
  String get errOtpFormat => '६ अंकको कोड राख्नुहोस्';
  @override
  String get errOtpWrong => 'त्यो कोड गलत छ।';
  @override
  String get errOtpExpired => 'कोडको म्याद सकियो। नयाँ कोड माग्नुहोस्।';
  @override
  String get errNetwork => 'इन्टरनेट कनेक्सन जाँचेर फेरि प्रयास गर्नुहोस्।';
  @override
  String get errTimeout => 'समय समाप्त भयो। कृपया फेरि प्रयास गर्नुहोस्।';
  @override
  String get errTooManyAttempts =>
      'धेरै पटक प्रयास भयो। कृपया केही समयपछि प्रयास गर्नुहोस्।';
  @override
  String get errUnknown => 'त्रुटि देखा पर्यो। कृपया फेरि प्रयास गर्नुहोस्।';

  @override
  String get updateRequired => 'अपडेट आवश्यक छ';
  @override
  String get updateAvailable => 'अपडेट उपलब्ध छ';
  @override
  String get whatsNew => 'नयाँ के छ?';
  @override
  String get holdToCancel => 'रद्द गर्न बाहिर थिचिराख्नुहोस्';
  @override
  String get downloadingUpdate => 'अपडेट डाउनलोड हुँदैछ…';
  @override
  String get keepAppOpen => 'नगरसाथी एप खुला राख्नुहोस्';
  @override
  String get useWifi => 'सकेसम्म Wi-Fi प्रयोग गर्नुहोस्';

  @override
  String get languageCode => 'ne';

  @override
  String get wardZoneManagement => 'वडा क्षेत्रहरू';
  @override
  String get wardZoneManagementDesc =>
      'KMC वा LMC का वडा सीमाहरू अपलोड गरी सक्रिय गर्नु अघि प्रमाणित गर्नुहोस्।';
  @override
  String get deleteCitizenAccount => 'नागरिक खाता मेटाउनुहोस्';
  @override
  String get deleteCitizenAccountDesc =>
      'नागरिक र तिनका रिपोर्ट, टिप्पणी र फोटोहरू हटाउनुहोस्।';
  @override
  String get deleteCitizenAccountWarning =>
      'यसले साइन-इन खाता, प्रोफाइल, रिपोर्ट, टिप्पणी, लाइक र अपलोड गरिएका '
      'फोटोहरू स्थायी रूपमा मेटाउँछ। यो फिर्ता गर्न सकिँदैन।';
  @override
  String get deleteCitizenAccountHint => 'नागरिकको इमेल वा Firebase uid';
  @override
  String get deleteCitizenConfirm => 'स्थायी रूपमा मेटाउनुहोस्';
  @override
  String get deleteCitizenDone => 'नागरिक खाता र रिपोर्टहरू मेटाइयो।';
  @override
  String get deleteCitizenFailed =>
      'त्यो नागरिक खाता मेटाउन सकिएन। फेरि प्रयास गर्नुहोस्।';
  @override
  String get deleteFeedPost => 'फिड पोस्ट मेटाउनुहोस्';
  @override
  String get deleteFeedPostDesc =>
      'टिप्पणी र फोटोसहित एउटा रिपोर्ट फिडबाट हटाउनुहोस्।';
  @override
  String get deleteFeedPostWarning =>
      'यसले फिड पोस्ट, त्यसका टिप्पणी र अपलोड गरिएका फोटोहरू स्थायी रूपमा '
      'मेटाउँछ। यो फिर्ता गर्न सकिँदैन।';
  @override
  String get deleteFeedPostHint => 'ट्र्याकिङ कोड वा रिपोर्ट ID';
  @override
  String get deleteFeedPostConfirm => 'स्थायी रूपमा मेटाउनुहोस्';
  @override
  String get deleteFeedPostDone => 'फिड पोस्ट मेटाइयो।';
  @override
  String get deleteFeedPostFailed =>
      'त्यो फिड पोस्ट मेटाउन सकिएन। फेरि प्रयास गर्नुहोस्।';
  @override
  String get wardZonesTitle => 'वडा क्षेत्रहरू';
  @override
  String get wardZonesSubtitle =>
      'एक नगरपालिकाका लागि GeoJSON वा KML फाइल अपलोड गर्नुहोस्। सक्रिय गर्नु '
      'अघि गलत रिङ, ओभरल्याप र खाली ठाउँ जाँचिन्छ, र नागरिकले नयाँ वडा '
      'तुरुन्तै पाउँछन्।';
  @override
  String get wardZoneUpload => 'GeoJSON / KML अपलोड गर्नुहोस्';
  @override
  String get wardZoneClear => 'सीमाहरू निष्क्रिय गर्नुहोस्';
  @override
  String get wardZoneClearConfirm =>
      'नयाँ सीमा सक्रिय नभएसम्म नागरिकले नक्साबाट वडा पहिचान गर्न पाउने '
      'छैनन्। पहिले पेश भएका रिपोर्टमा कुनै परिवर्तन हुँदैन।';
  @override
  String get wardZoneActivate => 'सीमाहरू सक्रिय गर्नुहोस्';
  @override
  String get wardZoneNone =>
      'यो नगरपालिकाका लागि अझै कुनै सीमा सक्रिय छैन। वडा बहुभुजअनुसार '
      'रिपोर्ट रुट गर्न फाइल अपलोड गर्नुहोस्।';
  @override
  String get wardZoneIssues => 'सक्रिय गर्नु अघि यी सच्याउनुहोस्';
  @override
  String get wardZoneReady => 'सक्रिय गर्न तयार';
  @override
  String get wardZoneMapTitle => 'सीमा पूर्वावलोकन';
  @override
  String get wardZoneListTitle => 'यस सेटका वडाहरू';
  @override
  String get wardZoneValidationFailed =>
      'वडा सीमा अद्यावधिक गर्न सकिएन। जडान जाँच गरी फेरि प्रयास गर्नुहोस्।';
  @override
  String get wardZoneFileError =>
      'फाइल पढ्न सकिएन। GeoJSON वा KML फाइल छानी फेरि प्रयास गर्नुहोस्।';
  @override
  String get wardZoneCleared => 'वडा सीमाहरू निष्क्रिय गरियो।';
  @override
  String wardZoneReadyBody(int count) =>
      '$count वडा सीमा प्रमाणीकरणमा उत्तीर्ण भए।';
  @override
  String wardZoneActiveSummary(int version, int count) =>
      'v$version · $count सक्रिय';
  @override
  String wardZoneActivated(int version) =>
      'वडा सीमाहरू सक्रिय भए (संस्करण $version)। नागरिकले अब यिनै प्रयोग गर्छन्।';
  @override
  String wardZoneArea(String area) => '$area वर्ग किमी';
  @override
  String wardZonePoints(int points) => '$points बिन्दु';
  @override
  String get wardZoneAllWards => 'सबै वडा';
  @override
  String get wardZoneFitAll => 'सबै देखाउनुहोस्';
  @override
  String get wardZoneFullscreen => 'नक्सा ठूलो पार्नुहोस्';
  @override
  String get wardZoneInspectHint =>
      'सीमा हेर्न तलको वा नक्साको वडामा ट्याप गर्नुहोस्।';
  @override
  String get wardZoneInspecting => 'केन्द्रित';
  @override
  String wardZoneRings(int count) => '$count बहुभुज';

  @override
  String get categoryManagement => 'समस्या श्रेणीहरू';
  @override
  String get categoryManagementDesc =>
      'प्रत्येक वडा डेस्कमुनिका उपश्रेणी थप्नुहोस्, नाम बदल्नुहोस् वा '
      'निष्क्रिय गर्नुहोस्।';
  @override
  String get categoryManagementTitle => 'समस्या श्रेणीहरू';
  @override
  String get categoryManagementSubtitle =>
      'श्रेणीका दुई तह छन्: वडा डेस्क र त्यसअन्तर्गतका उपश्रेणी। परिवर्तन खुला '
      'नागरिक एपहरूमा तुरुन्तै पुग्छ।';
  @override
  String get categoryAdd => 'श्रेणी थप्नुहोस्';
  @override
  String get categoryRename => 'श्रेणीको नाम बदल्नुहोस्';
  @override
  String get categoryNameEn => 'अंग्रेजी नाम';
  @override
  String get categoryNameNe => 'नेपाली नाम';
  @override
  String get categoryDesk => 'वडा डेस्क';
  @override
  String get categoryIcon => 'आइकन';
  @override
  String get categoryInactive => 'निष्क्रिय';
  @override
  String get categoryBuiltIn => 'पूर्वनिर्धारित';
  @override
  String get categoryReset => 'पूर्वनिर्धारित श्रेणी पुनर्स्थापना';
  @override
  String get categoryResetConfirm =>
      'पूर्वनिर्धारित उपश्रेणी फेरि सक्रिय हुनेछन् र थपिएका उपश्रेणी सूचीबाट '
      'हट्नेछन्। पहिले पेश भएका रिपोर्टको श्रेणी यथावत् रहन्छ।';
  @override
  String get categorySaved => 'श्रेणी सूची सुरक्षित भयो।';
  @override
  String get categorySaveFailed =>
      'सूची सुरक्षित गर्न सकिएन। जडान जाँच गरी फेरि प्रयास गर्नुहोस्।';
  @override
  String get categoryNoItems => 'अझै कुनै श्रेणी छैन। पहिलो थप्नुहोस्।';
  @override
  String get categorySubcategories => 'उपश्रेणी';
  @override
  String get categoryAddSubcategory => 'उपश्रेणी थप्नुहोस्';
  @override
  String get categoryRenameSubcategory => 'उपश्रेणीको नाम बदल्नुहोस्';
  @override
  String get categoryNoSubcategories => 'यो समूहमा अझै कुनै उपश्रेणी छैन।';
  @override
  String get categoryGroupOff => 'समूह बन्द';

  // ── Municipality dashboard ────────────────────────────────────────────────
  @override
  String get muniDashboardTitle => 'नगरपालिका ड्यासबोर्ड';
  @override
  String get muniOverview => 'नगरपालिका अवलोकन';
  @override
  String get muniSummaryTotal => 'कुल रिपोर्ट';
  @override
  String get muniSummaryEscalated => 'माथि पठाइएका';
  @override
  String get muniSummaryReopened => 'पुनः खोलिएका';
  @override
  String get muniSummaryOpen => 'खुला';
  @override
  String get muniSummaryResolved => 'समाधान भएका';
  @override
  String get muniQuickActions => 'छिटो काम';
  @override
  String get muniQuickEscalated => 'माथि पठाइएका रिपोर्ट';
  @override
  String get muniQuickReopened => 'पुनः खोलिएका रिपोर्ट';
  @override
  String get muniReportsByWard => 'वडाअनुसार रिपोर्ट';
  @override
  String get muniNoReportsYet => 'यो नगरपालिकामा अहिलेसम्म कुनै रिपोर्ट छैन।';
  @override
  String get muniReportsTitle => 'रिपोर्टहरू';
  @override
  String get muniReportsSubtitle => 'तपाईंको नगरपालिकाका सबै वडा';
  @override
  String get muniEscalatedTitle => 'माथि पठाइएका';
  @override
  String get muniEscalatedSubtitle => 'वडाले माथि पठाएका रिपोर्ट';
  @override
  String get muniSearchHint => 'कोड, विवरण वा वडा खोज्नुहोस्';
  @override
  String get muniSortLabel => 'क्रम';
  @override
  String get muniSortOldest => 'पहिले पुरानो';
  @override
  String get muniSortNewest => 'नयाँ पहिले';
  @override
  String get muniSortPriority => 'प्राथमिकता';
  @override
  String get muniSortWard => 'वडा';
  @override
  String get muniFilterAll => 'सबै';
  @override
  String get muniFilterStatusAll => 'सबै स्थिति';
  @override
  String get muniFilterEscalated => 'माथि पठाइएका';
  @override
  String get muniFilterReopened => 'पुनः खोलिएका';
  @override
  String get muniFilterOpen => 'खुला';
  @override
  String get muniFilterResolved => 'समाधान भएका';
  @override
  String get muniFilterWard => 'वडा';
  @override
  String get muniFilterAllWards => 'सबै वडा';
  @override
  String get muniFilterCategory => 'वर्ग';
  @override
  String get muniFilterAllCategories => 'सबै वर्ग';
  @override
  String get muniFilterPriority => 'प्राथमिकता';
  @override
  String get muniFilterAllPriorities => 'सबै प्राथमिकता';
  @override
  String get muniFilterDate => 'मिति अवधि';
  @override
  String get muniFilterAnyDate => 'कुनै पनि मिति';
  @override
  String get muniClearFilters => 'फिल्टर हटाउनुहोस्';
  @override
  String get muniNoMatch => 'यी फिल्टरसँग कुनै रिपोर्ट मिलेन';
  @override
  String get muniNoMatchHint =>
      'अझ धेरै रिपोर्ट हेर्न फिल्टर बदल्नुहोस् वा हटाउनुहोस्।';
  @override
  String get muniLoadError => 'नगरपालिकाका रिपोर्ट लोड भएन।';
  @override
  String get muniRetry => 'फेरि प्रयास';
  @override
  String get muniNothingEscalated => 'अहिले माथि पठाइएको केही छैन';
  @override
  String get muniNothingEscalatedHint =>
      'वडाले पुनः खोलिएको रिपोर्ट माथि पठाउँदा यहाँ देखिन्छ।';
  @override
  String get muniView => 'हेर्नुहोस्';
  @override
  String get muniBadgeEscalated => 'माथि पठाइयो';
  @override
  String get muniBadgeReopened => 'पुनः खोलियो';
  @override
  String get muniBadgeReinspection => 'पुनः निरीक्षण';
  @override
  String get muniSlaOverdue => 'SLA ढिलो';
  @override
  String get muniSlaOnTrack => 'SLA समयमा';
  @override
  String get muniSlaDone => 'SLA बन्द';
  @override
  String get muniCaseTitle => 'रिपोर्ट विवरण';
  @override
  String get muniOriginalIssue => 'पहिलेको समस्या';
  @override
  String get muniCitizenReopen => 'नागरिकले पुनः खोलेको';
  @override
  String get muniCitizenNote => 'नागरिकको टिप्पणी';
  @override
  String get muniWardResolution => 'वडाको समाधान';
  @override
  String get muniResolutionNote => 'समाधान टिप्पणी';
  @override
  String get muniEscalation => 'माथि पठाइएको';
  @override
  String get muniEscalationReason => 'कारण';
  @override
  String get muniEscalationNote => 'टिप्पणी';
  @override
  String get muniOfficerResponse => 'वडाको जवाफ';
  @override
  String get muniWardOfficer => 'वडा अधिकारी';
  @override
  String get muniProgressNotes => 'अपडेटहरू';
  @override
  String get muniNoUpdates => 'अहिलेसम्म कुनै अपडेट छैन।';
  @override
  String get muniViewTimeline => 'समयरेखा हेर्नुहोस्';
  @override
  String get muniAddNote => 'वडाका लागि टिप्पणी';
  @override
  String get muniAddNoteHint => 'वडाका लागि टिप्पणी वा निर्देशन लेख्नुहोस्';
  @override
  String get muniSendNote => 'टिप्पणी पठाउनुहोस्';
  @override
  String get muniNoteSent => 'टिप्पणी वडामा पठाइयो।';
  @override
  String get muniCloseReport => 'रिपोर्ट बन्द गर्नुहोस्';
  @override
  String get muniCloseReportHint => 'यो रिपोर्ट बन्द गर्ने कारण लेख्नुहोस्';
  @override
  String get muniClosed => 'रिपोर्ट बन्द भयो। नागरिकलाई जानकारी दिइयो।';
  @override
  String get muniReassign => 'अर्को वडामा पठाउनुहोस्';
  @override
  String get muniReassignHint => 'नयाँ वडा छान्नुहोस्';
  @override
  String get muniReassignNoteHint => 'नयाँ वडाका लागि टिप्पणी लेख्नुहोस्';
  @override
  String get muniReassignConfirm => 'रिपोर्ट सार्नुहोस्';
  @override
  String get muniReassigned => 'रिपोर्ट अर्को वडामा सारियो।';
  @override
  String get muniActionFailed => 'सुरक्षित भएन। फेरि प्रयास गर्नुहोस्।';
  @override
  String get muniNoteTooShort => 'कम्तीमा ५ अक्षर लेख्नुहोस्।';
  @override
  String get muniProfileTitle => 'प्रोफाइल';
  @override
  String get muniAccountSection => 'खाता';
  @override
  String get muniAccessLevel => 'पहुँच स्तर';
  @override
  String get muniAccessValue => 'नगरपालिका';
  @override
  String get muniMunicipalityLabel => 'नगरपालिका';
  @override
  String get muniSignedIn => 'साइन इन';
  @override
  String get muniSignOut => 'साइन आउट';
  @override
  String get muniPickWard => 'वडा छान्नुहोस्';
  @override
  String get muniStatusUnderReview => 'समीक्षामा';
  @override
  String get muniStatusAccepted => 'स्वीकृत';
  @override
  String get muniStatusAssigned => 'तोकिएको';
  @override
  String get muniStatusRejected => 'अस्वीकृत';
  @override
  String get muniStatusAwaiting => 'स्वीकृति बाँकी';
  @override
  String muniNewEscalations(int count) => count == 1
      ? '1 नयाँ रिपोर्ट वडाबाट माथि आयो'
      : '$count नयाँ रिपोर्ट वडाबाट माथि आए';
  @override
  String muniEscalatedSection(int count) => 'नगरपालिकामा माथि पठाइएका ($count)';
  @override
  String muniReopenedSection(int count) => 'पुनः खोलिएका रिपोर्ट ($count)';
  @override
  String muniWaitingFor(String age) => '$ageदेखि पर्खाइमा';
  @override
  String muniWardLabel(int ward) => 'वडा $ward';
}
