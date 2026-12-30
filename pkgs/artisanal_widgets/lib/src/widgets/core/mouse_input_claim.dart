/// Lets widget states claim mouse input before global text selection.
library;

import 'package:artisanal/runtime.dart' show HitTestMouseMsg;

/// Implemented by widget `State`s that handle mouse input directly instead
/// of through a `GestureDetector`.
///
/// WidgetApp consults this before starting global text selection so
/// release-activated controls such as Markdown links and floating popup
/// menu items keep their click behavior.
abstract interface class MouseInputClaimant {
  /// Whether this state would handle [msg] if it were dispatched.
  bool claimsMouseInput(HitTestMouseMsg msg);
}
