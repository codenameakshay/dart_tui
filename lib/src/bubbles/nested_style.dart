import '../msg.dart' show ColorProfile;
import 'style.dart';

/// A reset, alone or in front of other codes: `ESC[0m`, `ESC[m`, `ESC[0;31m`.
final _reset = RegExp('\x1b\\[0*(?:;0*)*(?:;(0*[1-9][\\d;:]*))?m');

/// Renders [text] with [style], like [Style.render], for a [text] that can
/// hold styled parts of its own.
///
/// Each styled part ends with a reset, which also ends [style]. Here [style]
/// starts again after it.
// ponytail: only resets count. A part that ends with ESC[39m, or that has a
// link inside a linked style, still ends that much of the style. A layout that
// cuts a styled part does too. Fix those in Style.render if someone needs it.
String renderAround(Style style, String text) {
  if (!text.contains('\x1b')) return style.render(text);
  // The codes that open the style: what comes before the text. A link is not
  // among them, because a reset does not end it.
  final open = style
      .copyWith(inline: true, transform: (text) => text, hyperlinkUrl: '')
      .render('\x00')
      .split('\x00')
      .first;
  if (open.isEmpty) return style.render(text);
  return style.render(text.replaceAllMapped(_reset, (match) {
    final rest = match[1] ?? '';
    return '\x1b[0m$open${rest.isEmpty ? '' : '\x1b[${rest}m'}';
  }));
}

/// [style], or a faint copy when it has a text colour that is not written
/// under its active profile (such as with `NO_COLOR`) and [Style.isDim] is
/// unset.
///
/// For text that needs to look different, such as a placeholder. Faint on top
/// of a muted colour is too dark: many terminals draw it at half brightness.
Style faintWithoutColour(Style style) {
  final complete = style.foregroundComplete;
  final fallback = style.adaptiveForeground != null ||
      style.foregroundRgb != null ||
      style.foreground256 != null;
  final hasColour = fallback ||
      complete?.trueColor != null ||
      complete?.ansi256 != null ||
      complete?.ansi != null;
  final isWritten = switch (style.profile ?? Style.defaultProfile) {
    ColorProfile.noColor => false,
    ColorProfile.trueColor => complete?.trueColor != null || fallback,
    ColorProfile.ansi256 => complete?.ansi256 != null || fallback,
    ColorProfile.ansi => complete?.ansi != null || fallback,
  };
  return hasColour && !isWritten && style.isDim == null ? style.dim() : style;
}
