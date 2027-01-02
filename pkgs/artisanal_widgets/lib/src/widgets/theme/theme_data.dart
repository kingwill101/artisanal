/// Per-component theme data classes for widgets.
///
/// Holds the standalone `*ThemeData` classes (status bar, accent panel,
/// command palette, list row, dialog, git diff, editor) that the theme
/// aggregates as optional component overrides. Re-exported by
/// `theme.dart` so existing imports keep working.
library;

import 'package:artisanal/style.dart' show Border, Color, Style;

import '../layout/spacing.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Component Theme Data Classes
// ─────────────────────────────────────────────────────────────────────────────

/// Theme data for [StatusBar] widgets.
///
/// All fields are optional; widgets derive defaults from the parent [Theme]
/// semantic colors when not provided.
class StatusBarThemeData {
  const StatusBarThemeData({
    this.background,
    this.foreground,
    this.keyBackground,
    this.keyForeground,
    this.keyStyle,
    this.labelStyle,
    this.separator,
  });

  /// Background color of the status bar.
  /// Defaults to [Theme.surface].
  final Color? background;

  /// Default text color in the status bar.
  /// Defaults to [Theme.onSurface].
  final Color? foreground;

  /// Background color for key hint badges (e.g., "esc", "ctrl+p").
  /// Defaults to [Theme.muted].
  final Color? keyBackground;

  /// Foreground color for key hint badges.
  /// Defaults to [Theme.onSurface].
  final Color? keyForeground;

  /// Style applied to key hint text.
  final Style? keyStyle;

  /// Style applied to label text next to key hints.
  final Style? labelStyle;

  /// Separator string between items (e.g., "  " or " │ ").
  final String? separator;

  /// Copy with selective overrides.
  StatusBarThemeData copyWith({
    Color? background,
    Color? foreground,
    Color? keyBackground,
    Color? keyForeground,
    Style? keyStyle,
    Style? labelStyle,
    String? separator,
  }) {
    return StatusBarThemeData(
      background: background ?? this.background,
      foreground: foreground ?? this.foreground,
      keyBackground: keyBackground ?? this.keyBackground,
      keyForeground: keyForeground ?? this.keyForeground,
      keyStyle: keyStyle ?? this.keyStyle,
      labelStyle: labelStyle ?? this.labelStyle,
      separator: separator ?? this.separator,
    );
  }
}

/// Theme data for [AccentPanel] widgets.
///
/// Accent panels display a colored vertical stripe on one side with content.
class AccentPanelThemeData {
  const AccentPanelThemeData({
    this.accentColor,
    this.accentWidth,
    this.background,
    this.foreground,
    this.padding,
    this.border,
  });

  /// Color of the accent stripe.
  /// Defaults to [Theme.primary].
  final Color? accentColor;

  /// Character width of the accent stripe (typically 1 or 2).
  /// Defaults to 1.
  final int? accentWidth;

  /// Background color of the panel body.
  /// Defaults to [Theme.surface].
  final Color? background;

  /// Text color in the panel body.
  /// Defaults to [Theme.onSurface].
  final Color? foreground;

  /// Content padding inside the panel.
  final EdgeInsets? padding;

  /// Border style for the panel frame.
  final Border? border;

  /// Copy with selective overrides.
  AccentPanelThemeData copyWith({
    Color? accentColor,
    int? accentWidth,
    Color? background,
    Color? foreground,
    EdgeInsets? padding,
    Border? border,
  }) {
    return AccentPanelThemeData(
      accentColor: accentColor ?? this.accentColor,
      accentWidth: accentWidth ?? this.accentWidth,
      background: background ?? this.background,
      foreground: foreground ?? this.foreground,
      padding: padding ?? this.padding,
      border: border ?? this.border,
    );
  }
}

/// Theme data for [CommandPalette] widgets.
///
/// Command palettes are searchable, grouped list modals with keyboard
/// navigation (similar to VS Code's command palette).
class CommandPaletteThemeData {
  const CommandPaletteThemeData({
    this.background,
    this.foreground,
    this.selectedBackground,
    this.selectedForeground,
    this.headerForeground,
    this.searchBackground,
    this.searchForeground,
    this.shortcutForeground,
    this.border,
    this.borderColor,
    this.width,
    this.maxHeight,
  });

  /// Background color of the palette.
  /// Defaults to [Theme.surface].
  final Color? background;

  /// Default text color in the palette.
  /// Defaults to [Theme.onSurface].
  final Color? foreground;

  /// Background color for the selected/highlighted item.
  /// Defaults to [Theme.listRowSelectedBackground].
  final Color? selectedBackground;

  /// Text color for the selected/highlighted item.
  /// Defaults to [Theme.listRowSelectedForeground].
  final Color? selectedForeground;

  /// Text color for section headers.
  /// Defaults to [Theme.muted].
  final Color? headerForeground;

  /// Background color for the search input area.
  /// Defaults to [Theme.background].
  final Color? searchBackground;

  /// Text color for the search input.
  /// Defaults to [Theme.onBackground].
  final Color? searchForeground;

  /// Text color for keyboard shortcut hints.
  /// Defaults to [Theme.muted].
  final Color? shortcutForeground;

  /// Border style for the palette frame.
  final Border? border;

  /// Border color for the palette frame.
  /// Defaults to [Theme.border].
  final Color? borderColor;

  /// Width of the palette in columns.
  final int? width;

  /// Maximum height of the palette in rows.
  final int? maxHeight;

  /// Copy with selective overrides.
  CommandPaletteThemeData copyWith({
    Color? background,
    Color? foreground,
    Color? selectedBackground,
    Color? selectedForeground,
    Color? headerForeground,
    Color? searchBackground,
    Color? searchForeground,
    Color? shortcutForeground,
    Border? border,
    Color? borderColor,
    int? width,
    int? maxHeight,
  }) {
    return CommandPaletteThemeData(
      background: background ?? this.background,
      foreground: foreground ?? this.foreground,
      selectedBackground: selectedBackground ?? this.selectedBackground,
      selectedForeground: selectedForeground ?? this.selectedForeground,
      headerForeground: headerForeground ?? this.headerForeground,
      searchBackground: searchBackground ?? this.searchBackground,
      searchForeground: searchForeground ?? this.searchForeground,
      shortcutForeground: shortcutForeground ?? this.shortcutForeground,
      border: border ?? this.border,
      borderColor: borderColor ?? this.borderColor,
      width: width ?? this.width,
      maxHeight: maxHeight ?? this.maxHeight,
    );
  }
}

/// Theme data for list-like rows with a highlighted/selected state.
///
/// This is intentionally more expressive than the global
/// [Theme.highlight]/[Theme.onHighlight] pair because list rows often contain
/// title text, secondary metadata, semantic accents, markers, and separators.
/// All fields are optional; widgets fall back through the parent [Theme].
class ListRowThemeData {
  const ListRowThemeData({
    this.background,
    this.alternateBackground,
    this.foreground,
    this.mutedForeground,
    this.accentForeground,
    this.markerForeground,
    this.separatorForeground,
    this.selectedBackground,
    this.selectedForeground,
    this.selectedMutedForeground,
    this.selectedAccentForeground,
    this.selectedMarkerForeground,
    this.selectedSeparatorForeground,
  });

  /// Default row background.
  /// Defaults to [Theme.surface].
  final Color? background;

  /// Background for alternating rows.
  /// Defaults to [Theme.resolvedSurfaceVariant].
  final Color? alternateBackground;

  /// Primary row text color.
  /// Defaults to [Theme.onSurface].
  final Color? foreground;

  /// Secondary row text color.
  /// Defaults to [Theme.muted].
  final Color? mutedForeground;

  /// Semantic accent color for row markers or important tokens.
  /// Defaults to [Theme.primary].
  final Color? accentForeground;

  /// Row marker/caret color.
  /// Defaults to [accentForeground].
  final Color? markerForeground;

  /// Separator/divider color between rows.
  /// Defaults to [Theme.resolvedOutline].
  final Color? separatorForeground;

  /// Selected row background.
  /// Defaults to [Theme.resolvedHighlight].
  final Color? selectedBackground;

  /// Primary selected row text color.
  /// Defaults to [Theme.resolvedOnHighlight].
  final Color? selectedForeground;

  /// Secondary selected row text color.
  /// Defaults to [selectedForeground].
  final Color? selectedMutedForeground;

  /// Selected row accent color.
  /// Defaults to [selectedForeground].
  final Color? selectedAccentForeground;

  /// Selected row marker/caret color.
  /// Defaults to [selectedAccentForeground].
  final Color? selectedMarkerForeground;

  /// Selected row separator/divider color.
  /// Defaults to [selectedMutedForeground].
  final Color? selectedSeparatorForeground;

  /// Copy with selective overrides.
  ListRowThemeData copyWith({
    Color? background,
    Color? alternateBackground,
    Color? foreground,
    Color? mutedForeground,
    Color? accentForeground,
    Color? markerForeground,
    Color? separatorForeground,
    Color? selectedBackground,
    Color? selectedForeground,
    Color? selectedMutedForeground,
    Color? selectedAccentForeground,
    Color? selectedMarkerForeground,
    Color? selectedSeparatorForeground,
  }) {
    return ListRowThemeData(
      background: background ?? this.background,
      alternateBackground: alternateBackground ?? this.alternateBackground,
      foreground: foreground ?? this.foreground,
      mutedForeground: mutedForeground ?? this.mutedForeground,
      accentForeground: accentForeground ?? this.accentForeground,
      markerForeground: markerForeground ?? this.markerForeground,
      separatorForeground: separatorForeground ?? this.separatorForeground,
      selectedBackground: selectedBackground ?? this.selectedBackground,
      selectedForeground: selectedForeground ?? this.selectedForeground,
      selectedMutedForeground:
          selectedMutedForeground ?? this.selectedMutedForeground,
      selectedAccentForeground:
          selectedAccentForeground ?? this.selectedAccentForeground,
      selectedMarkerForeground:
          selectedMarkerForeground ?? this.selectedMarkerForeground,
      selectedSeparatorForeground:
          selectedSeparatorForeground ?? this.selectedSeparatorForeground,
    );
  }
}

/// Theme data for dialog widgets ([DialogConfirm], [DialogAlert],
/// [DialogPrompt], [DialogSelect]).
///
/// Controls the visual appearance of modal dialogs and inline prompt panels.
class DialogThemeData {
  const DialogThemeData({
    this.background,
    this.foreground,
    this.overlayColor,
    this.overlayOpacity,
    this.buttonBackground,
    this.buttonSelectedBackground,
    this.buttonForeground,
    this.buttonSelectedForeground,
    this.hintForeground,
    this.footerBackground,
    this.width,
    this.maxHeight,
  });

  /// Background color of the dialog panel.
  /// Defaults to [Theme.surface].
  final Color? background;

  /// Default text color in the dialog.
  /// Defaults to [Theme.onSurface].
  final Color? foreground;

  /// Color of the modal overlay/backdrop.
  /// Defaults to [Theme.background].
  final Color? overlayColor;

  /// Opacity of the modal overlay (0.0–1.0).
  /// Defaults to 0.6.
  final double? overlayOpacity;

  /// Background color for action buttons in their default state.
  /// Defaults to [Theme.resolvedSurfaceVariant].
  final Color? buttonBackground;

  /// Background color for the selected/active action button.
  /// Defaults to [Theme.resolvedHighlight].
  final Color? buttonSelectedBackground;

  /// Text color for action buttons in their default state.
  /// Defaults to [Theme.onSurface].
  final Color? buttonForeground;

  /// Text color for the selected/active action button.
  /// Defaults to [Theme.resolvedOnHighlight].
  final Color? buttonSelectedForeground;

  /// Text color for keyboard hint labels.
  /// Defaults to [Theme.muted].
  final Color? hintForeground;

  /// Background color for the footer bar in inline prompt panels.
  /// Defaults to [Theme.resolvedSurfaceVariant].
  final Color? footerBackground;

  /// Width of the dialog panel in columns.
  /// Defaults to 60.
  final int? width;

  /// Maximum height of the dialog panel in rows.
  /// Defaults to 20.
  final int? maxHeight;

  /// Copy with selective overrides.
  DialogThemeData copyWith({
    Color? background,
    Color? foreground,
    Color? overlayColor,
    double? overlayOpacity,
    Color? buttonBackground,
    Color? buttonSelectedBackground,
    Color? buttonForeground,
    Color? buttonSelectedForeground,
    Color? hintForeground,
    Color? footerBackground,
    int? width,
    int? maxHeight,
  }) {
    return DialogThemeData(
      background: background ?? this.background,
      foreground: foreground ?? this.foreground,
      overlayColor: overlayColor ?? this.overlayColor,
      overlayOpacity: overlayOpacity ?? this.overlayOpacity,
      buttonBackground: buttonBackground ?? this.buttonBackground,
      buttonSelectedBackground:
          buttonSelectedBackground ?? this.buttonSelectedBackground,
      buttonForeground: buttonForeground ?? this.buttonForeground,
      buttonSelectedForeground:
          buttonSelectedForeground ?? this.buttonSelectedForeground,
      hintForeground: hintForeground ?? this.hintForeground,
      footerBackground: footerBackground ?? this.footerBackground,
      width: width ?? this.width,
      maxHeight: maxHeight ?? this.maxHeight,
    );
  }
}

/// Theme data for [GitDiffViewer] widgets.
///
/// Controls the colors used for diff added/removed lines and context.
class GitDiffThemeData {
  const GitDiffThemeData({
    this.addedBackground,
    this.addedForeground,
    this.removedBackground,
    this.removedForeground,
    this.contextForeground,
    this.headerForeground,
    this.selectedCommentLineBackground,
    this.selectedCommentGutterBackground,
    this.commentRangeLineBackground,
    this.commentRangeGutterBackground,
    this.commentThreadLineBackground,
    this.commentThreadGutterBackground,
  });

  /// Background color for added lines.
  /// Defaults to [Theme.success] with reduced intensity.
  final Color? addedBackground;

  /// Text color for added lines.
  /// Defaults to [Theme.resolvedOnSuccess].
  final Color? addedForeground;

  /// Background color for removed lines.
  /// Defaults to [Theme.error] with reduced intensity.
  final Color? removedBackground;

  /// Text color for removed lines.
  /// Defaults to [Theme.onError].
  final Color? removedForeground;

  /// Text color for context (unchanged) lines.
  /// Defaults to [Theme.muted].
  final Color? contextForeground;

  /// Text color for diff headers (@@ ... @@).
  /// Defaults to [Theme.primary].
  final Color? headerForeground;

  /// Background for the selected comment line overlay.
  final Color? selectedCommentLineBackground;

  /// Background for the selected comment gutter overlay.
  final Color? selectedCommentGutterBackground;

  /// Background for the comment-range line overlay.
  final Color? commentRangeLineBackground;

  /// Background for the comment-range gutter overlay.
  final Color? commentRangeGutterBackground;

  /// Background for the threaded comment line overlay.
  final Color? commentThreadLineBackground;

  /// Background for the threaded comment gutter overlay.
  final Color? commentThreadGutterBackground;

  /// Copy with selective overrides.
  GitDiffThemeData copyWith({
    Color? addedBackground,
    Color? addedForeground,
    Color? removedBackground,
    Color? removedForeground,
    Color? contextForeground,
    Color? headerForeground,
    Color? selectedCommentLineBackground,
    Color? selectedCommentGutterBackground,
    Color? commentRangeLineBackground,
    Color? commentRangeGutterBackground,
    Color? commentThreadLineBackground,
    Color? commentThreadGutterBackground,
  }) {
    return GitDiffThemeData(
      addedBackground: addedBackground ?? this.addedBackground,
      addedForeground: addedForeground ?? this.addedForeground,
      removedBackground: removedBackground ?? this.removedBackground,
      removedForeground: removedForeground ?? this.removedForeground,
      contextForeground: contextForeground ?? this.contextForeground,
      headerForeground: headerForeground ?? this.headerForeground,
      selectedCommentLineBackground:
          selectedCommentLineBackground ?? this.selectedCommentLineBackground,
      selectedCommentGutterBackground:
          selectedCommentGutterBackground ??
          this.selectedCommentGutterBackground,
      commentRangeLineBackground:
          commentRangeLineBackground ?? this.commentRangeLineBackground,
      commentRangeGutterBackground:
          commentRangeGutterBackground ?? this.commentRangeGutterBackground,
      commentThreadLineBackground:
          commentThreadLineBackground ?? this.commentThreadLineBackground,
      commentThreadGutterBackground:
          commentThreadGutterBackground ?? this.commentThreadGutterBackground,
    );
  }
}

/// Theme data for editable text surfaces such as [TextArea], [TextEditor],
/// [CodeEditor], and [MarkdownEditor].
///
/// This gives editor surfaces their own shell/body/utility chroming so they
/// don't have to infer everything from generic panel tokens.
class EditorThemeData {
  const EditorThemeData({
    this.shellBackground,
    this.inactiveShellBackground,
    this.activeShellBorderColor,
    this.inactiveShellBorderColor,
    this.bodyBackground,
    this.inactiveBodyBackground,
    this.activeBodyBorderColor,
    this.inactiveBodyBorderColor,
    this.utilityBackground,
    this.utilityBorderColor,
    this.titleForeground,
    this.inactiveTitleForeground,
    this.metaForeground,
    this.inactiveMetaForeground,
    this.focusedPromptForeground,
    this.blurredPromptForeground,
    this.focusedTextForeground,
    this.blurredTextForeground,
    this.focusedPlaceholderForeground,
    this.blurredPlaceholderForeground,
    this.focusedLineNumberForeground,
    this.blurredLineNumberForeground,
    this.focusedCursorLineBackground,
    this.blurredCursorLineBackground,
    this.focusedCursorLineNumberForeground,
    this.blurredCursorLineNumberForeground,
    this.searchMatchBackground,
    this.searchMatchUnderlineColor,
  });

  /// Background of the outer editor shell while active.
  final Color? shellBackground;

  /// Background of the outer editor shell while inactive.
  final Color? inactiveShellBackground;

  /// Border color of the outer editor shell while active.
  final Color? activeShellBorderColor;

  /// Border color of the outer editor shell while inactive.
  final Color? inactiveShellBorderColor;

  /// Background of the editable text well while active.
  final Color? bodyBackground;

  /// Background of the editable text well while inactive.
  final Color? inactiveBodyBackground;

  /// Border color of the editable text well while active.
  final Color? activeBodyBorderColor;

  /// Border color of the editable text well while inactive.
  final Color? inactiveBodyBorderColor;

  /// Background of utility bars such as find and go-to-line.
  final Color? utilityBackground;

  /// Border color of utility bars while inactive.
  final Color? utilityBorderColor;

  /// Title foreground while the editor is active.
  final Color? titleForeground;

  /// Title foreground while the editor is inactive.
  final Color? inactiveTitleForeground;

  /// Meta/status foreground while the editor is active.
  final Color? metaForeground;

  /// Meta/status foreground while the editor is inactive.
  final Color? inactiveMetaForeground;

  /// Prompt foreground while the text surface is focused.
  final Color? focusedPromptForeground;

  /// Prompt foreground while the text surface is blurred.
  final Color? blurredPromptForeground;

  /// Text foreground while the text surface is focused.
  final Color? focusedTextForeground;

  /// Text foreground while the text surface is blurred.
  final Color? blurredTextForeground;

  /// Placeholder foreground while the text surface is focused.
  final Color? focusedPlaceholderForeground;

  /// Placeholder foreground while the text surface is blurred.
  final Color? blurredPlaceholderForeground;

  /// Line-number foreground while the text surface is focused.
  final Color? focusedLineNumberForeground;

  /// Line-number foreground while the text surface is blurred.
  final Color? blurredLineNumberForeground;

  /// Active-line background while the text surface is focused.
  final Color? focusedCursorLineBackground;

  /// Active-line background while the text surface is blurred.
  final Color? blurredCursorLineBackground;

  /// Active-line line-number foreground while focused.
  final Color? focusedCursorLineNumberForeground;

  /// Active-line line-number foreground while blurred.
  final Color? blurredCursorLineNumberForeground;

  /// Background applied to passive search matches.
  final Color? searchMatchBackground;

  /// Underline color applied to passive search matches.
  final Color? searchMatchUnderlineColor;

  /// Copy with selective overrides.
  EditorThemeData copyWith({
    Color? shellBackground,
    Color? inactiveShellBackground,
    Color? activeShellBorderColor,
    Color? inactiveShellBorderColor,
    Color? bodyBackground,
    Color? inactiveBodyBackground,
    Color? activeBodyBorderColor,
    Color? inactiveBodyBorderColor,
    Color? utilityBackground,
    Color? utilityBorderColor,
    Color? titleForeground,
    Color? inactiveTitleForeground,
    Color? metaForeground,
    Color? inactiveMetaForeground,
    Color? focusedPromptForeground,
    Color? blurredPromptForeground,
    Color? focusedTextForeground,
    Color? blurredTextForeground,
    Color? focusedPlaceholderForeground,
    Color? blurredPlaceholderForeground,
    Color? focusedLineNumberForeground,
    Color? blurredLineNumberForeground,
    Color? focusedCursorLineBackground,
    Color? blurredCursorLineBackground,
    Color? focusedCursorLineNumberForeground,
    Color? blurredCursorLineNumberForeground,
    Color? searchMatchBackground,
    Color? searchMatchUnderlineColor,
  }) {
    return EditorThemeData(
      shellBackground: shellBackground ?? this.shellBackground,
      inactiveShellBackground:
          inactiveShellBackground ?? this.inactiveShellBackground,
      activeShellBorderColor:
          activeShellBorderColor ?? this.activeShellBorderColor,
      inactiveShellBorderColor:
          inactiveShellBorderColor ?? this.inactiveShellBorderColor,
      bodyBackground: bodyBackground ?? this.bodyBackground,
      inactiveBodyBackground:
          inactiveBodyBackground ?? this.inactiveBodyBackground,
      activeBodyBorderColor:
          activeBodyBorderColor ?? this.activeBodyBorderColor,
      inactiveBodyBorderColor:
          inactiveBodyBorderColor ?? this.inactiveBodyBorderColor,
      utilityBackground: utilityBackground ?? this.utilityBackground,
      utilityBorderColor: utilityBorderColor ?? this.utilityBorderColor,
      titleForeground: titleForeground ?? this.titleForeground,
      inactiveTitleForeground:
          inactiveTitleForeground ?? this.inactiveTitleForeground,
      metaForeground: metaForeground ?? this.metaForeground,
      inactiveMetaForeground:
          inactiveMetaForeground ?? this.inactiveMetaForeground,
      focusedPromptForeground:
          focusedPromptForeground ?? this.focusedPromptForeground,
      blurredPromptForeground:
          blurredPromptForeground ?? this.blurredPromptForeground,
      focusedTextForeground:
          focusedTextForeground ?? this.focusedTextForeground,
      blurredTextForeground:
          blurredTextForeground ?? this.blurredTextForeground,
      focusedPlaceholderForeground:
          focusedPlaceholderForeground ?? this.focusedPlaceholderForeground,
      blurredPlaceholderForeground:
          blurredPlaceholderForeground ?? this.blurredPlaceholderForeground,
      focusedLineNumberForeground:
          focusedLineNumberForeground ?? this.focusedLineNumberForeground,
      blurredLineNumberForeground:
          blurredLineNumberForeground ?? this.blurredLineNumberForeground,
      focusedCursorLineBackground:
          focusedCursorLineBackground ?? this.focusedCursorLineBackground,
      blurredCursorLineBackground:
          blurredCursorLineBackground ?? this.blurredCursorLineBackground,
      focusedCursorLineNumberForeground:
          focusedCursorLineNumberForeground ??
          this.focusedCursorLineNumberForeground,
      blurredCursorLineNumberForeground:
          blurredCursorLineNumberForeground ??
          this.blurredCursorLineNumberForeground,
      searchMatchBackground:
          searchMatchBackground ?? this.searchMatchBackground,
      searchMatchUnderlineColor:
          searchMatchUnderlineColor ?? this.searchMatchUnderlineColor,
    );
  }
}
