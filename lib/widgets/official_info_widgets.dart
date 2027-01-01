import 'package:material_ui/material_ui.dart';
import 'package:picons/picons.dart';
import 'package:shimmer/shimmer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/app_strings.dart';
import '../model/official_info.dart';
import 'ns_ranjana_text.dart';

/// Opens an external link, ignoring failures on devices with no browser.
Future<void> openOfficialUrl(String url) async {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return;
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // Leave the screen untouched when no handler is available.
  }
}

String formatOfficialNumber(num? value) {
  if (value == null) return '';
  final isWhole = value is int || value == value.roundToDouble();
  final raw = isWhole ? value.toInt().toString() : value.toString();
  final parts = raw.split('.');
  final digits = parts.first.replaceAllMapped(
    RegExp(r'\B(?=(?:\d{3})+(?!\d))'),
    (_) => ',',
  );
  return parts.length > 1 ? '$digits.${parts[1]}' : digits;
}

/// Brand colours for the official information screens.
///
/// Grouped light and dark surfaces from the app theme, with the brand green
/// kept for accents and primary actions.
@immutable
class OfficialPalette {
  const OfficialPalette({
    required this.page,
    required this.card,
    required this.cardSoft,
    required this.frame,
    required this.forest,
    required this.accent,
    required this.accentSoft,
    required this.primary,
    required this.primaryDeep,
    required this.onPrimary,
    required this.ink,
    required this.muted,
    required this.line,
  });

  final Color page;
  final Color card;
  final Color cardSoft;
  final Color frame;
  final Color forest;
  final Color accent;
  final Color accentSoft;
  final Color primary;
  final Color primaryDeep;
  final Color onPrimary;
  final Color ink;
  final Color muted;
  final Color line;

  static const light = OfficialPalette(
    page: Color(0xFFF2F2F7),
    card: Color(0xFFFFFFFF),
    cardSoft: Color(0xFFE6F4D8),
    frame: Color(0xFFE5E5EA),
    forest: Color(0xFF163B2B),
    accent: Color(0xFF2B6900),
    accentSoft: Color(0xFF89E219),
    primary: Color(0xFF58CC02),
    primaryDeep: Color(0xFF2A7200),
    onPrimary: Color(0xFF163B2B),
    ink: Color(0xFF1C1C1E),
    muted: Color(0xFF636366),
    line: Color(0xFFE5E5EA),
  );

  static const dark = OfficialPalette(
    page: Color(0xFF000000),
    card: Color(0xFF1C1C1E),
    cardSoft: Color(0xFF1E2B25),
    frame: Color(0xFF38383A),
    forest: Color(0xFF0A1A12),
    accent: Color(0xFF30D158),
    accentSoft: Color(0xFFC2F08A),
    primary: Color(0xFF58CC02),
    primaryDeep: Color(0xFF89E219),
    onPrimary: Color(0xFF10260D),
    ink: Color(0xFFF2F2F7),
    muted: Color(0xFFA1A1A6),
    line: Color(0xFF2C2C2E),
  );

  static OfficialPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  bool get isDark => page.computeLuminance() < 0.2;
}

/// Plain grouped page background.
class OfficialBackdrop extends StatelessWidget {
  const OfficialBackdrop({super.key, required this.child, this.grand = false});

  final Widget child;
  final bool grand;

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    return ColoredBox(color: p.page, child: child);
  }
}

/// Clean picture header with the title block below the image.
class OfficialHero extends StatefulWidget {
  const OfficialHero({
    super.key,
    required this.ranjanaTitle,
    required this.title,
    required this.nameLine,
    required this.bannerAsset,
    this.otherNameLine,
    this.grand = false,
  });

  final String ranjanaTitle;
  final String title;
  final String nameLine;
  final String? otherNameLine;
  final String bannerAsset;
  final bool grand;

  @override
  State<OfficialHero> createState() => _OfficialHeroState();
}

class _OfficialHeroState extends State<OfficialHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _intro;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _intro = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _intro.value = 1;
    } else {
      _intro.forward();
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    final grand = widget.grand;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: grand ? 228 : 196,
          child: Image.asset(
            widget.bannerAsset,
            fit: BoxFit.cover,
            alignment: const Alignment(0, 0.2),
            errorBuilder: (_, _, _) => ColoredBox(color: p.cardSoft),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
          child: AnimatedBuilder(
            animation: _intro,
            builder: (context, child) {
              final t = Curves.easeOutCubic.transform(_intro.value);
              return Opacity(
                opacity: t.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, (1 - t) * 10),
                  child: child,
                ),
              );
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NsRanjanaText(
                  widget.ranjanaTitle,
                  size: grand ? 38 : 34,
                  color: p.accent,
                ),
                const SizedBox(height: 2),
                Text(
                  widget.title,
                  style: TextStyle(
                    fontSize: grand ? 30 : 28,
                    height: 1.12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.nameLine,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    color: p.muted,
                  ),
                ),
                if ((widget.otherNameLine ?? '').trim().isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    widget.otherNameLine!.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      fontWeight: FontWeight.w400,
                      color: p.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Circular back button that sits over the picture header.
class OfficialHeroBackButton extends StatelessWidget {
  const OfficialHeroBackButton({super.key});

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    return Semantics(
      button: true,
      label: 'Back',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).maybePop(),
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: p.card.withValues(alpha: 0.92),
          ),
          child: Icon(Icons.chevron_left_rounded, size: 28, color: p.accent),
        ),
      ),
    );
  }
}

/// Section heading in grouped-list style.
class OfficialSectionTitle extends StatelessWidget {
  const OfficialSectionTitle(this.label, {super.key, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: p.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 20,
                height: 1.2,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: p.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Quick contact buttons shown under the header.
class OfficialQuickActions extends StatelessWidget {
  const OfficialQuickActions({super.key, required this.actions});

  final List<OfficialQuickAction> actions;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: _QuickActionCard(action: actions[i])),
          ],
        ],
      ),
    );
  }
}

class OfficialQuickAction {
  const OfficialQuickAction({
    required this.icon,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({required this.action});

  final OfficialQuickAction action;

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    final enabled = action.onTap != null;
    return OfficialCard(
      radius: 16,
      onTap: action.onTap,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: enabled ? p.cardSoft : p.frame,
            ),
            child: Icon(
              action.icon,
              size: 22,
              color: enabled ? p.accent : p.muted,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            action.label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.25,
              fontWeight: FontWeight.w600,
              color: enabled ? p.ink : p.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Circle photo with an initials fallback.
class OfficialAvatar extends StatelessWidget {
  const OfficialAvatar({
    super.key,
    required this.person,
    this.size = 64,
  });

  final OfficialPerson person;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: p.cardSoft,
      child: Text(
        person.initials,
        style: TextStyle(
          fontSize: size * 0.32,
          fontWeight: FontWeight.w700,
          color: p.accent,
        ),
      ),
    );
    final url = person.photoUrl.trim();
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(shape: BoxShape.circle),
      child: url.isEmpty
          ? fallback
          : Image.network(
              url,
              fit: BoxFit.cover,
              width: size,
              height: size,
              errorBuilder: (_, _, _) => fallback,
              loadingBuilder: (context, child, progress) =>
                  progress == null ? child : fallback,
            ),
    );
  }
}

/// Card for an official: photo, both names, role, party and contact actions.
class OfficialPersonCard extends StatelessWidget {
  const OfficialPersonCard({
    super.key,
    required this.person,
    this.highlight = false,
  });

  final OfficialPerson person;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final p = OfficialPalette.of(context);
    final nepali = strings.languageCode == 'ne';
    final name = person.name(nepali: nepali);
    final otherName = person.otherName(nepali: nepali);
    final role = person.role(nepali: nepali);
    final note = person.note(nepali: nepali);

    return OfficialCard(
      highlight: highlight,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OfficialAvatar(person: person, size: highlight ? 72 : 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (name.isNotEmpty)
                      Text(
                        name,
                        style: TextStyle(
                          fontSize: 17,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                          letterSpacing: -0.2,
                        ),
                      ),
                    if (otherName.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        otherName,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.3,
                          fontWeight: FontWeight.w400,
                          color: p.muted,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (role.isNotEmpty)
                          _BrandPill(
                            label: role,
                            icon: PiconsFill.identificationBadge,
                            strong: highlight,
                          ),
                        if (person.party.isNotEmpty)
                          _BrandPill(
                            label: '${strings.party}: ${person.party}',
                            icon: PiconsFill.flag,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              note,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w400,
                color: p.muted,
              ),
            ),
          ],
          if (person.phone.isNotEmpty || person.email.isNotEmpty) ...[
            const SizedBox(height: 12),
            _ContactAction(
              icon: PiconsFill.phone,
              label: person.phone,
              onTap: person.phone.isEmpty
                  ? null
                  : () => openOfficialUrl('tel:${person.phone}'),
            ),
            if (person.email.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _ContactAction(
                  icon: PiconsFill.envelope,
                  label: person.email,
                  onTap: () => openOfficialUrl('mailto:${person.email}'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _BrandPill extends StatelessWidget {
  const _BrandPill({
    required this.label,
    required this.icon,
    this.strong = false,
  });

  final String label;
  final IconData icon;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    final bg = strong ? p.cardSoft : p.cardSoft.withValues(alpha: p.isDark ? 0.55 : 0.7);
    final fg = strong ? p.accent : p.ink;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: strong ? p.accent : p.muted),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ContactAction extends StatelessWidget {
  const _ContactAction({
    required this.icon,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(icon, size: 18, color: p.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: p.accent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A labelled info row that lets long values wrap over several lines.
class OfficialInfoTile extends StatelessWidget {
  const OfficialInfoTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: p.cardSoft,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 18, color: p.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: p.muted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    fontWeight: FontWeight.w400,
                    color: onTap == null ? p.ink : p.accent,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          if (onTap != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Icon(PiconsFill.caretRight, size: 18, color: p.muted),
            ),
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      splashColor: p.primary.withValues(alpha: 0.14),
      child: content,
    );
  }
}

/// Official notice row with the title in both languages and an external link.
class OfficialNoticeRow extends StatelessWidget {
  const OfficialNoticeRow({super.key, required this.notice});

  final OfficialNotice notice;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final p = OfficialPalette.of(context);
    final nepali = strings.languageCode == 'ne';
    final title = notice.title(nepali: nepali);
    final other = notice.otherTitle(nepali: nepali);
    if (title.isEmpty && other.isEmpty) return const SizedBox.shrink();
    return InkWell(
      onTap: notice.url.isEmpty ? null : () => openOfficialUrl(notice.url),
      splashColor: p.primary.withValues(alpha: 0.14),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.cardSoft,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(PiconsFill.megaphone, size: 17, color: p.accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title.isNotEmpty ? title : other,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: p.ink,
                    ),
                  ),
                  if (title.isNotEmpty && other.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      other,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        fontWeight: FontWeight.w400,
                        color: p.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (notice.url.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Icon(
                  PiconsFill.arrowSquareOut,
                  size: 17,
                  color: p.muted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Small stat chip used in the profile summary.
class OfficialStatChip extends StatelessWidget {
  const OfficialStatChip({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: p.accent),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: p.muted,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                value,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: p.ink,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ward jump tile used on the municipality screen.
class OfficialWardTile extends StatelessWidget {
  const OfficialWardTile({
    super.key,
    required this.label,
    required this.chairName,
    required this.onTap,
  });

  final String label;
  final String chairName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    return OfficialCard(
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
                if (chairName.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    chairName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      color: p.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Icon(PiconsFill.caretRight, size: 18, color: p.muted),
        ],
      ),
    );
  }
}

/// Department row on the municipality screen.
class OfficialDepartmentRow extends StatelessWidget {
  const OfficialDepartmentRow({
    super.key,
    required this.department,
    required this.nepali,
  });

  final OfficialDepartment department;
  final bool nepali;

  @override
  Widget build(BuildContext context) {
    final name = department.name(nepali: nepali);
    final details = [
      if (department.phone.isNotEmpty) department.phone,
      if (department.address.isNotEmpty) department.address,
    ].join(' · ');
    return OfficialInfoTile(
      icon: PiconsFill.buildings,
      label: name.isNotEmpty ? name : department.nameEn,
      value: details.isNotEmpty
          ? details
          : (nepali && department.nameEn.isNotEmpty ? department.nameEn : ''),
      onTap: department.phone.isEmpty
          ? null
          : () => openOfficialUrl('tel:${department.phone}'),
    );
  }
}

class _OfficialSkeletonLine extends StatelessWidget {
  const _OfficialSkeletonLine({
    required this.widthFactor,
    required this.colors,
    this.height = 11,
  });

  final double widthFactor;
  final OfficialPalette colors;
  final double height;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: widthFactor,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: colors.cardSoft,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }
}

/// Styled loading state for the official screens: shimmer cards, not a spinner.
class OfficialLoading extends StatelessWidget {
  const OfficialLoading({super.key});

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final skeleton = Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var index = 0; index < 3; index++) ...[
                if (index > 0) const SizedBox(height: 12),
                OfficialCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _OfficialSkeletonLine(
                        widthFactor: 0.4,
                        colors: p,
                        height: 12,
                      ),
                      const SizedBox(height: 12),
                      _OfficialSkeletonLine(
                        widthFactor: 0.9,
                        colors: p,
                        height: 10,
                      ),
                      const SizedBox(height: 8),
                      _OfficialSkeletonLine(
                        widthFactor: 0.65,
                        colors: p,
                        height: 10,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (reduceMotion) return ExcludeSemantics(child: skeleton);
    return ExcludeSemantics(
      child: Shimmer.fromColors(
        baseColor: p.cardSoft,
        highlightColor: Color.lerp(p.cardSoft, p.accentSoft, 0.55)!,
        period: const Duration(milliseconds: 1200),
        child: skeleton,
      ),
    );
  }
}

/// Styled error card with a retry button.
class OfficialError extends StatelessWidget {
  const OfficialError({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final p = OfficialPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: OfficialCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(PiconsFill.warning, size: 36, color: p.accent),
                const SizedBox(height: 12),
                Text(
                  strings.officialInfoLoadFailed,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w400,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: onRetry,
                  style: FilledButton.styleFrom(
                    backgroundColor: p.primary,
                    foregroundColor: p.onPrimary,
                    shape: const StadiumBorder(),
                    minimumSize: const Size(88, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                  ),
                  child: Text(
                    strings.retry,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Primary brand button used for map actions.
class OfficialPrimaryButton extends StatelessWidget {
  const OfficialPrimaryButton({
    super.key,
    required this.label,
    required this.icon,
    this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: p.primary,
        foregroundColor: p.onPrimary,
        minimumSize: const Size(0, 46),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Tonal secondary button used beside [OfficialPrimaryButton].
class OfficialSecondaryButton extends StatelessWidget {
  const OfficialSecondaryButton({
    super.key,
    required this.label,
    required this.icon,
    this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: p.cardSoft,
        foregroundColor: p.accent,
        minimumSize: const Size(0, 46),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        elevation: 0,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Modern grouped card: soft fill, large radius, no border.
class OfficialCard extends StatelessWidget {
  const OfficialCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.onTap,
    this.highlight = false,
    this.fill,
    this.radius = 18,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool highlight;
  final Color? fill;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    return Material(
      color: fill ?? (highlight ? p.cardSoft : p.card),
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashColor: p.primary.withValues(alpha: 0.14),
        highlightColor: p.primary.withValues(alpha: 0.07),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Opens Google Maps for the given coordinates or address search.
Future<void> openOfficialDirections({
  double? latitude,
  double? longitude,
  String? fallbackQuery,
  bool directions = false,
}) async {
  String? destination;
  if (latitude != null && longitude != null) {
    destination = '$latitude,$longitude';
  } else if (fallbackQuery != null && fallbackQuery.trim().isNotEmpty) {
    destination = Uri.encodeComponent(fallbackQuery.trim());
  }
  if (destination == null) return;
  final url = directions
      ? 'https://www.google.com/maps/dir/?api=1&destination=$destination'
      : 'https://www.google.com/maps/search/?api=1&query=$destination';
  await openOfficialUrl(url);
}
