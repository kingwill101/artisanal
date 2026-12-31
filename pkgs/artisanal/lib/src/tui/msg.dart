import '../style/color.dart';
import '../style/accessibility.dart' show isDarkColorRgb;
import '../terminal/program_status.dart' show ProgramStatusSupport;

import 'package:ultraviolet/rendering.dart' show RenderMetrics;

import 'degradation.dart' show RenderBudgetState;
import 'key.dart';

/// Base class for all messages in the TUI runtime.
///
/// Messages represent events that can trigger state updates in a [Model].
/// All message types should extend this class.
///
/// {@category TUI}
///
/// {@macro artisanal_tui_commands_and_messages}
///
/// ## Built-in Message Types
///
/// - [KeyMsg] - Keyboard input events
/// - [MouseMsg] - Mouse events (clicks, motion, wheel)
/// - [WindowSizeMsg] - Terminal resize events
/// - [TickMsg] - Timer tick events
/// - [QuitMsg] - Internal quit signal
/// - [BatchMsg] - Multiple messages bundled together
///
/// ## Custom Messages
///
/// Create custom message types by extending [Msg]:
///
/// ```dart
/// class DataLoadedMsg extends Msg {
///   final List<String> items;
///   DataLoadedMsg(this.items);
/// }
///
/// class ErrorMsg extends Msg {
///   final String message;
///   ErrorMsg(this.message);
/// }
/// ```
abstract class Msg {
  const Msg();

  /// Whether this message can be dropped when fresher user input is queued.
  ///
  /// This is intended for low-priority periodic updates such as animation
  /// ticks or metrics samples where processing every queued instance is less
  /// important than keeping interactive input responsive.
  bool get dropWhenInputQueued => false;
}

/// Requests an idempotent change to diagnostics overlay visibility.
///
/// The runtime replies with [DevToolsStateMsg], including when unavailable.
/// This does not enable diagnostics or change output capture.
class SetDevToolsVisibleMsg extends Msg {
  const SetDevToolsVisibleMsg(this.visible);

  /// Requested overlay visibility.
  final bool visible;
}

/// Requests the current diagnostics overlay capability and visibility.
class RequestDevToolsStateMsg extends Msg {
  const RequestDevToolsStateMsg();
}

/// Runtime-owned diagnostics state, returned for requests and visibility changes.
///
/// Visibility is independent of diagnostic collection and output capture.
class DevToolsStateMsg extends Msg {
  const DevToolsStateMsg({
    required this.available,
    required this.visible,
    this.isCommandResponse = false,
  }) : assert(available || !visible);

  /// Whether this Program was configured with an overlay.
  final bool available;

  /// Whether the overlay is currently visible.
  final bool visible;

  /// Whether this reports an explicit set/query command rather than a shortcut.
  final bool isCommandResponse;
}

/// Message sent when a key is pressed.
///
/// Contains the parsed [Key] with information about:
/// - The type of key (character, special key, function key)
/// - Modifier keys held (Ctrl, Alt, Shift)
///
/// ## Example
///
/// ```dart
/// @override
/// (Model, Cmd?) update(Msg msg) {
///   return switch (msg) {
///     KeyMsg(key: Key(type: KeyType.up)) => (moveUp(), null),
///     KeyMsg(key: Key(type: KeyType.down)) => (moveDown(), null),
///     KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])) => (this, Cmd.quit()), // 'q'
///     KeyMsg(key: Key(ctrl: true, runes: [0x63])) => (this, Cmd.quit()), // Ctrl+C
///     _ => (this, null),
///   };
/// }
/// ```
class KeyMsg extends Msg {
  /// Creates a key message.
  const KeyMsg(this.key);

  /// The parsed key information.
  final Key key;

  @override
  String toString() => 'KeyMsg($key)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is KeyMsg && key == other.key);

  @override
  int get hashCode => key.hashCode;
}

/// Message emitted when a chord prefix key is recognized.
final class KeyChordPrefixMsg extends Msg {
  const KeyChordPrefixMsg(this.prefix);

  /// The prefix key that started the chord.
  final Key prefix;
}

/// Message emitted when a chord resolves to a configured binding.
final class KeyChordResolvedMsg extends Msg {
  const KeyChordResolvedMsg({
    required this.id,
    required this.prefix,
    required this.key,
  });

  /// The resolved chord identifier.
  final String id;

  /// The prefix key that started the chord.
  final Key prefix;

  /// The continuation key that completed the chord.
  final Key key;
}

/// Message emitted when a pending chord is cancelled or times out.
final class KeyChordCancelledMsg extends Msg {
  const KeyChordCancelledMsg({
    required this.prefix,
    this.key,
    this.timedOut = false,
  });

  /// The prefix key that started the chord.
  final Key prefix;

  /// The key that cancelled the chord, if cancellation came from a key.
  final Key? key;

  /// Whether the cancellation was caused by a timeout.
  final bool timedOut;
}

// ---------------------------------------------------------------------------
// KeymapHub sequence / action messages (OpenTUI-keymap inspired)
// ---------------------------------------------------------------------------

/// A shortcut action was resolved by [KeymapHub] / a [ShortcutSurface].
final class KeymapActionMsg extends Msg {
  const KeymapActionMsg({
    required this.id,
    required this.surfaceId,
    required this.sequence,
    this.key,
  });

  /// Action id from [ShortcutBinding.id].
  final String id;

  /// Surface that owned the binding.
  final String surfaceId;

  /// Full key-spec path that matched (e.g. `['ctrl+x', 'b']`).
  final List<String> sequence;

  /// Last key of the sequence, when available.
  final Key? key;
}

/// A multi-key sequence prefix was recognized (which-key should show).
final class KeymapSequencePrefixMsg extends Msg {
  const KeymapSequencePrefixMsg({
    required this.surfaceId,
    required this.matchedKeys,
    required this.matchedLabels,
  });

  final String surfaceId;
  final List<String> matchedKeys;
  final List<String> matchedLabels;
}

/// A pending multi-key sequence was cancelled or timed out.
final class KeymapSequenceCancelledMsg extends Msg {
  const KeymapSequenceCancelledMsg({
    required this.surfaceId,
    this.key,
    this.timedOut = false,
  });

  final String surfaceId;
  final Key? key;
  final bool timedOut;
}

/// Message used by the runtime to deliver collapsed large rune bursts as a
/// single text payload (paste-like behavior).
class PasteTextMsg extends Msg {
  /// Creates a text-paste message.
  const PasteTextMsg(this.content);

  /// Full pasted/inserted text payload.
  final String content;

  @override
  String toString() => 'PasteTextMsg(${content.length} chars)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PasteTextMsg && content == other.content);

  @override
  int get hashCode => content.hashCode;
}

/// Message sent when the terminal window is resized.
///
/// Contains the new dimensions of the terminal in columns (width)
/// and rows (height).
///
/// ## Example
///
/// ```dart
/// @override
/// (Model, Cmd?) update(Msg msg) {
///   return switch (msg) {
///     WindowSizeMsg(:final width, :final height) =>
///       (copyWith(termWidth: width, termHeight: height), null),
///     _ => (this, null),
///   };
/// }
/// ```
class WindowSizeMsg extends Msg {
  /// Creates a window size message.
  const WindowSizeMsg(this.width, this.height);

  /// The terminal width in columns.
  final int width;

  /// The terminal height in rows.
  final int height;

  @override
  String toString() => 'WindowSizeMsg($width x $height)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WindowSizeMsg &&
          width == other.width &&
          height == other.height);

  @override
  int get hashCode => Object.hash(width, height);
}

/// Message sent when the terminal reports the cursor position.
class CursorPositionMsg extends Msg {
  /// Creates a cursor-position message.
  const CursorPositionMsg(this.x, this.y);

  /// The zero-based cursor column.
  final int x;

  /// The zero-based cursor row.
  final int y;

  @override
  String toString() => 'CursorPositionMsg($x, $y)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CursorPositionMsg && x == other.x && y == other.y);

  @override
  int get hashCode => Object.hash(x, y);
}

/// Message sent when the terminal window reports its pixel dimensions.
///
/// This comes from xterm-style window operation replies such as `CSI 4 ; h ; w t`
/// or the pixel-size half of in-band `CSI 48 ; rows ; cols ; height ; width t`
/// reports when UV input decoding is enabled.
class WindowPixelSizeMsg extends Msg {
  /// Creates a window pixel-size message.
  const WindowPixelSizeMsg(this.width, this.height);

  /// The window width in pixels.
  final int width;

  /// The window height in pixels.
  final int height;

  @override
  String toString() => 'WindowPixelSizeMsg($width x $height px)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WindowPixelSizeMsg &&
          width == other.width &&
          height == other.height);

  @override
  int get hashCode => Object.hash(width, height);
}

/// Message sent when the terminal reports its cell size in pixels.
///
/// This comes from xterm-style `CSI 6 ; height ; width t` replies when UV
/// input decoding is enabled.
class CellSizeMsg extends Msg {
  /// Creates a cell-size message.
  const CellSizeMsg(this.width, this.height);

  /// The cell width in pixels.
  final int width;

  /// The cell height in pixels.
  final int height;

  @override
  String toString() => 'CellSizeMsg($width x $height px)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CellSizeMsg && width == other.width && height == other.height);

  @override
  int get hashCode => Object.hash(width, height);
}

/// Message sent when a timer tick occurs.
///
/// Created by [Cmd.tick] commands.
/// Contains the time when the tick occurred and an optional
/// identifier for distinguishing between multiple timers.
///
/// ## Example
///
/// ```dart
/// @override
/// Cmd? init() => Cmd.tick(Duration(seconds: 1), (_) => TickMsg(DateTime.now()));
///
/// @override
/// (Model, Cmd?) update(Msg msg) {
///   return switch (msg) {
///     TickMsg(:final time) => (
///       copyWith(lastTick: time),
///       Cmd.tick(Duration(seconds: 1), (_) => TickMsg(DateTime.now())),
///     ),
///     _ => (this, null),
///   };
/// }
/// ```
class TickMsg extends Msg {
  /// Creates a tick message.
  const TickMsg(this.time, {this.id});

  /// The time when the tick occurred.
  final DateTime time;

  /// Optional identifier for the timer.
  final Object? id;

  @override
  String toString() => 'TickMsg($time${id != null ? ', id: $id' : ''})';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TickMsg && time == other.time && id == other.id);

  @override
  int get hashCode => Object.hash(time, id);
}

/// Message sent automatically by the TUI runtime every frame.
///
/// When [ProgramOptions.frameTick] is enabled (default), the runtime
/// sends this message at the configured [ProgramOptions.fps] rate.
/// This drives animations and continuous updates without requiring
/// each application to set up its own tick loop.
///
/// The message contains:
/// - [time] - When the frame tick occurred
/// - [frameNumber] - Monotonically increasing frame counter
/// - [delta] - Time since the last frame (useful for smooth animations)
///
/// ## Example
///
/// ```dart
/// @override
/// (Model, Cmd?) update(Msg msg) {
///   return switch (msg) {
///     FrameTickMsg(:final time, :final delta) => (
///       copyWith(
///         animationProgress: animationProgress + delta.inMilliseconds / 1000.0,
///         lastFrameTime: time,
///       ),
///       null,
///     ),
///     _ => (this, null),
///   };
/// }
/// ```
///
/// ## Disabling Frame Ticks
///
/// For static UIs that don't need continuous updates, disable frame ticks:
///
/// ```dart
/// final program = Program(
///   MyModel(),
///   options: ProgramOptions(frameTick: false),
/// );
/// ```
class FrameTickMsg extends Msg {
  /// Creates a frame tick message.
  const FrameTickMsg({
    required this.time,
    required this.frameNumber,
    required this.delta,
  });

  /// The time when this frame tick occurred.
  final DateTime time;

  /// Monotonically increasing frame counter.
  final int frameNumber;

  /// Duration since the last frame tick.
  ///
  /// Useful for frame-rate-independent animations.
  final Duration delta;

  @override
  bool get dropWhenInputQueued => true;

  @override
  String toString() =>
      'FrameTickMsg(frame: $frameNumber, delta: ${delta.inMilliseconds}ms)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FrameTickMsg &&
          time == other.time &&
          frameNumber == other.frameNumber &&
          delta == other.delta);

  @override
  int get hashCode => Object.hash(time, frameNumber, delta);
}

/// Internal message signaling that the program should quit.
///
/// This is typically not created directly. Instead, use [Cmd.quit()]
/// which triggers the quit sequence properly.
class QuitMsg extends Msg {
  /// Creates a quit message.
  const QuitMsg();

  @override
  String toString() => 'QuitMsg()';
}

/// Message containing multiple messages to be processed sequentially.
///
/// Used internally by the runtime for batching messages together.
class BatchMsg extends Msg {
  /// Creates a batch message.
  const BatchMsg(this.messages);

  /// The list of messages to process.
  final List<Msg> messages;

  @override
  String toString() => 'BatchMsg(${messages.length} messages)';
}

/// Raw Ultraviolet event message (only emitted when UV input decoding is enabled).
///
/// This enables feature parity for terminals that send non-key events like
/// OSC/CSI/DCS reports (device attributes, color reports, XTGETTCAP, etc.).
///
/// The payload is intentionally typed as [Object] to avoid hard-coupling the
/// core TUI message module to the UV event types.
final class UvEventMsg extends Msg {
  /// Creates a UV event message wrapping a raw terminal event.
  const UvEventMsg(this.event);

  /// The raw terminal event object.
  final Object event;

  @override
  String toString() => 'UvEventMsg($event)';
}

/// Clipboard selection targets for OSC 52 operations.
enum ClipboardSelection { system, primary, unknown }

/// Clipboard content message.
///
/// Only emitted when UV input decoding is enabled and the terminal reports a
/// clipboard payload (OSC 52 response).
final class ClipboardMsg extends Msg {
  /// Creates a clipboard message with the given [selection] target and [content].
  const ClipboardMsg({required this.selection, required this.content});

  /// The clipboard selection target (system, primary, or unknown).
  final ClipboardSelection selection;

  /// The clipboard content string.
  final String content;

  @override
  String toString() =>
      'ClipboardMsg(selection: $selection, ${content.length} bytes)';
}

/// Types of terminal colors reported via OSC sequences.
enum TerminalColorKind { foreground, background, cursor }

/// Message containing the terminal's background color.
///
/// Only emitted when UV input decoding is enabled and the terminal reports a
/// background color (OSC 11).
final class BackgroundColorMsg extends Msg {
  /// Creates a background color detection message from a hex color string.
  const BackgroundColorMsg({required this.hex});

  /// The background color reported by the terminal (hex string).
  final String hex;

  /// Whether the terminal background is dark (luminance < 0.5).
  bool get isDark {
    final rgb = _parseHexRgb(hex);
    if (rgb == null) return true;
    final (:r, :g, :b) = rgb;
    return isDarkColorRgb(red: r, green: g, blue: b);
  }

  @override
  String toString() => 'BackgroundColorMsg($hex)';
}

/// Message containing the terminal's foreground color.
///
/// Only emitted when UV input decoding is enabled and the terminal reports a
/// foreground color (OSC 10).
final class ForegroundColorMsg extends Msg {
  /// Creates a foreground color detection message from a hex color string.
  const ForegroundColorMsg({required this.hex});

  /// The foreground color reported by the terminal (hex string).
  final String hex;

  @override
  String toString() => 'ForegroundColorMsg($hex)';
}

/// Message containing the terminal's cursor color.
///
/// Only emitted when UV input decoding is enabled and the terminal reports a
/// cursor color (OSC 12).
final class CursorColorMsg extends Msg {
  /// Creates a cursor color detection message from a hex color string.
  const CursorColorMsg({required this.hex});

  /// The cursor color reported by the terminal (hex string).
  final String hex;

  @override
  String toString() => 'CursorColorMsg($hex)';
}

/// Message containing a terminal palette entry color.
///
/// Only emitted when UV input decoding is enabled and the terminal reports an
/// OSC 4 palette color response.
final class ColorPaletteMsg extends Msg {
  /// Creates a terminal palette color message.
  const ColorPaletteMsg({required this.index, required this.hex});

  /// The palette slot index that was reported.
  final int index;

  /// The palette color reported by the terminal (hex string).
  final String hex;

  @override
  String toString() => 'ColorPaletteMsg($index, $hex)';
}

/// Message sent when a terminal capability is reported.
class CapabilityMsg extends Msg {
  /// Creates a terminal capability response message.
  const CapabilityMsg(this.content);

  /// The raw capability response content.
  final String content;

  @override
  String toString() => 'CapabilityMsg($content)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CapabilityMsg && content == other.content);

  @override
  int get hashCode => content.hashCode;
}

/// Message sent when the terminal reports OSC 7501 feature support.
///
/// Emitted when a terminal replies to [ProgramStatusSupport.query] with an
/// OSC 7501 feature-detection reply.
final class ProgramStatusSupportMsg extends Msg {
  /// Creates a program status support message.
  const ProgramStatusSupportMsg(this.support);

  /// The parsed feature support advertised by the terminal.
  final ProgramStatusSupport support;

  @override
  String toString() =>
      'ProgramStatusSupportMsg('
      'states: ${support.states.length}, kinds: ${support.kinds.length})';
}

/// Message sent when the terminal version is reported.
class TerminalVersionMsg extends Msg {
  /// Creates a terminal version response message.
  const TerminalVersionMsg(this.version);

  /// The terminal version string.
  final String version;

  @override
  String toString() => 'TerminalVersionMsg($version)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TerminalVersionMsg && version == other.version);

  @override
  int get hashCode => version.hashCode;
}

/// Message sent when the terminal reports a ModifyOtherKeys mode.
class ModifyOtherKeysMsg extends Msg {
  /// Creates a ModifyOtherKeys report message.
  const ModifyOtherKeysMsg(this.mode);

  /// The reported ModifyOtherKeys mode.
  final int mode;

  @override
  String toString() => 'ModifyOtherKeysMsg($mode)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ModifyOtherKeysMsg && mode == other.mode);

  @override
  int get hashCode => mode.hashCode;
}

/// Message sent when the terminal replies with primary device attributes.
class PrimaryDeviceAttributesMsg extends Msg {
  /// Creates a primary device attributes message.
  const PrimaryDeviceAttributesMsg(this.attrs);

  /// The raw DA1 attribute list.
  final List<int> attrs;

  @override
  String toString() => 'PrimaryDeviceAttributesMsg($attrs)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PrimaryDeviceAttributesMsg && _listEquals(attrs, other.attrs));

  @override
  int get hashCode => Object.hashAll(attrs);
}

/// Message sent when the terminal replies with secondary device attributes.
class SecondaryDeviceAttributesMsg extends Msg {
  /// Creates a secondary device attributes message.
  const SecondaryDeviceAttributesMsg(this.attrs);

  /// The raw DA2 attribute list.
  final List<int> attrs;

  @override
  String toString() => 'SecondaryDeviceAttributesMsg($attrs)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SecondaryDeviceAttributesMsg &&
          _listEquals(attrs, other.attrs));

  @override
  int get hashCode => Object.hashAll(attrs);
}

/// Message sent when the terminal replies with tertiary device attributes.
class TertiaryDeviceAttributesMsg extends Msg {
  /// Creates a tertiary device attributes message.
  const TertiaryDeviceAttributesMsg(this.value);

  /// The decoded DA3 identifier string.
  final String value;

  @override
  String toString() => 'TertiaryDeviceAttributesMsg($value)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TertiaryDeviceAttributesMsg && value == other.value);

  @override
  int get hashCode => value.hashCode;
}

/// Message sent when keyboard enhancements are reported.
class KeyboardEnhancementsMsg extends Msg {
  /// Creates a keyboard enhancements capability message.
  const KeyboardEnhancementsMsg({this.reportEventTypes = false});

  /// Whether the terminal supports reporting event types.
  final bool reportEventTypes;

  @override
  String toString() =>
      'KeyboardEnhancementsMsg(reportEventTypes: $reportEventTypes)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is KeyboardEnhancementsMsg &&
          reportEventTypes == other.reportEventTypes);

  @override
  int get hashCode => reportEventTypes.hashCode;
}

/// The reported state of a terminal mode query.
enum ModeReportValue {
  /// The terminal did not recognize the requested mode.
  notRecognized,

  /// The mode is currently reset/disabled.
  reset,

  /// The mode is currently set/enabled.
  set,

  /// The mode is permanently set/enabled.
  permanentlySet,

  /// The mode is permanently reset/disabled.
  permanentlyReset,
}

/// Message sent when the terminal replies to a mode status query.
class ModeReportMsg extends Msg {
  /// Creates a terminal mode report message.
  const ModeReportMsg({required this.mode, required this.value});

  /// The reported terminal mode number.
  final int mode;

  /// The reported mode state.
  final ModeReportValue value;

  @override
  String toString() => 'ModeReportMsg(mode: $mode, value: $value)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ModeReportMsg && mode == other.mode && value == other.value);

  @override
  int get hashCode => Object.hash(mode, value);
}

/// Message sent when the terminal color profile is detected or changed.
class ColorProfileMsg extends Msg {
  /// Creates a color profile detection message.
  const ColorProfileMsg(this.profile);

  /// The detected terminal color profile.
  final ColorProfile profile;

  @override
  String toString() => 'ColorProfileMsg($profile)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ColorProfileMsg && profile == other.profile);

  @override
  int get hashCode => profile.hashCode;
}

/// Message sent when the terminal reports its preferred light/dark scheme.
class ColorSchemeMsg extends Msg {
  /// Creates a terminal color-scheme message.
  const ColorSchemeMsg({required this.dark});

  /// Whether the terminal reports a dark color scheme.
  final bool dark;

  @override
  String toString() => 'ColorSchemeMsg(${dark ? "dark" : "light"})';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is ColorSchemeMsg && dark == other.dark);

  @override
  int get hashCode => dark.hashCode;
}

({int r, int g, int b})? _parseHexRgb(String? hex) {
  if (hex == null) return null;
  final s = hex.trim();
  if (!RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(s)) return null;
  final r = int.tryParse(s.substring(1, 3), radix: 16) ?? 0;
  final g = int.tryParse(s.substring(3, 5), radix: 16) ?? 0;
  final b = int.tryParse(s.substring(5, 7), radix: 16) ?? 0;
  return (r: r, g: g, b: b);
}

bool _listEquals(List<int> a, List<int> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Mouse tracking modes for the terminal.
enum MouseMode {
  /// No mouse tracking.
  none,

  /// Track mouse button press, release, and motion while a button is pressed.
  cellMotion,

  /// Track all mouse motion events, including movement without buttons pressed.
  allMotion,
}

/// Mouse button identifiers.
enum MouseButton {
  /// No button (for motion events).
  none,

  /// Left mouse button.
  left,

  /// Middle mouse button (wheel click).
  middle,

  /// Right mouse button.
  right,

  /// Scroll wheel up.
  wheelUp,

  /// Scroll wheel down.
  wheelDown,

  /// Scroll wheel left (horizontal scroll).
  wheelLeft,

  /// Scroll wheel right (horizontal scroll).
  wheelRight,

  /// Additional button 4 (back).
  button4,

  /// Additional button 5 (forward).
  button5,
}

/// Mouse event action types.
enum MouseAction {
  /// Mouse button pressed.
  press,

  /// Mouse button released.
  release,

  /// Mouse moved (with or without button held).
  motion,

  /// Scroll wheel moved.
  wheel,
}

/// Message sent for mouse events.
///
/// Contains information about:
/// - The action (press, release, motion, wheel)
/// - Which button was involved
/// - The position in the terminal (column, row)
/// - Modifier keys held during the event
///
/// ## Example
///
/// ```dart
/// @override
/// (Model, Cmd?) update(Msg msg) {
///   return switch (msg) {
///     MouseMsg(action: MouseAction.press, button: MouseButton.left, :final x, :final y) =>
///       (handleClick(x, y), null),
///     MouseMsg(action: MouseAction.wheel, button: MouseButton.wheelUp) =>
///       (scrollUp(), null),
///     MouseMsg(action: MouseAction.wheel, button: MouseButton.wheelDown) =>
///       (scrollDown(), null),
///     _ => (this, null),
///   };
/// }
/// ```
class MouseMsg extends Msg {
  /// Creates a mouse message.
  const MouseMsg({
    required this.action,
    required this.button,
    required this.x,
    required this.y,
    this.ctrl = false,
    this.alt = false,
    this.shift = false,
  });

  /// The type of mouse action.
  final MouseAction action;

  /// The mouse button involved.
  final MouseButton button;

  /// The column position (0-based).
  final int x;

  /// The row position (0-based).
  final int y;

  /// Whether Ctrl was held.
  final bool ctrl;

  /// Whether Alt was held.
  final bool alt;

  /// Whether Shift was held.
  final bool shift;

  /// Whether any modifier key is held.
  bool get hasModifier => ctrl || alt || shift;

  /// Creates a copy of this message with some fields replaced.
  MouseMsg copyWith({
    MouseAction? action,
    MouseButton? button,
    int? x,
    int? y,
    bool? ctrl,
    bool? alt,
    bool? shift,
  }) {
    return MouseMsg(
      action: action ?? this.action,
      button: button ?? this.button,
      x: x ?? this.x,
      y: y ?? this.y,
      ctrl: ctrl ?? this.ctrl,
      alt: alt ?? this.alt,
      shift: shift ?? this.shift,
    );
  }

  @override
  String toString() {
    final mods = [if (ctrl) 'Ctrl', if (alt) 'Alt', if (shift) 'Shift'];
    final modStr = mods.isNotEmpty ? '${mods.join('+')}+' : '';
    return 'MouseMsg($modStr$action $button at $x,$y)';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MouseMsg &&
          action == other.action &&
          button == other.button &&
          x == other.x &&
          y == other.y &&
          ctrl == other.ctrl &&
          alt == other.alt &&
          shift == other.shift);

  @override
  int get hashCode => Object.hash(action, button, x, y, ctrl, alt, shift);
}

/// Message dispatched to an element when render-tree hit-testing determines
/// that a [MouseMsg] landed within its render object's bounds.
///
/// This replaces zone-based dispatch for widget apps. The [localX] and
/// [localY] fields contain the mouse position in the hit element's local
/// coordinate space.
class HitTestMouseMsg extends Msg {
  /// Creates a mouse message that has passed hit-testing against a render object.
  const HitTestMouseMsg({
    required this.event,
    required this.localX,
    required this.localY,
  });

  /// The original mouse event.
  final MouseMsg event;

  /// X coordinate in the hit element's local coordinate space.
  final double localX;

  /// Y coordinate in the hit element's local coordinate space.
  final double localY;

  @override
  String toString() => 'HitTestMouseMsg(local=($localX,$localY) event=$event)';
}

/// Message sent when focus is gained or lost.
///
/// Only available when focus reporting is enabled.
class FocusMsg extends Msg {
  /// Creates a focus message.
  const FocusMsg(this.focused);

  /// Whether the terminal gained focus (true) or lost focus (false).
  final bool focused;

  @override
  String toString() => 'FocusMsg(${focused ? 'gained' : 'lost'})';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is FocusMsg && focused == other.focused);

  @override
  int get hashCode => focused.hashCode;
}

/// Message sent when bracketed paste content is received.
///
/// Only available when bracketed paste mode is enabled.
class PasteMsg extends Msg {
  /// Creates a paste message.
  const PasteMsg(this.content);

  /// The pasted text content.
  final String content;

  @override
  String toString() => 'PasteMsg(${content.length} chars)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is PasteMsg && content == other.content);

  @override
  int get hashCode => content.hashCode;
}

/// Message sent when the runtime receives a terminal interrupt.
///
/// This is distinct from [QuitMsg] in that it represents an external
/// interrupt request rather than a programmatic quit command.
///
/// By default, pressing Ctrl+C produces this message instead of a Ctrl+C
/// [KeyMsg]. Disable that behavior with `ProgramOptions(sendInterrupt: false)`
/// or `ProgramOptions.withoutInterruptMsg()` if a model needs legacy
/// key-based handling.
///
/// The model can handle this to:
/// - Prompt for confirmation before quitting
/// - Save state before exiting
/// - Cancel a long-running operation
/// - Ignore the interrupt entirely
///
/// ## Example
///
/// ```dart
/// @override
/// (Model, Cmd?) update(Msg msg) {
///   return switch (msg) {
///     InterruptMsg() when hasUnsavedChanges => (
///       copyWith(showConfirmDialog: true),
///       null,
///     ),
///     InterruptMsg() => (this, Cmd.quit()),
///     _ => (this, null),
///   };
/// }
/// ```
class InterruptMsg extends Msg {
  /// Creates an interrupt message.
  const InterruptMsg();

  @override
  String toString() => 'InterruptMsg()';
}

/// Message sent to force a repaint of the view.
///
/// This bypasses the skip-if-unchanged optimization and
/// forces a full re-render of the current view.
///
/// Useful when external factors have changed the terminal
/// state or when the view needs to be refreshed.
class RepaintMsg extends Msg {
  /// Creates a repaint message.
  const RepaintMsg();

  @override
  String toString() => 'RepaintMsg()';
}

/// Message sent periodically with renderer performance metrics.
///
/// When enabled via [ProgramOptions.metricsInterval], the Program sends
/// this message at the specified interval with delivered FPS, frame times,
/// and render durations.
///
/// ## Example
///
/// ```dart
/// @override
/// (Model, Cmd?) update(Msg msg) {
///   return switch (msg) {
///     RenderMetricsMsg(:final metrics) => (
///       copyWith(
///         fps: metrics.deliveredFps,
///         frameTime: metrics.averageFrameTime,
///       ),
///       null,
///     ),
///     _ => (this, null),
///   };
/// }
/// ```
class RenderMetricsMsg extends Msg {
  /// Creates a render metrics message.
  const RenderMetricsMsg(this.metrics);

  /// The current render performance metrics.
  final RenderMetrics metrics;

  @override
  String toString() =>
      'RenderMetricsMsg(fps: ${metrics.deliveredFps.toStringAsFixed(1)})';
}

/// Message sent when the runtime changes render-budget degradation state.
///
/// This is emitted when budget-aware degradation is enabled and the controller
/// transitions to a different degradation level.
class RenderBudgetMsg extends Msg {
  /// Creates a render-budget message.
  const RenderBudgetMsg(this.state);

  /// The current render-budget controller state.
  final RenderBudgetState state;

  @override
  String toString() =>
      'RenderBudgetMsg(level: ${state.level}, budget: ${state.frameBudget.inMicroseconds}us)';
}

/// Status of the hot reload system.
///
/// These values are emitted as [HotReloadStatusMsg] messages so the model
/// can optionally display reload feedback in the TUI view.
enum HotReloadStatus {
  /// The hot reload watcher is being set up.
  initializing,

  /// The hot reload watcher is active and monitoring for file changes.
  ready,

  /// A file change was detected and a reload is about to start.
  changeDetected,

  /// The reload succeeded and the application is being reassembled.
  reassembling,

  /// The reassembly completed successfully.
  succeeded,

  /// The reload or reassembly failed.
  failed,

  /// The VM service is not available (hot reload cannot work).
  unavailable,
}

/// Message sent when the hot reload system changes state.
///
/// Models can pattern-match on this in [Model.update] to display
/// reload status in the TUI view. The message is dispatched through
/// the normal message queue and is never dropped by input coalescing.
///
/// ## Example
///
/// ```dart
/// @override
/// (Model, Cmd?) update(Msg msg) {
///   return switch (msg) {
///     HotReloadStatusMsg(status: HotReloadStatus.succeeded) => (
///       this,
///       null,
///     ),
///     _ => (this, null),
///   };
/// }
/// ```
class HotReloadStatusMsg extends Msg {
  /// Creates a hot reload status message.
  const HotReloadStatusMsg(this.status, {this.detail});

  /// The current hot reload status.
  final HotReloadStatus status;

  /// Optional human-readable detail about the status change.
  final String? detail;

  @override
  String toString() =>
      'HotReloadStatusMsg($status${detail != null ? ', $detail' : ''})';
}

/// The origin of a captured output line.
///
/// Used by [CapturedOutputMsg] to distinguish between output that was
/// originally written to stdout (via `print()`) and output written to stderr.
enum OutputSource {
  /// Output captured from `print()` / zone print handler (stdout).
  stdout,

  /// Output captured from `stderr` writes.
  stderr,
}

/// Message sent when a `print()` or stderr write is intercepted by the
/// output-capture system.
///
/// When [ProgramOptions.captureOutput] is enabled, calls to `print()` inside
/// the program zone are intercepted and dispatched as [CapturedOutputMsg]
/// instead of being written to the terminal (which would corrupt the TUI).
///
/// Models can collect these messages to display in a debug panel, log viewer,
/// or simply ignore them.
///
/// ## Example
///
/// ```dart
/// @override
/// (Model, Cmd?) update(Msg msg) {
///   return switch (msg) {
///     CapturedOutputMsg(:final line, :final source) => (
///       copyWith(logs: [...logs, '[$source] $line']),
///       null,
///     ),
///     _ => (this, null),
///   };
/// }
/// ```
class CapturedOutputMsg extends Msg {
  /// Creates a captured output message.
  const CapturedOutputMsg(this.line, {this.source = OutputSource.stdout});

  /// The captured output line.
  final String line;

  /// Where the output originated from.
  final OutputSource source;

  @override
  String toString() => 'CapturedOutputMsg($source, $line)';
}

/// Message wrapper for custom user-defined messages.
///
/// This allows wrapping any value as a message:
///
/// ```dart
/// // Define a custom message type
/// final msg = CustomMsg<String>('hello');
///
/// // Or use the factory
/// final msg = CustomMsg.of('hello');
/// ```
class CustomMsg<T> extends Msg {
  /// Creates a custom message wrapping a value.
  const CustomMsg(this.value);

  /// Factory constructor for type inference.
  static CustomMsg<T> of<T>(T value) => CustomMsg(value);

  /// The wrapped value.
  final T value;

  @override
  String toString() => 'CustomMsg<$T>($value)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is CustomMsg<T> && value == other.value);

  @override
  int get hashCode => value.hashCode;
}
