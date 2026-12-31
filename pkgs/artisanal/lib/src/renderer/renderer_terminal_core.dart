import 'package:ultraviolet/colorprofile.dart' as cp;
import 'package:ultraviolet/colorprofile.dart' as cp_downsample;

import '../style/color.dart' show ColorProfile;
import '../terminal/ansi.dart' show Ansi;

/// Shared color-profile and SGR downsampling logic for platform
/// `TerminalRenderer` implementations.
///
/// Each platform renderer owns one core and supplies its own profile/dark-background
/// detection callbacks and output target.
class TerminalRendererCore {
  TerminalRendererCore({
    required this._detectProfile,
    bool Function()? detectDarkBackground,
    ColorProfile? forceProfile,
    bool? forceDarkBackground,
    bool? forceNoAnsi,
    bool? forceIsTty,
  }) : _detectDarkBackground = detectDarkBackground ?? _trueDarkBackground,
       _overrideProfile = forceProfile,
       _overrideDarkBackground = forceDarkBackground,
       _overrideNoAnsi = forceNoAnsi,
       _overrideIsTty = forceIsTty;

  static bool _trueDarkBackground() => true;

  final cp.Profile Function(bool? forceIsTty) _detectProfile;
  final bool Function() _detectDarkBackground;
  ColorProfile? _overrideProfile;
  bool? _overrideDarkBackground;
  final bool? _overrideNoAnsi;
  final bool? _overrideIsTty;

  ColorProfile? _cachedProfile;
  bool? _cachedDarkBackground;
  cp.Profile? _cachedInternalProfile;

  ColorProfile get colorProfile {
    if (_overrideProfile != null) return _overrideProfile!;
    return _cachedProfile ??= _mapProfile(
      _cachedInternalProfile ??= _detectProfile(_overrideIsTty),
    );
  }

  set colorProfile(ColorProfile profile) {
    _overrideProfile = profile;
  }

  bool get hasDarkBackground {
    if (_overrideDarkBackground != null) return _overrideDarkBackground!;
    return _cachedDarkBackground ??= _detectDarkBackground();
  }

  set hasDarkBackground(bool value) {
    _overrideDarkBackground = value;
  }

  void invalidateProfileCache() {
    _cachedProfile = null;
    _cachedInternalProfile = null;
  }

  cp.Profile _effectiveInternalProfile() {
    if (_overrideNoAnsi == true) return cp.Profile.noTty;

    if (_overrideProfile != null) {
      return _internalFromColorProfile(_overrideProfile!);
    }

    return _cachedInternalProfile ??= _detectProfile(_overrideIsTty);
  }

  String process(String text) {
    final p = _effectiveInternalProfile();

    if (p == cp.Profile.noTty) {
      return Ansi.stripAnsi(text);
    }

    if (p == cp.Profile.trueColor) {
      return text;
    }

    return cp_downsample.downsampleSgr(text, p);
  }

  static cp.Profile _internalFromColorProfile(ColorProfile profile) {
    return switch (profile) {
      ColorProfile.trueColor => cp.Profile.trueColor,
      ColorProfile.ansi256 => cp.Profile.ansi256,
      ColorProfile.ansi => cp.Profile.ansi,
      ColorProfile.noColor => cp.Profile.ascii,
      ColorProfile.ascii => cp.Profile.noTty,
    };
  }

  static ColorProfile _mapProfile(cp.Profile profile) {
    return switch (profile) {
      cp.Profile.trueColor => ColorProfile.trueColor,
      cp.Profile.ansi256 => ColorProfile.ansi256,
      cp.Profile.ansi => ColorProfile.ansi,
      cp.Profile.ascii => ColorProfile.noColor,
      cp.Profile.noTty => ColorProfile.ascii,
      cp.Profile.unknown => ColorProfile.ascii,
    };
  }
}
