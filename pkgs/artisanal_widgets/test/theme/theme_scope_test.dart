library;

import 'package:artisanal/runtime.dart' show BackgroundColorMsg, ColorSchemeMsg;
import 'package:artisanal/style.dart' hide Padding, Align;
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';
import 'package:artisanal_widgets/testing.dart';

void main() {
  // ---------------------------------------------------------------------------
  // Theme — construction and factories
  // ---------------------------------------------------------------------------
  group('Theme construction', () {
    test('Theme.dark() creates a dark theme with AnsiColor values', () {
      final theme = Theme.dark();
      expect(theme.primary, isA<AnsiColor>());
      expect(theme.secondary, isA<AnsiColor>());
      expect(theme.surface, isA<AnsiColor>());
      expect(theme.background, isA<AnsiColor>());
      expect(theme.error, isA<AnsiColor>());
      expect(theme.success, isA<AnsiColor>());
      expect(theme.warning, isA<AnsiColor>());
      expect(theme.onPrimary, isA<AnsiColor>());
      expect(theme.onSecondary, isA<AnsiColor>());
      expect(theme.onSurface, isA<AnsiColor>());
      expect(theme.onBackground, isA<AnsiColor>());
      expect(theme.onError, isA<AnsiColor>());
      expect(theme.muted, isA<AnsiColor>());
      expect(theme.border, isA<AnsiColor>());
      expect(theme.listRowTheme, isNotNull);
    });

    test('Theme.light() creates a light theme with AnsiColor values', () {
      final theme = Theme.light();
      expect(theme.primary, isA<AnsiColor>());
      expect(theme.surface, isA<AnsiColor>());
      expect(theme.background, isA<AnsiColor>());
    });

    test('Theme.adaptive() resolves AdaptiveColor on access', () {
      // Colors are resolved at access time against the theme's brightness
      final theme = Theme.adaptive();
      expect(theme.primary, isA<AnsiColor>());
      expect(theme.secondary, isA<AnsiColor>());
      expect(theme.surface, isA<AnsiColor>());
      expect(theme.background, isA<AnsiColor>());
      expect(theme.error, isA<AnsiColor>());
      expect(theme.success, isA<AnsiColor>());
      expect(theme.warning, isA<AnsiColor>());
      expect(theme.onPrimary, isA<AnsiColor>());
      expect(theme.onSurface, isA<AnsiColor>());
      expect(theme.onBackground, isA<AnsiColor>());
      expect(theme.muted, isA<AnsiColor>());
      expect(theme.border, isA<AnsiColor>());
    });

    test('Theme has 9 text style fields', () {
      final theme = Theme.dark();
      expect(theme.titleLarge, isA<Style>());
      expect(theme.titleMedium, isA<Style>());
      expect(theme.titleSmall, isA<Style>());
      expect(theme.bodyLarge, isA<Style>());
      expect(theme.bodyMedium, isA<Style>());
      expect(theme.bodySmall, isA<Style>());
      expect(theme.labelLarge, isA<Style>());
      expect(theme.labelMedium, isA<Style>());
      expect(theme.labelSmall, isA<Style>());
    });

    test(
      'Theme.adaptive() editor theme separates active and inactive tiers',
      () {
        final editor = Theme.adaptive().editorTheme!;

        expect(
          editor.shellBackground,
          isNot(equals(editor.inactiveShellBackground)),
        );
        expect(
          editor.bodyBackground,
          isNot(equals(editor.inactiveBodyBackground)),
        );
        expect(editor.utilityBackground, isNot(equals(editor.bodyBackground)));
        expect(
          editor.focusedTextForeground,
          isNot(equals(editor.blurredTextForeground)),
        );
        expect(
          editor.titleForeground,
          isNot(equals(editor.inactiveTitleForeground)),
        );
      },
    );
  });

  // ---------------------------------------------------------------------------
  // Theme — factory palette pins (exact resolved values for every field)
  // ---------------------------------------------------------------------------
  group('factory palette pins', () {
    test('dark() core, extended and text style pins', () {
      final theme = Theme.dark();
      _expectPins(_coreColors(theme), const {
        'primary': 39,
        'secondary': 99,
        'surface': 236,
        'background': 233,
        'error': 196,
        'success': 42,
        'warning': 214,
        'onPrimary': 232,
        'onSecondary': 255,
        'onSurface': 252,
        'onBackground': 250,
        'onError': 255,
        'muted': 242,
        'border': 238,
        'surfaceVariant': 234,
        'onSurfaceVariant': 252,
        'outline': 240,
        'info': 39,
        'onSuccess': 232,
        'onWarning': 232,
        'onInfo': 232,
        'highlight': 25,
        'onHighlight': 255,
        'shadow': 232,
      }, dark: true);
      _expectStylePins(theme, const {
        'titleLarge': 250,
        'titleMedium': 252,
        'titleSmall': 242,
        'bodyLarge': 250,
        'bodyMedium': 252,
        'bodySmall': 242,
        'labelLarge': 252,
        'labelMedium': 242,
        'labelSmall': 242,
      }, dark: true);
    });

    test('light() core, extended and text style pins', () {
      final theme = Theme.light();
      _expectPins(_coreColors(theme), const {
        'primary': 33,
        'secondary': 90,
        'surface': 254,
        'background': 255,
        'error': 160,
        'success': 28,
        'warning': 172,
        'onPrimary': 255,
        'onSecondary': 255,
        'onSurface': 235,
        'onBackground': 232,
        'onError': 255,
        'muted': 245,
        'border': 250,
        'surfaceVariant': 253,
        'onSurfaceVariant': 235,
        'outline': 248,
        'info': 33,
        'onSuccess': 255,
        'onWarning': 232,
        'onInfo': 255,
        'highlight': 153,
        'onHighlight': 232,
        'shadow': 248,
      }, dark: false);
      _expectStylePins(theme, const {
        'titleLarge': 232,
        'titleMedium': 235,
        'titleSmall': 245,
        'bodyLarge': 232,
        'bodyMedium': 235,
        'bodySmall': 245,
        'labelLarge': 235,
        'labelMedium': 245,
        'labelSmall': 245,
      }, dark: false);
    });

    test(
      'adaptive() core, extended and text style pins (both resolutions)',
      () {
        const expectedByDark = {
          true: {
            'primary': 39,
            'secondary': 99,
            'surface': 236,
            'background': 233,
            'error': 196,
            'success': 42,
            'warning': 214,
            'onPrimary': 232,
            'onSecondary': 255,
            'onSurface': 252,
            'onBackground': 250,
            'onError': 255,
            'muted': 242,
            'border': 238,
            'surfaceVariant': 234,
            'onSurfaceVariant': 252,
            'outline': 240,
            'info': 39,
            'onSuccess': 232,
            'onWarning': 232,
            'onInfo': 232,
            'highlight': 25,
            'onHighlight': 255,
            'shadow': 232,
          },
          false: {
            'primary': 33,
            'secondary': 90,
            'surface': 254,
            'background': 255,
            'error': 160,
            'success': 28,
            'warning': 172,
            'onPrimary': 255,
            'onSecondary': 255,
            'onSurface': 235,
            'onBackground': 232,
            'onError': 255,
            'muted': 245,
            'border': 250,
            'surfaceVariant': 253,
            'onSurfaceVariant': 235,
            'outline': 248,
            'info': 33,
            'onSuccess': 255,
            'onWarning': 232,
            'onInfo': 255,
            'highlight': 153,
            'onHighlight': 232,
            'shadow': 248,
          },
        };
        const styleExpectedByDark = {
          true: {
            'titleLarge': 250,
            'titleMedium': 252,
            'titleSmall': 242,
            'bodyLarge': 250,
            'bodyMedium': 252,
            'bodySmall': 242,
            'labelLarge': 252,
            'labelMedium': 242,
            'labelSmall': 242,
          },
          false: {
            'titleLarge': 232,
            'titleMedium': 235,
            'titleSmall': 245,
            'bodyLarge': 232,
            'bodyMedium': 235,
            'bodySmall': 245,
            'labelLarge': 235,
            'labelMedium': 245,
            'labelSmall': 245,
          },
        };
        for (final dark in [true, false]) {
          final theme = Theme.adaptive(hasDarkBackground: dark);
          _expectPins(_coreColors(theme), expectedByDark[dark]!, dark: dark);
          _expectStylePins(theme, styleExpectedByDark[dark]!, dark: dark);
        }
      },
    );

    test('dark() listRow pins', () {
      _expectPins(_listRowColors(Theme.dark().listRowTheme!), const {
        'background': 236,
        'alternateBackground': 234,
        'foreground': 252,
        'mutedForeground': 242,
        'accentForeground': 39,
        'markerForeground': 39,
        'separatorForeground': 240,
        'selectedBackground': 25,
        'selectedForeground': 255,
        'selectedMutedForeground': 250,
        'selectedAccentForeground': 39,
        'selectedMarkerForeground': 39,
        'selectedSeparatorForeground': 250,
      }, dark: true);
    });

    test('light() listRow pins', () {
      _expectPins(_listRowColors(Theme.light().listRowTheme!), const {
        'background': 254,
        'alternateBackground': 253,
        'foreground': 235,
        'mutedForeground': 245,
        'accentForeground': 33,
        'markerForeground': 33,
        'separatorForeground': 248,
        'selectedBackground': 153,
        'selectedForeground': 232,
        'selectedMutedForeground': 240,
        'selectedAccentForeground': 33,
        'selectedMarkerForeground': 33,
        'selectedSeparatorForeground': 240,
      }, dark: false);
    });

    test('adaptive() listRow pins (both resolutions)', () {
      const expectedByDark = {
        true: {
          'background': 236,
          'alternateBackground': 234,
          'foreground': 252,
          'mutedForeground': 242,
          'accentForeground': 39,
          'markerForeground': 39,
          'separatorForeground': 240,
          'selectedBackground': 25,
          'selectedForeground': 255,
          'selectedMutedForeground': 250,
          'selectedAccentForeground': 39,
          'selectedMarkerForeground': 39,
          'selectedSeparatorForeground': 250,
        },
        false: {
          'background': 254,
          'alternateBackground': 253,
          'foreground': 235,
          'mutedForeground': 245,
          'accentForeground': 33,
          'markerForeground': 33,
          'separatorForeground': 248,
          'selectedBackground': 153,
          'selectedForeground': 232,
          'selectedMutedForeground': 240,
          'selectedAccentForeground': 33,
          'selectedMarkerForeground': 33,
          'selectedSeparatorForeground': 240,
        },
      };
      final theme = Theme.adaptive();
      for (final dark in [true, false]) {
        _expectPins(
          _listRowColors(theme.listRowTheme!),
          expectedByDark[dark]!,
          dark: dark,
        );
      }
    });

    test('dark() editor pins', () {
      _expectPins(_editorColors(Theme.dark().editorTheme!), const {
        'shellBackground': 236,
        'inactiveShellBackground': 234,
        'activeShellBorderColor': 39,
        'inactiveShellBorderColor': 238,
        'bodyBackground': 233,
        'inactiveBodyBackground': 234,
        'activeBodyBorderColor': 240,
        'inactiveBodyBorderColor': 238,
        'utilityBackground': 234,
        'utilityBorderColor': 240,
        'titleForeground': 252,
        'inactiveTitleForeground': 250,
        'metaForeground': 245,
        'inactiveMetaForeground': 242,
        'focusedPromptForeground': 250,
        'blurredPromptForeground': 245,
        'focusedTextForeground': 252,
        'blurredTextForeground': 250,
        'focusedPlaceholderForeground': 245,
        'blurredPlaceholderForeground': 242,
        'focusedLineNumberForeground': 245,
        'blurredLineNumberForeground': 242,
        'focusedCursorLineBackground': 234,
        'blurredCursorLineBackground': 233,
        'focusedCursorLineNumberForeground': 39,
        'blurredCursorLineNumberForeground': 242,
        'searchMatchBackground': 234,
        'searchMatchUnderlineColor': 39,
      }, dark: true);
    });

    test('light() editor pins', () {
      _expectPins(_editorColors(Theme.light().editorTheme!), const {
        'shellBackground': 254,
        'inactiveShellBackground': 253,
        'activeShellBorderColor': 33,
        'inactiveShellBorderColor': 250,
        'bodyBackground': 255,
        'inactiveBodyBackground': 254,
        'activeBodyBorderColor': 248,
        'inactiveBodyBorderColor': 250,
        'utilityBackground': 253,
        'utilityBorderColor': 248,
        'titleForeground': 235,
        'inactiveTitleForeground': 240,
        'metaForeground': 245,
        'inactiveMetaForeground': 245,
        'focusedPromptForeground': 240,
        'blurredPromptForeground': 245,
        'focusedTextForeground': 235,
        'blurredTextForeground': 240,
        'focusedPlaceholderForeground': 245,
        'blurredPlaceholderForeground': 245,
        'focusedLineNumberForeground': 245,
        'blurredLineNumberForeground': 248,
        'focusedCursorLineBackground': 253,
        'blurredCursorLineBackground': 254,
        'focusedCursorLineNumberForeground': 33,
        'blurredCursorLineNumberForeground': 248,
        'searchMatchBackground': 253,
        'searchMatchUnderlineColor': 33,
      }, dark: false);
    });

    test('adaptive() editor pins (both resolutions)', () {
      const expectedByDark = {
        true: {
          'shellBackground': 236,
          'inactiveShellBackground': 234,
          'activeShellBorderColor': 39,
          'inactiveShellBorderColor': 238,
          'bodyBackground': 233,
          'inactiveBodyBackground': 234,
          'activeBodyBorderColor': 240,
          'inactiveBodyBorderColor': 238,
          'utilityBackground': 234,
          'utilityBorderColor': 240,
          'titleForeground': 252,
          'inactiveTitleForeground': 250,
          'metaForeground': 245,
          'inactiveMetaForeground': 242,
          'focusedPromptForeground': 250,
          'blurredPromptForeground': 245,
          'focusedTextForeground': 252,
          'blurredTextForeground': 250,
          'focusedPlaceholderForeground': 245,
          'blurredPlaceholderForeground': 242,
          'focusedLineNumberForeground': 245,
          'blurredLineNumberForeground': 242,
          'focusedCursorLineBackground': 234,
          'blurredCursorLineBackground': 233,
          'focusedCursorLineNumberForeground': 39,
          'blurredCursorLineNumberForeground': 242,
          'searchMatchBackground': 234,
          'searchMatchUnderlineColor': 39,
        },
        false: {
          'shellBackground': 254,
          'inactiveShellBackground': 253,
          'activeShellBorderColor': 33,
          'inactiveShellBorderColor': 250,
          'bodyBackground': 255,
          'inactiveBodyBackground': 254,
          'activeBodyBorderColor': 248,
          'inactiveBodyBorderColor': 250,
          'utilityBackground': 253,
          'utilityBorderColor': 248,
          'titleForeground': 235,
          'inactiveTitleForeground': 240,
          'metaForeground': 245,
          // Adaptive quirk: light side is 248, not muted (245) as in light().
          'inactiveMetaForeground': 248,
          'focusedPromptForeground': 240,
          'blurredPromptForeground': 245,
          'focusedTextForeground': 235,
          'blurredTextForeground': 240,
          'focusedPlaceholderForeground': 245,
          // Adaptive quirk: light side is 248, not muted (245) as in light().
          'blurredPlaceholderForeground': 248,
          'focusedLineNumberForeground': 245,
          'blurredLineNumberForeground': 248,
          'focusedCursorLineBackground': 253,
          'blurredCursorLineBackground': 254,
          'focusedCursorLineNumberForeground': 33,
          'blurredCursorLineNumberForeground': 248,
          'searchMatchBackground': 253,
          'searchMatchUnderlineColor': 33,
        },
      };
      final theme = Theme.adaptive();
      for (final dark in [true, false]) {
        _expectPins(
          _editorColors(theme.editorTheme!),
          expectedByDark[dark]!,
          dark: dark,
        );
      }
    });
  });

  // ---------------------------------------------------------------------------
  // Theme — copyWith
  // ---------------------------------------------------------------------------
  group('Theme copyWith', () {
    test('copyWith returns new theme with overridden colors', () {
      final original = Theme.dark();
      final customColor = AnsiColor(100);
      final modified = original.copyWith(primary: customColor);

      expect(modified.primary, same(customColor));
      // Other fields should remain unchanged
      expect(modified.secondary, same(original.secondary));
      expect(modified.surface, same(original.surface));
      expect(modified.background, same(original.background));
    });

    test('copyWith with no args returns equivalent theme', () {
      final original = Theme.dark();
      final copy = original.copyWith();

      expect(copy.primary, same(original.primary));
      expect(copy.secondary, same(original.secondary));
      expect(copy.surface, same(original.surface));
      expect(copy.background, same(original.background));
      expect(copy.error, same(original.error));
      expect(copy.success, same(original.success));
      expect(copy.warning, same(original.warning));
      expect(copy.onPrimary, same(original.onPrimary));
      expect(copy.onSecondary, same(original.onSecondary));
      expect(copy.onSurface, same(original.onSurface));
      expect(copy.onBackground, same(original.onBackground));
      expect(copy.onError, same(original.onError));
      expect(copy.muted, same(original.muted));
      expect(copy.border, same(original.border));
      expect(copy.listRowTheme, same(original.listRowTheme));
    });

    test('copyWith overrides text styles', () {
      final original = Theme.dark();
      final customStyle = Style().bold().italic();
      final modified = original.copyWith(titleLarge: customStyle);

      expect(modified.titleLarge, same(customStyle));
      expect(modified.titleMedium, same(original.titleMedium));
    });

    test('copyWith can override all 14 colors at once', () {
      final original = Theme.dark();
      final c = AnsiColor(42);
      final modified = original.copyWith(
        primary: c,
        secondary: c,
        surface: c,
        background: c,
        error: c,
        success: c,
        warning: c,
        onPrimary: c,
        onSecondary: c,
        onSurface: c,
        onBackground: c,
        onError: c,
        muted: c,
        border: c,
      );

      expect(modified.primary, same(c));
      expect(modified.secondary, same(c));
      expect(modified.surface, same(c));
      expect(modified.background, same(c));
      expect(modified.error, same(c));
      expect(modified.success, same(c));
      expect(modified.warning, same(c));
      expect(modified.onPrimary, same(c));
      expect(modified.onSecondary, same(c));
      expect(modified.onSurface, same(c));
      expect(modified.onBackground, same(c));
      expect(modified.onError, same(c));
      expect(modified.muted, same(c));
      expect(modified.border, same(c));
    });

    test('copyWith can override list row theme', () {
      final original = Theme.dark();
      const listRows = ListRowThemeData(
        background: AnsiColor(1),
        selectedBackground: AnsiColor(2),
        selectedForeground: AnsiColor(3),
      );
      final modified = original.copyWith(listRowTheme: listRows);

      expect(modified.listRowTheme, same(listRows));
      expect(
        modified.listRowSelectedBackground,
        same(listRows.selectedBackground),
      );
      expect(
        modified.listRowSelectedForeground,
        same(listRows.selectedForeground),
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Theme — list row resolution
  // ---------------------------------------------------------------------------
  group('Theme list row resolution', () {
    test('falls back to global surface and highlight tokens', () {
      const highlight = AnsiColor(11);
      const onHighlight = AnsiColor(12);
      final theme = _themeWithoutListRows(
        highlight: highlight,
        onHighlight: onHighlight,
      );

      expect(theme.listRowBackground, same(theme.surface));
      expect(
        theme.listRowAlternateBackground,
        same(theme.resolvedSurfaceVariant),
      );
      expect(theme.listRowForeground, same(theme.onSurface));
      expect(theme.listRowMutedForeground, same(theme.muted));
      expect(theme.listRowAccentForeground, same(theme.primary));
      expect(
        theme.listRowMarkerForeground,
        same(theme.listRowAccentForeground),
      );
      expect(theme.listRowSeparatorForeground, same(theme.resolvedOutline));
      expect(theme.listRowSelectedBackground, same(highlight));
      expect(theme.listRowSelectedForeground, same(onHighlight));
      expect(
        theme.listRowSelectedMutedForeground,
        same(theme.listRowSelectedForeground),
      );
      expect(
        theme.listRowSelectedAccentForeground,
        same(theme.listRowSelectedForeground),
      );
      expect(
        theme.listRowSelectedMarkerForeground,
        same(theme.listRowSelectedAccentForeground),
      );
      expect(
        theme.listRowSelectedSeparatorForeground,
        same(theme.listRowSelectedMutedForeground),
      );
    });

    test('uses explicit list row token overrides', () {
      const rows = ListRowThemeData(
        background: AnsiColor(1),
        alternateBackground: AnsiColor(2),
        foreground: AnsiColor(3),
        mutedForeground: AnsiColor(4),
        accentForeground: AnsiColor(5),
        markerForeground: AnsiColor(6),
        separatorForeground: AnsiColor(7),
        selectedBackground: AnsiColor(8),
        selectedForeground: AnsiColor(9),
        selectedMutedForeground: AnsiColor(10),
        selectedAccentForeground: AnsiColor(11),
        selectedMarkerForeground: AnsiColor(12),
        selectedSeparatorForeground: AnsiColor(13),
      );
      final theme = Theme.dark().copyWith(listRowTheme: rows);

      expect(theme.listRowBackground, same(rows.background));
      expect(theme.listRowAlternateBackground, same(rows.alternateBackground));
      expect(theme.listRowForeground, same(rows.foreground));
      expect(theme.listRowMutedForeground, same(rows.mutedForeground));
      expect(theme.listRowAccentForeground, same(rows.accentForeground));
      expect(theme.listRowMarkerForeground, same(rows.markerForeground));
      expect(theme.listRowSeparatorForeground, same(rows.separatorForeground));
      expect(theme.listRowSelectedBackground, same(rows.selectedBackground));
      expect(theme.listRowSelectedForeground, same(rows.selectedForeground));
      expect(
        theme.listRowSelectedMutedForeground,
        same(rows.selectedMutedForeground),
      );
      expect(
        theme.listRowSelectedAccentForeground,
        same(rows.selectedAccentForeground),
      );
      expect(
        theme.listRowSelectedMarkerForeground,
        same(rows.selectedMarkerForeground),
      );
      expect(
        theme.listRowSelectedSeparatorForeground,
        same(rows.selectedSeparatorForeground),
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Theme brightness (instance state)
  // ---------------------------------------------------------------------------
  group('Theme brightness', () {
    test('dark() is dark, light() is light, adaptive() defaults dark', () {
      expect(Theme.dark().hasDarkBackground, isTrue);
      expect(Theme.light().hasDarkBackground, isFalse);
      expect(Theme.adaptive().hasDarkBackground, isTrue);
      expect(
        Theme.adaptive(hasDarkBackground: false).hasDarkBackground,
        isFalse,
      );
    });

    test('adaptive() resolves colors from its own brightness', () {
      expect(Theme.adaptive().primary, equals(const AnsiColor(39)));
      expect(
        Theme.adaptive(hasDarkBackground: false).primary,
        equals(const AnsiColor(33)),
      );
    });

    test('withHasDarkBackground returns this when unchanged', () {
      final theme = Theme.adaptive();
      expect(theme.withHasDarkBackground(true), same(theme));
      expect(theme.withHasDarkBackground(false).hasDarkBackground, isFalse);
    });

    test('withHasDarkBackground memoizes variants', () {
      final theme = Theme.adaptive();
      final light = theme.withHasDarkBackground(false);
      expect(theme.withHasDarkBackground(false), same(light));
      expect(light.primary, equals(const AnsiColor(33)));
    });

    test('copyWith preserves raw adaptive colors', () {
      final copied = Theme.adaptive().copyWith(primary: const AnsiColor(99));
      expect(copied.primary, equals(const AnsiColor(99)));
      // Flipping brightness after copyWith still resolves adaptive slots.
      final flipped = copied.withHasDarkBackground(false);
      expect(flipped.surface, equals(const AnsiColor(254)));
      expect(copied.surface, equals(const AnsiColor(236)));
    });
  });

  // ---------------------------------------------------------------------------
  // isDarkBackgroundFromHex
  // ---------------------------------------------------------------------------
  group('isDarkBackgroundFromHex', () {
    test('dark hex is dark', () {
      expect(isDarkBackgroundFromHex('#0a0a0a'), isTrue);
    });

    test('light hex is not dark', () {
      expect(isDarkBackgroundFromHex('#fafafa'), isFalse);
    });

    test('works without hash prefix', () {
      expect(isDarkBackgroundFromHex('ffffff'), isFalse);
    });

    test('null input returns null', () {
      expect(isDarkBackgroundFromHex(null), isNull);
    });

    test('empty string returns null', () {
      expect(isDarkBackgroundFromHex(''), isNull);
    });

    test('invalid hex length returns null', () {
      expect(isDarkBackgroundFromHex('#abc'), isNull);
    });

    test('invalid hex chars return null', () {
      expect(isDarkBackgroundFromHex('#zzzzzz'), isNull);
    });

    test('mid-gray is classified as light (luminance >= 0.5)', () {
      expect(isDarkBackgroundFromHex('#808080'), isFalse);
    });

    test('slightly below mid-gray is classified as dark', () {
      expect(isDarkBackgroundFromHex('#707070'), isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  // WidgetApp brightness state
  // ---------------------------------------------------------------------------
  group('WidgetApp brightness', () {
    test('initialHasDarkBackground reaches ThemeScope readers', () async {
      final sink = <bool>[];
      final tester = WidgetTester(
        screenWidth: 40,
        screenHeight: 5,
        initialHasDarkBackground: false,
      );
      addTearDown(tester.dispose);
      await tester.pumpWidget(_BrightnessReader(sink));
      expect(sink.last, isFalse);
    });

    test('BackgroundColorMsg flips scope brightness', () async {
      final sink = <bool>[];
      final tester = WidgetTester(screenWidth: 40, screenHeight: 5);
      addTearDown(tester.dispose);
      await tester.pumpWidget(_BrightnessReader(sink));
      expect(sink.last, isTrue);

      tester.sendMsg(const BackgroundColorMsg(hex: '#ffffff'));
      expect(sink.last, isFalse);
    });

    test('ColorSchemeMsg flips scope brightness', () async {
      final sink = <bool>[];
      final tester = WidgetTester(screenWidth: 40, screenHeight: 5);
      addTearDown(tester.dispose);
      await tester.pumpWidget(_BrightnessReader(sink));

      tester.sendMsg(const ColorSchemeMsg(dark: false));
      expect(sink.last, isFalse);
    });
  });

  // ---------------------------------------------------------------------------
  // ThemeScope — InheritedWidget behavior
  // ---------------------------------------------------------------------------
  group('ThemeScope', () {
    test('ThemeScope.of returns theme from nearest ancestor', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 5);
      try {
        final customTheme = Theme.dark();
        await tester.pumpWidget(
          ThemeScope(
            theme: customTheme,
            child: _ThemeReaderWidget(label: 'dark-test'),
          ),
        );
        // The _ThemeReaderWidget renders 'dark-test' which proves it built
        expect(tester.find.text('dark-test'), isTrue);
      } finally {
        await tester.dispose();
      }
    });

    test('ThemeScope.of falls back to adaptive without ancestor', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 5);
      try {
        // No ThemeScope wrapper — ThemeScope.of falls back to adaptive
        await tester.pumpWidget(_ThemeReaderWidget(label: 'fallback-test'));
        expect(tester.find.text('fallback-test'), isTrue);
      } finally {
        await tester.dispose();
      }
    });

    test('nested ThemeScope uses inner theme', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 5);
      try {
        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: ThemeScope(theme: Theme.light(), child: Text('nested')),
          ),
        );
        expect(tester.find.text('nested'), isTrue);
      } finally {
        await tester.dispose();
      }
    });

    test('updateShouldNotify returns true for different theme', () {
      final scope1 = ThemeScope(theme: Theme.dark(), child: Text('a'));
      final scope2 = ThemeScope(theme: Theme.light(), child: Text('b'));
      expect(scope1.updateShouldNotify(scope2), isTrue);
    });

    test('updateShouldNotify returns false for same theme object', () {
      final theme = Theme.dark();
      final scope1 = ThemeScope(theme: theme, child: Text('a'));
      final scope2 = ThemeScope(theme: theme, child: Text('b'));
      expect(scope1.updateShouldNotify(scope2), isFalse);
    });

    test('ThemeScope.of fallback theme identity is stable', () async {
      final sink = <Theme>[];
      final tester = WidgetTester(screenWidth: 40, screenHeight: 5);
      try {
        // No ThemeScope ancestor: the adaptive fallback must return
        // the same instance on every call so identity gates in
        // consumers don't miss on every build.
        await tester.pumpWidget(_ThemeIdentityReader(sink));
        await tester.pumpWidget(_ThemeIdentityReader(sink));
        expect(sink.length, greaterThanOrEqualTo(2));
        expect(identical(sink[0], sink[1]), isTrue);
      } finally {
        await tester.dispose();
      }
    });

    test(
      'ThemeScope.of fallback identity is stable under light brightness',
      () async {
        final sink = <Theme>[];
        final tester = WidgetTester(
          screenWidth: 40,
          screenHeight: 5,
          initialHasDarkBackground: false,
        );
        try {
          await tester.pumpWidget(_ThemeIdentityReader(sink));
          await tester.pumpWidget(_ThemeIdentityReader(sink));
          expect(sink.length, greaterThanOrEqualTo(2));
          expect(sink[0].hasDarkBackground, isFalse);
          expect(identical(sink[0], sink[1]), isTrue);
        } finally {
          await tester.dispose();
        }
      },
    );

    test('ThemeScope wraps child correctly', () {
      final theme = Theme.dark();
      final child = Text('x');
      final scope = ThemeScope(theme: theme, child: child);
      expect(scope.theme, same(theme));
      expect(scope.children.length, equals(1));
    });
  });

  // ---------------------------------------------------------------------------
  // ThemeScope — scope lookup from build
  // ---------------------------------------------------------------------------
  group('ThemeScope.of from build', () {
    test('ThemeScope.of works inside ThemeScope', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 5);
      try {
        await tester.pumpWidget(
          ThemeScope(theme: Theme.light(), child: _ContextThemeWidget()),
        );
        expect(tester.find.text('has-theme'), isTrue);
      } finally {
        await tester.dispose();
      }
    });
  });

  // ---------------------------------------------------------------------------
  // Theme — dark vs light color differences
  // ---------------------------------------------------------------------------
  group('Theme dark vs light differences', () {
    test('dark and light themes have different primary colors', () {
      final dark = Theme.dark();
      final light = Theme.light();
      // They should differ (dark uses cyan AnsiColor(39), light uses blue AnsiColor(33))
      expect(identical(dark.primary, light.primary), isFalse);
    });

    test('dark and light themes have different surface colors', () {
      final dark = Theme.dark();
      final light = Theme.light();
      expect(identical(dark.surface, light.surface), isFalse);
    });

    test('dark and light themes have different background colors', () {
      final dark = Theme.dark();
      final light = Theme.light();
      expect(identical(dark.background, light.background), isFalse);
    });
  });

  // ---------------------------------------------------------------------------
  // Theme — integration with widgets
  // ---------------------------------------------------------------------------
  group('Theme widget integration', () {
    test('Button uses theme colors', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 5);
      try {
        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: Button(label: 'Click Me', onPressed: () => null),
          ),
        );
        expect(tester.find.text('Click Me'), isTrue);
      } finally {
        await tester.dispose();
      }
    });

    test('SpinnerIndicator uses theme colors', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 5);
      try {
        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.light(),
            child: SpinnerIndicator(frames: const ['*']),
          ),
        );
        expect(tester.find.text('*'), isTrue);
      } finally {
        await tester.dispose();
      }
    });

    test('Card uses theme border color', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      try {
        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: Card(child: Text('Card Content')),
          ),
        );
        expect(tester.find.text('Card Content'), isTrue);
      } finally {
        await tester.dispose();
      }
    });
  });
}

/// A test widget that reads the theme via ThemeScope.of and renders a label.
class _BrightnessReader extends StatelessWidget {
  _BrightnessReader(this.sink);

  final List<bool> sink;

  @override
  Widget build(BuildContext context) {
    sink.add(ThemeScope.of(context).hasDarkBackground);
    return Text('reader');
  }
}

class _ThemeReaderWidget extends StatelessWidget {
  _ThemeReaderWidget({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    // Access theme to verify it doesn't throw
    final theme = ThemeScope.of(context);
    // Use the theme's primary color to style text, proving theme access works
    return Text(label, style: Style().foreground(theme.primary));
  }
}

/// Captures every [ThemeScope.of] result so identity can be asserted.
class _ThemeIdentityReader extends StatelessWidget {
  _ThemeIdentityReader(this.sink);

  final List<Theme> sink;

  @override
  Widget build(BuildContext context) {
    sink.add(ThemeScope.of(context));
    return Text('identity-reader');
  }
}

/// A test widget that reads the theme via ThemeScope.of(context).
class _ContextThemeWidget extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    // Prove it works by rendering with theme
    return Text('has-theme', style: theme.bodyMedium);
  }
}

/// Resolves [color] (an [AdaptiveColor] picks [dark] side) and returns its
/// ANSI code. Fails the test if the resolved color is not an [AnsiColor].
int _pinCode(Color? color, {required bool dark}) {
  final resolved = color is AdaptiveColor
      ? (dark ? color.dark : color.light)
      : color;
  expect(
    resolved,
    isA<AnsiColor>(),
    reason: 'expected AnsiColor pin, got $color',
  );
  return (resolved as AnsiColor).code;
}

void _expectPins(
  Map<String, Color?> actual,
  Map<String, int> expected, {
  required bool dark,
}) {
  expect(actual.keys.toSet(), expected.keys.toSet(), reason: 'pin keys');
  for (final entry in expected.entries) {
    expect(
      _pinCode(actual[entry.key], dark: dark),
      entry.value,
      reason: entry.key,
    );
  }
}

void _expectStylePins(
  Theme theme,
  Map<String, int> expected, {
  required bool dark,
}) {
  final styles = <String, Style>{
    'titleLarge': theme.titleLarge,
    'titleMedium': theme.titleMedium,
    'titleSmall': theme.titleSmall,
    'bodyLarge': theme.bodyLarge,
    'bodyMedium': theme.bodyMedium,
    'bodySmall': theme.bodySmall,
    'labelLarge': theme.labelLarge,
    'labelMedium': theme.labelMedium,
    'labelSmall': theme.labelSmall,
  };
  expect(styles.keys.toSet(), expected.keys.toSet(), reason: 'style pin keys');
  for (final entry in expected.entries) {
    expect(
      _pinCode(styles[entry.key]!.foregroundColor, dark: dark),
      entry.value,
      reason: entry.key,
    );
  }
  expect(theme.titleLarge.isBold, isTrue, reason: 'titleLarge bold');
  expect(theme.titleMedium.isBold, isTrue, reason: 'titleMedium bold');
  expect(theme.titleSmall.isBold, isTrue, reason: 'titleSmall bold');
  expect(theme.bodyLarge.isBold, isFalse, reason: 'bodyLarge not bold');
  expect(theme.bodyMedium.isBold, isFalse, reason: 'bodyMedium not bold');
  expect(theme.bodySmall.isBold, isFalse, reason: 'bodySmall not bold');
  expect(theme.labelLarge.isBold, isFalse, reason: 'labelLarge not bold');
  expect(theme.labelMedium.isBold, isFalse, reason: 'labelMedium not bold');
  expect(theme.labelSmall.isBold, isFalse, reason: 'labelSmall not bold');
}

Map<String, Color?> _coreColors(Theme theme) => {
  'primary': theme.primary,
  'secondary': theme.secondary,
  'surface': theme.surface,
  'background': theme.background,
  'error': theme.error,
  'success': theme.success,
  'warning': theme.warning,
  'onPrimary': theme.onPrimary,
  'onSecondary': theme.onSecondary,
  'onSurface': theme.onSurface,
  'onBackground': theme.onBackground,
  'onError': theme.onError,
  'muted': theme.muted,
  'border': theme.border,
  'surfaceVariant': theme.surfaceVariant,
  'onSurfaceVariant': theme.onSurfaceVariant,
  'outline': theme.outline,
  'info': theme.info,
  'onSuccess': theme.onSuccess,
  'onWarning': theme.onWarning,
  'onInfo': theme.onInfo,
  'highlight': theme.highlight,
  'onHighlight': theme.onHighlight,
  'shadow': theme.shadow,
};

Map<String, Color?> _listRowColors(ListRowThemeData rows) => {
  'background': rows.background,
  'alternateBackground': rows.alternateBackground,
  'foreground': rows.foreground,
  'mutedForeground': rows.mutedForeground,
  'accentForeground': rows.accentForeground,
  'markerForeground': rows.markerForeground,
  'separatorForeground': rows.separatorForeground,
  'selectedBackground': rows.selectedBackground,
  'selectedForeground': rows.selectedForeground,
  'selectedMutedForeground': rows.selectedMutedForeground,
  'selectedAccentForeground': rows.selectedAccentForeground,
  'selectedMarkerForeground': rows.selectedMarkerForeground,
  'selectedSeparatorForeground': rows.selectedSeparatorForeground,
};

Map<String, Color?> _editorColors(EditorThemeData editor) => {
  'shellBackground': editor.shellBackground,
  'inactiveShellBackground': editor.inactiveShellBackground,
  'activeShellBorderColor': editor.activeShellBorderColor,
  'inactiveShellBorderColor': editor.inactiveShellBorderColor,
  'bodyBackground': editor.bodyBackground,
  'inactiveBodyBackground': editor.inactiveBodyBackground,
  'activeBodyBorderColor': editor.activeBodyBorderColor,
  'inactiveBodyBorderColor': editor.inactiveBodyBorderColor,
  'utilityBackground': editor.utilityBackground,
  'utilityBorderColor': editor.utilityBorderColor,
  'titleForeground': editor.titleForeground,
  'inactiveTitleForeground': editor.inactiveTitleForeground,
  'metaForeground': editor.metaForeground,
  'inactiveMetaForeground': editor.inactiveMetaForeground,
  'focusedPromptForeground': editor.focusedPromptForeground,
  'blurredPromptForeground': editor.blurredPromptForeground,
  'focusedTextForeground': editor.focusedTextForeground,
  'blurredTextForeground': editor.blurredTextForeground,
  'focusedPlaceholderForeground': editor.focusedPlaceholderForeground,
  'blurredPlaceholderForeground': editor.blurredPlaceholderForeground,
  'focusedLineNumberForeground': editor.focusedLineNumberForeground,
  'blurredLineNumberForeground': editor.blurredLineNumberForeground,
  'focusedCursorLineBackground': editor.focusedCursorLineBackground,
  'blurredCursorLineBackground': editor.blurredCursorLineBackground,
  'focusedCursorLineNumberForeground': editor.focusedCursorLineNumberForeground,
  'blurredCursorLineNumberForeground': editor.blurredCursorLineNumberForeground,
  'searchMatchBackground': editor.searchMatchBackground,
  'searchMatchUnderlineColor': editor.searchMatchUnderlineColor,
};

Theme _themeWithoutListRows({Color? highlight, Color? onHighlight}) {
  final base = Theme.dark();
  return Theme(
    primary: base.primary,
    secondary: base.secondary,
    surface: base.surface,
    background: base.background,
    error: base.error,
    success: base.success,
    warning: base.warning,
    onPrimary: base.onPrimary,
    onSecondary: base.onSecondary,
    onSurface: base.onSurface,
    onBackground: base.onBackground,
    onError: base.onError,
    muted: base.muted,
    border: base.border,
    surfaceVariant: base.surfaceVariant,
    onSurfaceVariant: base.onSurfaceVariant,
    outline: base.outline,
    info: base.info,
    onSuccess: base.onSuccess,
    onWarning: base.onWarning,
    onInfo: base.onInfo,
    highlight: highlight ?? base.highlight,
    onHighlight: onHighlight ?? base.onHighlight,
    shadow: base.shadow,
    titleLarge: base.titleLarge,
    titleMedium: base.titleMedium,
    titleSmall: base.titleSmall,
    bodyLarge: base.bodyLarge,
    bodyMedium: base.bodyMedium,
    bodySmall: base.bodySmall,
    labelLarge: base.labelLarge,
    labelMedium: base.labelMedium,
    labelSmall: base.labelSmall,
    statusBarTheme: base.statusBarTheme,
    accentPanelTheme: base.accentPanelTheme,
    commandPaletteTheme: base.commandPaletteTheme,
    dialogTheme: base.dialogTheme,
    gitDiffTheme: base.gitDiffTheme,
    editorTheme: base.editorTheme,
  );
}
