/// Text selection widgets: [SelectableText] and [SelectionArea].
///
/// [SelectableText] is a drop-in replacement for [Text] that supports
/// click-drag text selection and Ctrl+C copy.
///
/// [SelectionArea] wraps a subtree and enables cross-widget text selection
/// for all [SelectableText] descendants.
///
/// {@category Selection}
library;

import 'dart:math' as math;

import 'package:artisanal/markdown.dart' show AnsiRendererOptions;
import 'package:artisanal/terminal.dart' show Ansi;
import 'package:artisanal/uv.dart'
    show Canvas, Cell, StyledString, UnderlineStyle;
import 'package:artisanal/runtime.dart'
    show
        Cmd,
        Msg,
        KeyMsg,
        MouseMsg,
        MouseAction,
        MouseButton,
        HitTestMouseMsg,
        View;

import '../core/element.dart';
import '../core/framework.dart';
import '../core/widget.dart';
import '../layout/_layout_core.dart';
import '../layout/markdown_text.dart';
import '../rendering/render_object.dart';
import '../rendering/render_layout.dart' show RenderText;
import '../scroll/scroll_widgets.dart';
import 'selection_text_utils.dart';

import 'package:artisanal/style.dart';

import '../media/media_query.dart' show MediaQuery;
import '../theme/theme.dart' show Theme;
import '../theme/theme_scope.dart';
part 'selectable_markdown_text.dart';
part 'selectable_rich_text.dart';
part 'selectable_text.dart';
part 'selectable_view.dart';
part 'selection_adapters.dart';
part 'selection_area.dart';
part 'selection_controller.dart';
part 'global_selection.dart';

int? _selectionLayoutWidth(BoxConstraints constraints, int? requestedWidth) {
  if (!constraints.hasBoundedWidth) return requestedWidth;
  final available = math.max(1, constraints.maxWidth.floor());
  return requestedWidth == null
      ? available
      : math.min(available, math.max(1, requestedWidth));
}
