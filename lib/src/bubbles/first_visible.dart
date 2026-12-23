import 'dart:math' as math;

/// The first of [count] rows to show in [height] rows: [offset], or the
/// nearest row to it from which [cursor] is visible and no line stays empty
/// while there are rows above.
///
/// A negative offset counts as 0. Otherwise it stays as it is when there is
/// no height, or no row at [cursor].
int firstVisibleRow({
  required int offset,
  required int cursor,
  required int height,
  required int count,
}) {
  var top = math.max(0, offset);
  if (height <= 0 || cursor < 0 || cursor >= count) return top;
  top = math.min(top, math.max(0, count - height));
  if (cursor < top) return cursor;
  return math.max(top, cursor - height + 1);
}
