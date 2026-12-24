import 'package:material_ui/material_ui.dart';

/// Ranjana Lipi text rendered with the Nithya Ranjana DU font.
///
/// The font maps Devanagari codepoints to Ranjana glyphs, so the [text] is
/// normal Devanagari (for example `तपाईंको वडा`).
class NsRanjanaText extends StatelessWidget {
  const NsRanjanaText(
    this.text, {
    super.key,
    this.size = 22,
    this.color,
    this.textAlign,
  });

  static const String fontFamily = 'NithyaRanjana';

  static const String yourWard = 'तपाईंको वडा';
  static const String yourMunicipality = 'तपाईंको नगरपालिका';

  final String text;
  final double size;
  final Color? color;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: textAlign,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: fontFamily,
        fontSize: size,
        height: 1.35,
        fontWeight: FontWeight.w400,
        color: color,
      ),
    );
  }
}
