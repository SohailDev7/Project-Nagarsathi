import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../model/municipality.dart';
import '../repo/account_switcher_service.dart';
import '../repo/session_service.dart';
import '../repo/staff_auth_service.dart';
import '../viewmodel/municipality_home_view_model.dart';
import '../widgets/municipality_report_card.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_entrance.dart';
import '../widgets/ns_ios_widgets.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_text_field.dart';
import 'municipality_case_detail_screen.dart';
import 'staff_login_screen.dart';

/// Municipality dashboard: every ward of one municipality in one place.
///
/// Focuses on escalated and re-opened reports, with ward drilldown, search,
/// filters and simple actions on escalated reports.
class MunicipalityHomeScreen extends StatelessWidget {
  const MunicipalityHomeScreen({
    super.key,
    required this.staffIdentifier,
    required this.municipality,
  });

  final String staffIdentifier;
  final Municipality municipality;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<MunicipalityHomeViewModel>(
      create: (_) =>
          MunicipalityHomeViewModel(municipality: municipality)..start(),
      child: _MunicipalityHomeView(
        staffIdentifier: staffIdentifier,
        municipality: municipality,
      ),
    );
  }
}

class _MunicipalityHomeView extends StatefulWidget {
  const _MunicipalityHomeView({
    required this.staffIdentifier,
    required this.municipality,
  });

  final String staffIdentifier;
  final Municipality municipality;

  @override
  State<_MunicipalityHomeView> createState() => _MunicipalityHomeViewState();
}

class _MunicipalityHomeViewState extends State<_MunicipalityHomeView> {
  final TextEditingController _searchController = TextEditingController();
  int _tab = 0;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _selectTab(MunicipalityHomeViewModel vm, int index) {
    if (index == 2) vm.markEscalationsRead();
    if (index == _tab) return;
    HapticFeedback.selectionClick();
    setState(() => _tab = index);
  }

  Future<void> _signOut() async {
    await AccountSwitcherService.instance.clearAll();
    await StaffAuthService.signOut();
    await const SessionService().clearStaffSession();
    await const SessionService().saveRememberMe(false);
    await const SessionService().saveAppLock(false);
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      NsPageRoute<void>(
        style: NsTransitionStyle.fade,
        builder: (_) => const StaffLoginScreen(),
      ),
      (route) => false,
    );
  }

  void _openReportsForWard(MunicipalityHomeViewModel vm, int? ward) {
    vm.clearFilters();
    _searchController.clear();
    vm.setWardFilter(ward);
    vm.setStatusFilter(MunicipalityStatusFilter.all);
    setState(() => _tab = 1);
  }

  void _openReopened(MunicipalityHomeViewModel vm) {
    vm.clearFilters();
    _searchController.clear();
    vm.setStatusFilter(MunicipalityStatusFilter.reopened);
    setState(() => _tab = 1);
  }

  void _clearAll(MunicipalityHomeViewModel vm) {
    _searchController.clear();
    vm.clearFilters();
  }

  Future<void> _pickWard(
    MunicipalityHomeViewModel vm,
    AppStrings strings,
  ) async {
    final selected = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            ListTile(
              title: Text(strings.muniFilterAllWards),
              trailing: vm.wardFilter == null
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.of(sheetContext).pop(-1),
            ),
            for (final ward in vm.availableWards)
              ListTile(
                title: Text(strings.muniWardLabel(ward)),
                trailing: Text('${vm.wardCounts[ward] ?? 0}'),
                selected: vm.wardFilter == ward,
                onTap: () => Navigator.of(sheetContext).pop(ward),
              ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    vm.setWardFilter(selected == -1 ? null : selected);
  }

  Future<void> _pickCategory(
    MunicipalityHomeViewModel vm,
    AppStrings strings,
  ) async {
    final selected =
        await showModalBottomSheet<MunicipalityCategoryFilter>(
          context: context,
          backgroundColor: NsColors.of(context).surface,
          showDragHandle: true,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          builder: (sheetContext) => SafeArea(
            top: false,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                for (final category in MunicipalityCategoryFilter.values)
                  ListTile(
                    title: Text(municipalityCategoryLabel(category, strings)),
                    trailing: vm.categoryFilter == category
                        ? const Icon(Icons.check_rounded)
                        : null,
                    onTap: () => Navigator.of(sheetContext).pop(category),
                  ),
              ],
            ),
          ),
        );
    if (selected == null) return;
    vm.setCategoryFilter(selected);
  }

  Future<void> _pickPriority(
    MunicipalityHomeViewModel vm,
    AppStrings strings,
  ) async {
    final selected = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            ListTile(
              title: Text(strings.muniFilterAllPriorities),
              trailing: vm.priorityFilter == null
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.of(sheetContext).pop(-1),
            ),
            for (final priority in ReportPriority.values.reversed)
              ListTile(
                title: Text(priority.label),
                trailing: vm.priorityFilter == priority
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.of(sheetContext).pop(priority.rank),
              ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    ReportPriority? priority;
    for (final value in ReportPriority.values) {
      if (value.rank == selected) priority = value;
    }
    vm.setPriorityFilter(priority);
  }

  Future<void> _pickDateRange(MunicipalityHomeViewModel vm) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange:
          vm.fromDate != null && vm.toDate != null
          ? DateTimeRange(start: vm.fromDate!, end: vm.toDate!)
          : null,
    );
    if (picked == null) return;
    vm.setDateRange(
      DateTime(picked.start.year, picked.start.month, picked.start.day),
      DateTime(
        picked.end.year,
        picked.end.month,
        picked.end.day,
        23,
        59,
        59,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<MunicipalityHomeViewModel>();
    return Scaffold(
      bottomNavigationBar: _MunicipalityNavBar(
        index: _tab,
        unreadCount: vm.unreadEscalatedCount,
        onSelected: (index) => _selectTab(vm, index),
      ),
      body: NsBackground(
        staff: true,
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: NsEntrance(
            child: switch (_tab) {
              1 => _buildReports(context, vm),
              2 => _buildEscalated(context, vm),
              3 => _buildProfile(context, vm),
              _ => _buildHome(context, vm),
            },
          ),
        ),
      ),
    );
  }

  Widget _page(List<Widget> children) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }

  Widget _errorCard(
    MunicipalityHomeViewModel vm,
    AppStrings strings,
  ) {
    final tokens = NsColors.of(context);
    return NsCard(
      key: const Key('municipality-error'),
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, size: 30, color: tokens.muted),
          const SizedBox(height: 8),
          Text(
            strings.muniLoadError,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const Key('municipality-retry'),
            onPressed: vm.retry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(strings.muniRetry),
          ),
        ],
      ),
    );
  }

  Widget _sortChips(
    MunicipalityHomeViewModel vm,
    AppStrings strings,
  ) {
    final tokens = NsColors.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Text(
            strings.muniSortLabel,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: tokens.muted,
            ),
          ),
          const SizedBox(width: 8),
          for (final sort in MunicipalityReportsSort.values) ...[
            ChoiceChip(
              key: Key('municipality-sort-${sort.name}'),
              label: Text(municipalitySortLabel(sort, strings)),
              selected: vm.sort == sort,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onSelected: (_) => vm.setSort(sort),
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }

  Widget _buildHome(
    BuildContext context,
    MunicipalityHomeViewModel vm,
  ) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final municipality = widget.municipality;
    final counts = vm.wardCounts;

    return _page([
      Text(
        municipality.name,
        style: TextStyle(
          fontSize: 28,
          height: 1.1,
          fontWeight: FontWeight.w700,
          color: tokens.heading,
          letterSpacing: -0.6,
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Flexible(
            child: NsChip(
              label: '${municipality.code} · ${strings.muniAccessValue}',
              tone: NsChipTone.green,
              compact: true,
            ),
          ),
          const SizedBox(width: 8),
          NsChip(
            label: strings.muniDashboardTitle,
            tone: NsChipTone.muted,
            compact: true,
          ),
        ],
      ),
      if (vm.hasNewEscalations) ...[
        const SizedBox(height: 16),
        Container(
          key: const Key('municipality-new-escalation-banner'),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: tokens.amberSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.amberText.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              Icon(
                Icons.notifications_active_rounded,
                size: 18,
                color: tokens.amberText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  strings.muniNewEscalations(vm.unreadEscalatedCount),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: tokens.amberText,
                  ),
                ),
              ),
              TextButton(
                key: const Key('municipality-new-escalation-view'),
                onPressed: () => _selectTab(vm, 2),
                child: Text(strings.muniView),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 22),
      NsIosSectionTitle(strings.muniOverview),
      LayoutBuilder(
        builder: (context, constraints) {
          final width = (constraints.maxWidth - 12) / 2;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _SummaryCard(
                key: const Key('municipality-summary-total'),
                width: width,
                icon: Icons.inbox_rounded,
                label: strings.muniSummaryTotal,
                value: vm.totalCount,
              ),
              _SummaryCard(
                key: const Key('municipality-summary-escalated'),
                width: width,
                icon: Icons.escalator_warning_rounded,
                label: strings.muniSummaryEscalated,
                value: vm.escalatedCount,
                emphasis: true,
              ),
              _SummaryCard(
                key: const Key('municipality-summary-reopened'),
                width: width,
                icon: Icons.restart_alt_rounded,
                label: strings.muniSummaryReopened,
                value: vm.reopenedCount,
                emphasis: vm.reopenedCount > 0,
              ),
              _SummaryCard(
                key: const Key('municipality-summary-open'),
                width: width,
                icon: Icons.folder_open_rounded,
                label: strings.muniSummaryOpen,
                value: vm.openCount,
              ),
              _SummaryCard(
                key: const Key('municipality-summary-resolved'),
                width: width,
                icon: Icons.task_alt_rounded,
                label: strings.muniSummaryResolved,
                value: vm.resolvedCount,
              ),
            ],
          );
        },
      ),
      const SizedBox(height: 24),
      NsIosSectionTitle(strings.muniQuickActions),
      NsIosGroup(
        children: [
          NsIosRow(
            key: const Key('municipality-quick-escalated'),
            icon: Icons.escalator_warning_rounded,
            title: strings.muniQuickEscalated,
            trailing: _CountText('${vm.escalatedCount}'),
            chevron: true,
            onTap: () => _selectTab(vm, 2),
          ),
          NsIosRow(
            key: const Key('municipality-quick-reopened'),
            icon: Icons.restart_alt_rounded,
            title: strings.muniQuickReopened,
            trailing: _CountText('${vm.reopenedCount}'),
            chevron: true,
            onTap: () => _openReopened(vm),
          ),
        ],
      ),
      const SizedBox(height: 24),
      NsIosSectionTitle(strings.muniReportsByWard),
      if (vm.isLoading)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (vm.error != null)
        _errorCard(vm, strings)
      else if (counts.isEmpty)
        NsCard(
          key: const Key('municipality-empty'),
          padding: const EdgeInsets.all(20),
          child: Text(
            strings.muniNoReportsYet,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
        )
      else
        NsIosGroup(
          children: [
            for (final entry in counts.entries)
              NsIosRow(
                key: Key('municipality-ward-${entry.key}'),
                icon: Icons.location_on_rounded,
                title: strings.muniWardLabel(entry.key),
                trailing: _CountText('${entry.value}'),
                chevron: true,
                onTap: () => _openReportsForWard(vm, entry.key),
              ),
          ],
        ),
    ]);
  }

  Widget _buildReports(
    BuildContext context,
    MunicipalityHomeViewModel vm,
  ) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final reports = vm.filteredReports;

    return _page([
      Text(
        strings.muniReportsTitle,
        style: TextStyle(
          fontSize: 28,
          height: 1.1,
          fontWeight: FontWeight.w700,
          color: tokens.heading,
          letterSpacing: -0.6,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        strings.muniReportsSubtitle,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: tokens.muted,
        ),
      ),
      const SizedBox(height: 16),
      NsTextField(
        key: const Key('municipality-search'),
        controller: _searchController,
        label: strings.muniSearchHint,
        hint: strings.muniSearchHint,
        icon: Icons.search_rounded,
        textInputAction: TextInputAction.search,
        onChanged: vm.setSearch,
      ),
      const SizedBox(height: 12),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final status in MunicipalityStatusFilter.values) ...[
              ChoiceChip(
                key: Key('municipality-status-${status.name}'),
                label: Text(_statusFilterLabel(status, strings)),
                selected: vm.statusFilter == status,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onSelected: (_) => vm.setStatusFilter(status),
              ),
              const SizedBox(width: 6),
            ],
          ],
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          _FilterButton(
            key: const Key('municipality-filter-ward'),
            icon: Icons.location_on_rounded,
            label: vm.wardFilter == null
                ? strings.muniFilterAllWards
                : strings.muniWardLabel(vm.wardFilter!),
            active: vm.wardFilter != null,
            onTap: () => _pickWard(vm, strings),
          ),
          _FilterButton(
            key: const Key('municipality-filter-category'),
            icon: Icons.category_rounded,
            label: municipalityCategoryLabel(vm.categoryFilter, strings),
            active: vm.categoryFilter != MunicipalityCategoryFilter.all,
            onTap: () => _pickCategory(vm, strings),
          ),
          _FilterButton(
            key: const Key('municipality-filter-priority'),
            icon: Icons.flag_rounded,
            label: vm.priorityFilter == null
                ? strings.muniFilterAllPriorities
                : vm.priorityFilter!.label,
            active: vm.priorityFilter != null,
            onTap: () => _pickPriority(vm, strings),
          ),
          _FilterButton(
            key: const Key('municipality-filter-date'),
            icon: Icons.date_range_rounded,
            label: vm.fromDate == null || vm.toDate == null
                ? strings.muniFilterAnyDate
                : '${_shortDate(vm.fromDate!)} – ${_shortDate(vm.toDate!)}',
            active: vm.fromDate != null || vm.toDate != null,
            onTap: () => _pickDateRange(vm),
          ),
          if (vm.hasActiveFilters)
            TextButton(
              key: const Key('municipality-clear-filters'),
              onPressed: () => _clearAll(vm),
              child: Text(strings.muniClearFilters),
            ),
        ],
      ),
      const SizedBox(height: 10),
      _sortChips(vm, strings),
      const SizedBox(height: 12),
      if (vm.isLoading)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 28),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (vm.error != null)
        _errorCard(vm, strings)
      else if (reports.isEmpty)
        NsCard(
          key: const Key('municipality-no-match'),
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Icon(Icons.search_off_rounded, size: 36, color: tokens.muted),
              const SizedBox(height: 8),
              Text(
                strings.muniNoMatch,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: tokens.heading,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                strings.muniNoMatchHint,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
              ),
              if (vm.hasActiveFilters) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => _clearAll(vm),
                  child: Text(strings.muniClearFilters),
                ),
              ],
            ],
          ),
        )
      else
        for (var i = 0; i < reports.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          MunicipalityReportCard(
            report: reports[i],
            strings: strings,
            onTap: () => _openDetail(vm, reports[i]),
          ),
        ],
    ]);
  }

  Widget _buildEscalated(
    BuildContext context,
    MunicipalityHomeViewModel vm,
  ) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final escalated = vm.escalatedReports;
    final reopened = vm.reopenedReports;

    return _page([
      Text(
        strings.muniEscalatedTitle,
        style: TextStyle(
          fontSize: 28,
          height: 1.1,
          fontWeight: FontWeight.w700,
          color: tokens.heading,
          letterSpacing: -0.6,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        '${widget.municipality.name} · ${strings.muniEscalatedSubtitle}',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: tokens.muted,
        ),
      ),
      const SizedBox(height: 16),
      _sortChips(vm, strings),
      const SizedBox(height: 14),
      if (vm.isLoading)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 28),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (vm.error != null)
        _errorCard(vm, strings)
      else if (escalated.isEmpty && reopened.isEmpty)
        NsCard(
          key: const Key('municipality-escalated-empty'),
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Icon(Icons.inbox_rounded, size: 36, color: tokens.muted),
              const SizedBox(height: 8),
              Text(
                strings.muniNothingEscalated,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: tokens.heading,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                strings.muniNothingEscalatedHint,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
              ),
            ],
          ),
        )
      else ...[
        if (escalated.isNotEmpty) ...[
          NsIosSectionTitle(strings.muniEscalatedSection(escalated.length)),
          for (var i = 0; i < escalated.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            MunicipalityReportCard(
              report: escalated[i],
              strings: strings,
              onTap: () => _openDetail(vm, escalated[i]),
            ),
          ],
          const SizedBox(height: 20),
        ],
        if (reopened.isNotEmpty) ...[
          NsIosSectionTitle(strings.muniReopenedSection(reopened.length)),
          for (var i = 0; i < reopened.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            MunicipalityReportCard(
              report: reopened[i],
              strings: strings,
              onTap: () => _openDetail(vm, reopened[i]),
            ),
          ],
        ],
      ],
    ]);
  }

  Widget _buildProfile(
    BuildContext context,
    MunicipalityHomeViewModel vm,
  ) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final valueStyle = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: tokens.muted,
    );
    final municipality = widget.municipality;

    return _page([
      Text(
        strings.muniProfileTitle,
        style: TextStyle(
          fontSize: 28,
          height: 1.1,
          fontWeight: FontWeight.w700,
          color: tokens.heading,
          letterSpacing: -0.6,
        ),
      ),
      const SizedBox(height: 22),
      NsIosSectionTitle(strings.muniAccountSection),
      NsIosGroup(
        children: [
          NsIosRow(
            icon: Icons.account_balance_rounded,
            title: strings.muniAccessLevel,
            trailing: _TrailingText(
              strings.muniAccessValue,
              style: valueStyle,
            ),
          ),
          NsIosRow(
            icon: Icons.location_city_rounded,
            title: strings.muniMunicipalityLabel,
            trailing: _TrailingText(
              '${municipality.name} (${municipality.code})',
              style: valueStyle,
            ),
          ),
          NsIosRow(
            icon: Icons.alternate_email_rounded,
            title: strings.muniSignedIn,
            trailing: _TrailingText(widget.staffIdentifier, style: valueStyle),
          ),
        ],
      ),
      const SizedBox(height: 26),
      NsIosGroup(
        children: [
          NsIosRow(
            icon: Icons.logout_rounded,
            title: strings.muniSignOut,
            danger: true,
            onTap: _signOut,
          ),
        ],
      ),
    ]);
  }

  void _openDetail(MunicipalityHomeViewModel vm, SubmittedReport report) {
    Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => MunicipalityCaseDetailScreen(
          report: report,
          viewModel: vm,
        ),
      ),
    );
  }

  static String _statusFilterLabel(
    MunicipalityStatusFilter filter,
    AppStrings strings,
  ) => switch (filter) {
    MunicipalityStatusFilter.all => strings.muniFilterAll,
    MunicipalityStatusFilter.escalated => strings.muniFilterEscalated,
    MunicipalityStatusFilter.reopened => strings.muniFilterReopened,
    MunicipalityStatusFilter.open => strings.muniFilterOpen,
    MunicipalityStatusFilter.resolved => strings.muniFilterResolved,
  };

  static String _shortDate(DateTime date) =>
      '${date.day}/${date.month}/${date.year}';
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    super.key,
    required this.width,
    required this.icon,
    required this.label,
    required this.value,
    this.emphasis = false,
  });

  final double width;
  final IconData icon;
  final String label;
  final int value;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final accent = emphasis ? tokens.amberText : tokens.accentText;
    final surface = emphasis ? tokens.amberSurface : tokens.mint;
    return SizedBox(
      width: width,
      child: NsCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 19, color: accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$value',
                    style: TextStyle(
                      fontSize: 22,
                      height: 1.1,
                      fontWeight: FontWeight.w800,
                      color: tokens.heading,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                      color: tokens.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Material(
      color: active ? tokens.mint : tokens.surface,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active ? tokens.accentText : tokens.hairline,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 15,
                color: active ? tokens.accentText : tokens.muted,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: active ? tokens.accentText : tokens.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CountText extends StatelessWidget {
  const _CountText(this.value);

  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Text(
      value,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: tokens.muted,
      ),
    );
  }
}

class _TrailingText extends StatelessWidget {
  const _TrailingText(this.value, {required this.style});

  final String value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 170),
      child: Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.right,
        style: style,
      ),
    );
  }
}

class _MunicipalityNavBar extends StatelessWidget {
  const _MunicipalityNavBar({
    required this.index,
    required this.onSelected,
    required this.unreadCount,
  });

  final int index;
  final ValueChanged<int> onSelected;
  final int unreadCount;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: tokens.surface,
          border: Border(
            top: BorderSide(color: tokens.hairline, width: 0.66),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
        child: Row(
          children: [
            _NavItem(
              key: const Key('municipality-nav-home'),
              icon: Icons.home_outlined,
              activeIcon: Icons.home_rounded,
              label: strings.navHome,
              active: index == 0,
              onTap: () => onSelected(0),
            ),
            _NavItem(
              key: const Key('municipality-nav-reports'),
              icon: Icons.assignment_outlined,
              activeIcon: Icons.assignment_rounded,
              label: strings.navReports,
              active: index == 1,
              onTap: () => onSelected(1),
            ),
            _NavItem(
              key: const Key('municipality-nav-escalated'),
              icon: Icons.escalator_warning_outlined,
              activeIcon: Icons.escalator_warning_rounded,
              label: strings.muniEscalatedTitle,
              active: index == 2,
              badgeCount: unreadCount > 0 ? unreadCount : 0,
              badgeKey: const Key('municipality-escalated-badge'),
              onTap: () => onSelected(2),
            ),
            _NavItem(
              key: const Key('municipality-nav-profile'),
              icon: Icons.person_outline_rounded,
              activeIcon: Icons.person_rounded,
              label: strings.navProfile,
              active: index == 3,
              onTap: () => onSelected(3),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.activeIcon,
    this.badgeCount = 0,
    this.badgeKey,
  });

  final IconData icon;
  final IconData? activeIcon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final int badgeCount;
  final Key? badgeKey;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = active ? tokens.accentText : tokens.muted;

    return Expanded(
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: active ? tokens.mint : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: active
                              ? AppColors.primary.withValues(
                                  alpha: isDark ? 0.65 : 0.4,
                                )
                              : Colors.transparent,
                          width: 1.5,
                        ),
                      ),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(
                            active ? (activeIcon ?? icon) : icon,
                            size: 21,
                            color: color,
                          ),
                          if (badgeCount > 0)
                            Positioned(
                              top: -5,
                              right: -9,
                              child: Container(
                                key: badgeKey,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.error,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  badgeCount > 99 ? '99+' : '$badgeCount',
                                  style: const TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: color,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
