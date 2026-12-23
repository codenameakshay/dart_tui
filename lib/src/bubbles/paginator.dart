import '../cmd.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';

/// Shows the current page of a set and turns pages with the keys. Use it for a
/// row of page controls.
///
/// ```dart
/// var pages = PaginatorModel(page: 0, totalPages: 8);
/// pages = pages.update(msg).$1 as PaginatorModel;
/// ```
final class PaginatorModel extends Model {
  /// Creates a paginator on [page] of [totalPages] pages. The total must be at
  /// least 1, which only an assert checks.
  PaginatorModel({
    required this.page,
    required this.totalPages,
    this.labelBuilder,
  }) : assert(totalPages > 0, 'totalPages must be > 0');

  /// The 0-based page that is shown. [safePage] keeps it in range, so a value
  /// past the end shows the last page.
  final int page;

  /// The number of pages. It must be at least 1.
  final int totalPages;

  /// Builds the label from the 0-based page and the page count. Without it the
  /// label counts pages from 1, such as `Page 1/3`.
  final String Function(int page, int totalPages)? labelBuilder;

  /// The page, kept between 0 and `totalPages - 1`.
  int get safePage => page.clamp(0, totalPages - 1);

  /// Turns the page. left, h and pgup go back one page and stop at the first.
  /// right, l and pgdown go forward one page and stop at the last. Other keys
  /// and messages come back unchanged. Returns a [PaginatorModel] as [Model],
  /// so cast it. The command is always null.
  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is! KeyMsg || msg is KeyReleaseMsg) return (this, null);
    switch (msg.key) {
      case 'left':
      case 'h':
      case 'pgup':
        return (
          PaginatorModel(
            page: safePage > 0 ? safePage - 1 : 0,
            totalPages: totalPages,
            labelBuilder: labelBuilder,
          ),
          null,
        );
      case 'right':
      case 'l':
      case 'pgdown':
        return (
          PaginatorModel(
            page: safePage < totalPages - 1 ? safePage + 1 : totalPages - 1,
            totalPages: totalPages,
            labelBuilder: labelBuilder,
          ),
          null,
        );
      default:
        return (this, null);
    }
  }

  /// Draws the label for the current page, such as `Page 1/3`.
  @override
  View view() {
    final p = safePage;
    final label =
        labelBuilder?.call(p, totalPages) ?? 'Page ${p + 1}/$totalPages';
    return newView(label);
  }
}
