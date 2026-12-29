import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../model/department_qa_event.dart';
import '../repo/department_qa_service.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';

/// Department quality assurance metrics: every re-opened report the worker
/// logged, grouped by event, with the ward's 24-hour reply time.
class DepartmentQaScreen extends StatefulWidget {
  const DepartmentQaScreen({super.key, this.service});

  /// Overridable for tests.
  final DepartmentQaService? service;

  @override
  State<DepartmentQaScreen> createState() => _DepartmentQaScreenState();
}

class _DepartmentQaScreenState extends State<DepartmentQaScreen> {
  List<DepartmentQaEvent> _events = const [];
  bool _loading = true;

  DepartmentQaService get _service =>
      widget.service ?? DepartmentQaService.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final events = await _service.loadEvents();
    if (!mounted) return;
    setState(() {
      _events = events;
      _loading = false;
    });
  }

  int _count(String event) => _events.where((e) => e.event == event).length;

  double? get _averageReplyHours {
    final values = [
      for (final event in _events)
        if (event.event == 'responded' && event.responseHours != null)
          event.responseHours!,
    ];
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }

  String _formatWhen(DateTime? value) {
    if (value == null) return '';
    final local = value.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${local.day}/${local.month}/${local.year} $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final average = _averageReplyHours;
    final avgLabel = average == null
        ? '—'
        : average < 1
        ? '${(average * 60).round()}m'
        : '${average.toStringAsFixed(1)}h';
    final withinWindow = _events
        .where((e) => e.event == 'responded' && e.answeredWithinWindow == true)
        .length;
    final replies = _count('responded');

    return Scaffold(
      backgroundColor: tokens.background,
      body: NsBackground(
        staff: true,
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 16, 8),
                child: Row(
                  children: [
                    const NsBackButton(),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Department QA',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                              color: tokens.heading,
                            ),
                          ),
                          Text(
                            'Dispute metrics for every ward desk',
                            style: TextStyle(
                              fontSize: 12,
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
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 580),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  _MetricCard(
                                    label: 'Re-opened',
                                    value: '${_count('reopened')}',
                                  ),
                                  _MetricCard(
                                    label: 'Officer replies',
                                    value: '$replies',
                                  ),
                                  _MetricCard(
                                    label: 'Avg reply time',
                                    value: avgLabel,
                                  ),
                                  _MetricCard(
                                    label: 'Replies in 24h',
                                    value: replies == 0
                                        ? '—'
                                        : '$withinWindow/$replies',
                                  ),
                                  _MetricCard(
                                    label: 'Re-inspections',
                                    value: '${_count('reinspection_scheduled')}',
                                  ),
                                  _MetricCard(
                                    label: 'Escalations',
                                    value: '${_count('escalated')}',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),
                              Text(
                                'Recent dispute events',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.heading,
                                ),
                              ),
                              const SizedBox(height: 8),
                              if (_loading)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 32,
                                  ),
                                  child: Center(
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: tokens.accentText,
                                    ),
                                  ),
                                )
                              else if (_events.isEmpty)
                                Container(
                                  key: const Key('department-qa-empty'),
                                  padding: const EdgeInsets.all(18),
                                  decoration: BoxDecoration(
                                    color: tokens.surface,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: tokens.hairline),
                                  ),
                                  child: Text(
                                    'No dispute events logged yet. A row is '
                                    'added when a citizen re-opens a report '
                                    'and when the ward answers, schedules a '
                                    're-inspection, or escalates it.',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      height: 1.4,
                                      color: tokens.muted,
                                    ),
                                  ),
                                )
                              else
                                for (final event in _events) ...[
                                  _EventRow(
                                    event: event,
                                    when: _formatWhen(event.createdAt),
                                  ),
                                  const SizedBox(height: 8),
                                ],
                            ],
                          ),
                        ),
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
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Container(
      width: 128,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairline.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event, required this.when});

  final DepartmentQaEvent event;
  final String when;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final (IconData icon, String detail) = switch (event.event) {
      'reopened' => (
        Icons.restart_alt_rounded,
        'Ward ${event.ward} · ${event.department}',
      ),
      'responded' => (
        Icons.reply_rounded,
        event.responseHours == null
            ? 'Ward ${event.ward} · ${event.department}'
            : 'Ward ${event.ward} · replied in '
                  '${event.responseHours!.toStringAsFixed(1)}h',
      ),
      'reinspection_scheduled' => (
        Icons.event_available_rounded,
        'Ward ${event.ward} · ${event.department}',
      ),
      'escalated' => (
        Icons.escalator_warning_rounded,
        'Ward ${event.ward} · ${event.department}',
      ),
      'resolved_after_dispute' => (
        Icons.task_alt_rounded,
        'Ward ${event.ward} · closed after dispute',
      ),
      _ => (Icons.fact_check_rounded, 'Ward ${event.ward}'),
    };
    return Container(
      key: Key('department-qa-event-${event.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairline.withValues(alpha: 0.7)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: tokens.mint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: tokens.accentText),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.eventLabel,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: tokens.heading,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    detail,
                    if (event.trackingCode.isNotEmpty) event.trackingCode,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
          ),
          if (when.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(
              when,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
