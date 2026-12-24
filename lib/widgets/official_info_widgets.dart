import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/official_info.dart';
import 'ns_ios_widgets.dart';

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
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return parts.length > 1 ? '$digits.${parts[1]}' : digits;
}

/// Circle photo with an initials fallback when the URL is empty or fails.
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
    final tokens = NsColors.of(context);
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: tokens.mint,
      child: Text(
        person.initials,
        style: TextStyle(
          fontSize: size * 0.34,
          fontWeight: FontWeight.w800,
          color: tokens.accentText,
        ),
      ),
    );
    final url = person.photoUrl.trim();
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: tokens.hairline),
      ),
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
    final tokens = NsColors.of(context);
    final nepali = strings.languageCode == 'ne';
    final name = person.name(nepali: nepali);
    final otherName = person.otherName(nepali: nepali);
    final role = person.role(nepali: nepali);
    final note = person.note(nepali: nepali);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: highlight ? tokens.accentBright.withValues(alpha: 0.65) : tokens.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OfficialAvatar(person: person, size: highlight ? 78 : 60),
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
                          fontWeight: FontWeight.w800,
                          color: tokens.heading,
                          letterSpacing: -0.2,
                        ),
                      ),
                    if (otherName.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        otherName,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          color: tokens.muted,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (role.isNotEmpty)
                          NsIosPill(label: role, icon: LucideIcons.badge),
                        if (person.party.isNotEmpty)
                          NsIosPill(
                            label: '${strings.party}: ${person.party}',
                            icon: LucideIcons.flag,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              note,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          ],
          if (person.phone.isNotEmpty || person.email.isNotEmpty) ...[
            const SizedBox(height: 12),
            _ContactAction(
              icon: LucideIcons.phone,
              label: person.phone,
              onTap: person.phone.isEmpty
                  ? null
                  : () => openOfficialUrl('tel:${person.phone}'),
            ),
            if (person.email.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _ContactAction(
                  icon: LucideIcons.mail,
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
    final tokens = NsColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Icon(icon, size: 16, color: tokens.accentText),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.accentText,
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
    final tokens = NsColors.of(context);
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 29,
            height: 29,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tokens.mint,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Icon(icon, size: 17, color: tokens.accentText),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.1,
                    color: tokens.muted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: onTap == null ? tokens.ink : tokens.accentText,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          if (onTap != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Icon(
                LucideIcons.chevronRight,
                size: 21,
                color: tokens.muted.withValues(alpha: 0.65),
              ),
            ),
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(onTap: onTap, child: content);
  }
}

/// Official notice row with the title in both languages and an external link.
class OfficialNoticeRow extends StatelessWidget {
  const OfficialNoticeRow({super.key, required this.notice});

  final OfficialNotice notice;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final nepali = strings.languageCode == 'ne';
    final title = notice.title(nepali: nepali);
    final other = notice.otherTitle(nepali: nepali);
    if (title.isEmpty && other.isEmpty) return const SizedBox.shrink();
    return InkWell(
      onTap: notice.url.isEmpty
          ? null
          : () => openOfficialUrl(notice.url),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 29,
              height: 29,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tokens.skySurface,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Icon(
                LucideIcons.megaphone,
                size: 17,
                color: tokens.skyText,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title.isNotEmpty ? title : other,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      fontWeight: FontWeight.w700,
                      color: tokens.ink,
                    ),
                  ),
                  if (title.isNotEmpty && other.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      other,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        fontWeight: FontWeight.w500,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (notice.url.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Icon(
                  LucideIcons.externalLink,
                  size: 16,
                  color: tokens.muted,
                ),
              ),
          ],
        ),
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
