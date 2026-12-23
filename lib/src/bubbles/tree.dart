import '../cmd.dart';
import '../model.dart';
import '../msg.dart';
import '../view.dart';
import 'nested_style.dart';
import 'first_visible.dart';
import 'style.dart';

// ── TreeNode data structure ───────────────────────────────────────────────────

/// A node in a [TreeModel].
///
/// [TreeNode] is immutable. Use [copyWith] to produce modified versions.
final class TreeNode {
  /// Creates a node with a [label] and [children]. It is expanded unless
  /// [isExpanded] is false.
  const TreeNode({
    required this.label,
    this.children = const [],
    this.isExpanded = true,
  });

  /// The text of the node, drawn as it is. A long label is not cut to the width
  /// of the tree.
  final String label;

  /// The child nodes, in display order. Empty for a leaf.
  final List<TreeNode> children;

  /// Whether the node is currently showing its children.
  final bool isExpanded;

  /// Whether the node has no children. A leaf has no expand icon and cannot be
  /// expanded or collapsed.
  bool get isLeaf => children.isEmpty;

  /// Returns a copy with the given fields changed. A parameter that is left
  /// out, or null, keeps the current value. No field is nullable, so none needs
  /// a clear parameter.
  TreeNode copyWith({
    String? label,
    List<TreeNode>? children,
    bool? isExpanded,
  }) =>
      TreeNode(
        label: label ?? this.label,
        children: children ?? this.children,
        isExpanded: isExpanded ?? this.isExpanded,
      );
}

// ── TreeStyles ─────────────────────────────────────────────────────────────────

/// Style configuration for [TreeModel].
final class TreeStyles {
  /// Creates styles for the branch characters, the labels and the icons. Each
  /// one defaults to no styling.
  const TreeStyles({
    this.connector = const Style(),
    this.label = const Style(),
    this.selectedLabel = const Style(),
    this.expandedIcon = const Style(),
    this.collapsedIcon = const Style(),
  });

  /// Applied to the tree branch characters (`├─`, `└─`, `│ `).
  final Style connector;

  /// Applied to regular (non-selected) node labels. By default they have the
  /// terminal's own colour, which is readable on light and dark backgrounds.
  final Style label;

  /// Applied to the label of the node under the cursor.
  final Style selectedLabel;

  /// Applied to the expand indicator (`▾`) for nodes with visible children.
  final Style expandedIcon;

  /// Applied to the collapse indicator (`▸`) for collapsed nodes.
  final Style collapsedIcon;

  /// Default styles using the Catppuccin Mocha palette.
  static const TreeStyles defaults = TreeStyles(
    connector: Style(foregroundRgb: RgbColor(88, 91, 112)), // Surface2
    selectedLabel: Style(
      foregroundRgb: RgbColor(30, 30, 46), // Base (dark on accent bg)
      backgroundRgb: RgbColor(203, 166, 247), // Mauve
      isBold: true,
    ),
    expandedIcon: Style(
      foregroundRgb: RgbColor(203, 166, 247), // Mauve
    ),
    collapsedIcon: Style(
      foregroundRgb: RgbColor(166, 173, 200), // Subtext0
    ),
  );
}

// ── Internal flat-list representation ────────────────────────────────────────

/// A single row in the flattened view of the tree.
final class _FlatNode {
  const _FlatNode({
    required this.node,
    required this.depth,
    required this.isLast,
    required this.parentIsLast,
    required this.path, // indices from root → this node
  });

  final TreeNode node;
  final int depth;
  final bool isLast;

  /// For each ancestor, whether it was the last child at its level.
  /// Used to decide whether to draw `│` or ` ` for each prefix column.
  final List<bool> parentIsLast;

  /// Path of child indices from the root to reach this node.
  final List<int> path;
}

// ── TreeModel ─────────────────────────────────────────────────────────────────

/// Hierarchical tree viewer with keyboard-driven expand/collapse.
///
/// Navigation: `↑`/`k` up, `↓`/`j` down, `Enter`/`Space` toggle expand. Press
/// `→`/`l` to expand a collapsed node, `←`/`h` to collapse.
///
/// ```dart
/// final tree = TreeModel(
///   root: TreeNode(label: 'src', children: [TreeNode(label: 'main.dart')]),
///   height: 10,
/// );
/// ```
final class TreeModel extends Model {
  /// Creates a tree that shows [root] and its expanded nodes. It shows at most
  /// [height] rows, from [scrollOffset], with the cursor on row [cursor]. The
  /// defaults are 20 rows high and the cursor on the root.
  TreeModel({
    required this.root,
    this.cursor = 0,
    this.scrollOffset = 0,
    this.height = 20,
    this.styles = TreeStyles.defaults,
    this.viewOffsetY = 0,
  }) : _flat = _buildFlatList(root);

  /// Internal constructor for cursor/scroll-only copies that reuse the already
  /// flattened node list (only a [root] change requires re-flattening).
  TreeModel._withFlat({
    required this.root,
    required this.cursor,
    required this.scrollOffset,
    required this.height,
    required this.styles,
    required this.viewOffsetY,
    required List<_FlatNode> flat,
  }) : _flat = flat;

  /// The top node. It is always the first row, and its [TreeNode.isExpanded]
  /// decides whether the rows below it show.
  final TreeNode root;

  /// The 0-based index of the selected row among the visible rows. The root is
  /// row 0. A value past the last row selects the last row.
  final int cursor;

  /// The 0-based index of the first row to show, as it was given. The tree
  /// starts at another row when the row at [cursor] would not show, or when
  /// lines would stay empty below the last row, for example after [height]
  /// changed.
  final int scrollOffset;

  /// The number of rows shown. The tree draws no border or title, so it draws
  /// at most this many lines.
  final int height;

  /// The colours of the branches, the labels and the icons.
  final TreeStyles styles;

  /// Vertical screen offset (rows) of this component's top edge.
  ///
  /// Set by the parent to enable click-to-select mouse handling.
  final int viewOffsetY;

  final List<_FlatNode> _flat;

  int get _safeCursor => cursor.clamp(0, _flat.isEmpty ? 0 : _flat.length - 1);

  /// Number of rows in the tree under its current expand state, including rows
  /// scrolled off screen.
  int get nodeCount => _flat.length;

  /// This tree with other [styles], for example after a change of theme. The
  /// cursor, the scroll position and the expanded nodes stay as they are.
  TreeModel withStyles(TreeStyles styles) => TreeModel._withFlat(
        root: root,
        cursor: cursor,
        scrollOffset: scrollOffset,
        height: height,
        styles: styles,
        viewOffsetY: viewOffsetY,
        flat: _flat,
      );

  // ── Flat-list builder ──────────────────────────────────────────────────────

  static List<_FlatNode> _buildFlatList(TreeNode root) {
    final result = <_FlatNode>[];
    // Root is shown as the first row (depth 0)
    result.add(_FlatNode(
      node: root,
      depth: 0,
      isLast: true,
      parentIsLast: const [],
      path: const [],
    ));
    if (root.isExpanded) {
      _addChildren(result, root.children,
          depth: 1, parentIsLast: const [], parentPath: const []);
    }
    return result;
  }

  static void _addChildren(
    List<_FlatNode> result,
    List<TreeNode> children, {
    required int depth,
    required List<bool> parentIsLast,
    required List<int> parentPath,
  }) {
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      final isLast = i == children.length - 1;
      final path = [...parentPath, i];
      result.add(_FlatNode(
        node: child,
        depth: depth,
        isLast: isLast,
        parentIsLast: parentIsLast,
        path: path,
      ));
      if (!child.isLeaf && child.isExpanded) {
        _addChildren(
          result,
          child.children,
          depth: depth + 1,
          parentIsLast: [...parentIsLast, isLast],
          parentPath: path,
        );
      }
    }
  }

  // ── Toggle expand/collapse ────────────────────────────────────────────────

  /// Toggle the expanded state of the node at the current cursor position,
  /// returning an updated [TreeModel].
  TreeModel _toggleAtCursor() {
    final cur = _safeCursor;
    if (_flat.isEmpty) return this;
    final flat = _flat[cur];
    if (flat.node.isLeaf) return this;
    final newRoot = _updateNodeAtPath(
        root, flat.path, (n) => n.copyWith(isExpanded: !n.isExpanded));
    return copyWith(root: newRoot, cursor: cur, scrollOffset: _top);
  }

  TreeModel _expandAtCursor() {
    final cur = _safeCursor;
    if (_flat.isEmpty) return this;
    final flat = _flat[cur];
    if (flat.node.isLeaf || flat.node.isExpanded) return this;
    final newRoot =
        _updateNodeAtPath(root, flat.path, (n) => n.copyWith(isExpanded: true));
    return copyWith(root: newRoot, cursor: cur, scrollOffset: _top);
  }

  TreeModel _collapseAtCursor() {
    final cur = _safeCursor;
    if (_flat.isEmpty) return this;
    final flat = _flat[cur];
    if (flat.node.isLeaf || !flat.node.isExpanded) return this;
    final newRoot = _updateNodeAtPath(
        root, flat.path, (n) => n.copyWith(isExpanded: false));
    return copyWith(root: newRoot, cursor: cur, scrollOffset: _top);
  }

  /// Recursively walk [path] through [node]'s child hierarchy, applying
  /// [transform] to the node at the end of the path.
  static TreeNode _updateNodeAtPath(
      TreeNode node, List<int> path, TreeNode Function(TreeNode) transform,
      [int offset = 0]) {
    if (offset == path.length) return transform(node);
    final idx = path[offset];
    final newChildren = List<TreeNode>.from(node.children);
    newChildren[idx] =
        _updateNodeAtPath(newChildren[idx], path, transform, offset + 1);
    return node.copyWith(children: newChildren);
  }

  /// The first row to show, with the row at the cursor in the window.
  int get _top => firstVisibleRow(
        offset: scrollOffset,
        cursor: _safeCursor,
        height: height,
        count: _flat.length,
      );

  /// Returns a copy with the given fields changed, for example another [height]
  /// after a resize. A parameter that is left out, or null, keeps its value.
  ///
  /// The cursor is a row number, so with another [root] it can be on another
  /// node.
  TreeModel copyWith({
    TreeNode? root,
    int? cursor,
    int? scrollOffset,
    int? height,
    TreeStyles? styles,
    int? viewOffsetY,
  }) {
    final next = root == null ? this : TreeModel(root: root);
    return TreeModel._withFlat(
      root: next.root,
      cursor: cursor ?? this.cursor,
      scrollOffset: scrollOffset ?? this.scrollOffset,
      height: height ?? this.height,
      styles: styles ?? this.styles,
      viewOffsetY: viewOffsetY ?? this.viewOffsetY,
      flat: next._flat,
    );
  }

  TreeModel _moveCursor(int delta) {
    final newCursor = (_safeCursor + delta).clamp(
      0,
      _flat.isEmpty ? 0 : _flat.length - 1,
    );
    final newOffset = firstVisibleRow(
      offset: _top,
      cursor: newCursor,
      height: height,
      count: _flat.length,
    );
    return copyWith(cursor: newCursor, scrollOffset: newOffset);
  }

  // ── Model ──────────────────────────────────────────────────────────────

  /// Moves the cursor and expands or collapses nodes. It handles up/k and
  /// down/j (one row, stopping at the ends), enter and space (toggle the node
  /// under the cursor), right/l (expand), left/h (collapse an expanded node; it
  /// never moves to the parent), the mouse wheel (one row), and a left click,
  /// which selects the row at the click. Clicks above and below the tree are
  /// ignored. Returns a [TreeModel] as [Model], so cast it. The command is
  /// always null.
  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is MouseClickMsg || msg is MouseWheelMsg) {
      final mouse = (msg as MouseMsg).mouse;
      switch (mouse.button) {
        case MouseButton.wheelUp:
          return (_moveCursor(-1), null);
        case MouseButton.wheelDown:
          return (_moveCursor(1), null);
        case MouseButton.left:
          final relY = mouse.y - viewOffsetY;
          final idx = _top + relY;
          if (relY >= 0 && relY < height && idx >= 0 && idx < _flat.length) {
            final moved = copyWith(
              cursor: idx,
              scrollOffset: _top,
            );
            return (moved, null);
          }
          return (this, null);
        default:
          return (this, null);
      }
    }
    if (msg is! KeyMsg || msg is KeyReleaseMsg) return (this, null);
    switch (msg.key) {
      case 'up':
      case 'k':
        return (_moveCursor(-1), null);
      case 'down':
      case 'j':
        return (_moveCursor(1), null);
      case 'enter':
      case 'space':
        return (_toggleAtCursor(), null);
      case 'right':
      case 'l':
        return (_expandAtCursor(), null);
      case 'left':
      case 'h':
        return (_collapseAtCursor(), null);
      default:
        return (this, null);
    }
  }

  /// Draws the visible rows, one per line, with no trailing newline. Each row
  /// has its branch characters, then an icon for a node with children (a
  /// down-pointing triangle when expanded, a right-pointing one when
  /// collapsed), then its label. The selected row's icon and label use
  /// [TreeStyles.selectedLabel].
  @override
  View view() {
    final cur = _safeCursor;
    final b = StringBuffer();

    final top = _top;
    final end = (top + height).clamp(0, _flat.length);
    for (var i = top; i < end; i++) {
      final flat = _flat[i];
      final node = flat.node;
      final isSelected = i == cur;

      // Build prefix: vertical bars for each ancestor level
      final prefix = StringBuffer();
      if (flat.depth > 0) {
        // Ancestor bars
        for (var d = 0; d < flat.depth - 1; d++) {
          final ancestorIsLast =
              d < flat.parentIsLast.length ? flat.parentIsLast[d] : false;
          prefix.write(styles.connector.render(ancestorIsLast ? '   ' : '│  '));
        }
        // Branch connector for this node
        prefix.write(styles.connector.render(flat.isLast ? '└─ ' : '├─ '));
      }

      // Expand/collapse icon (only for non-leaf nodes)
      String icon = '';
      if (!node.isLeaf) {
        // Selected rows draw the glyph inside the selected style so the
        // highlight is not reset or overpainted mid-row.
        final glyph = node.isExpanded ? '▾' : '▸';
        final iconStyle =
            node.isExpanded ? styles.expandedIcon : styles.collapsedIcon;
        icon = '${isSelected ? glyph : iconStyle.render(glyph)} ';
      }

      // Label
      final labelText = '$icon${node.label}';
      final label = isSelected
          ? renderAround(styles.selectedLabel, labelText)
          : renderAround(styles.label, labelText);

      b.write('$prefix$label');
      if (i < end - 1) b.writeln();
    }

    return newView(b.toString());
  }
}
