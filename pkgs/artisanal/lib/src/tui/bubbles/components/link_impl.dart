import 'dart:io' as io;

import '../../../style/color.dart';
import '../../../style/style.dart';
import 'base.dart';

class LinkComponent extends DisplayComponent {
  const LinkComponent({
    required this.url,
    this.text,
    this.id,
    this.styled = false,
    this.renderConfig = const RenderConfig(),
  });

  final String url;
  final String? text;
  final String? id;
  final bool styled;
  final RenderConfig renderConfig;

  @override
  String render() {
    final displayText = text ?? url;

    if (renderConfig.colorProfile == ColorProfile.ascii) {
      return displayText;
    }

    final params = id != null ? 'id=$id' : '';
    final linkText = '\x1B]8;$params;$url\x07$displayText\x1B]8;;\x07';

    if (styled) {
      return '\x1B[4;34m$linkText\x1B[0m';
    }

    return linkText;
  }

  static bool get isSupported => supportsOsc8(
    term: io.Platform.environment['TERM'] ?? '',
    termProgram: io.Platform.environment['TERM_PROGRAM'] ?? '',
    hasWtSession: io.Platform.environment['WT_SESSION'] != null,
    conemuAnsi: io.Platform.environment['ConEmuANSI'],
  );

  /// Whether a terminal identified by [term]/[termProgram] is known to
  /// honor OSC 8 hyperlinks.
  ///
  /// Generic ANSI support is not enough: `stdout.supportsAnsiEscapes`
  /// only proves SGR/Cursor sequences work, so unknown terminals report
  /// `false` rather than claiming clickable links they may not render
  /// (#20). Callers that know their terminal can show the raw URL
  /// alongside the label as a fallback.
  static bool supportsOsc8({
    required String term,
    required String termProgram,
    bool hasWtSession = false,
    String? conemuAnsi,
  }) {
    if (termProgram == 'iTerm.app') return true;
    if (termProgram == 'vscode') return true;
    if (termProgram == 'Hyper') return true;
    if (termProgram == 'WezTerm') return true;
    if (termProgram == 'ghostty') return true;
    if (hasWtSession) return true;
    if (conemuAnsi == 'ON') return true;
    if (term.contains('xterm') || term.contains('256color')) return true;
    if (term.contains('kitty') || term.contains('ghostty')) return true;
    if (term == 'foot' || term == 'foot-extra') return true;
    return false;
  }
}

class LinkGroupComponent extends DisplayComponent {
  LinkGroupComponent({
    this.prefix = 'link',
    this.renderConfig = const RenderConfig(),
  });

  final String prefix;
  final RenderConfig renderConfig;
  int _counter = 0;
  final List<_LinkEntry> _links = [];

  String add(String url, {String? text, bool styled = false}) {
    final id = '$prefix-${_counter++}';
    final displayText = text ?? url;
    final refNumber = _links.length + 1;

    _links.add(_LinkEntry(url: url, text: displayText, id: id));

    if (renderConfig.colorProfile == ColorProfile.ascii) {
      return '$displayText[$refNumber]';
    }

    final params = 'id=$id';
    final linkText = '\x1B]8;$params;$url\x07$displayText\x1B]8;;\x07';

    if (styled) {
      return '\x1B[4;34m$linkText\x1B[0m';
    }

    return linkText;
  }

  String createLink(String url, {String? text, bool styled = false}) {
    final id = '$prefix-inline-${_counter++}';
    final displayText = text ?? url;

    if (renderConfig.colorProfile == ColorProfile.ascii) {
      return displayText;
    }

    final params = 'id=$id';
    final linkText = '\x1B]8;$params;$url\x07$displayText\x1B]8;;\x07';

    if (styled) {
      return '\x1B[4;34m$linkText\x1B[0m';
    }

    return linkText;
  }

  @override
  String render() {
    if (_links.isEmpty) return '';

    final buffer = StringBuffer();
    final dim = renderConfig.configureStyle(Style().dim());
    for (var i = 0; i < _links.length; i++) {
      final link = _links[i];
      final refNumber = i + 1;

      if (i > 0) buffer.writeln();

      if (renderConfig.colorProfile != ColorProfile.ascii) {
        final params = 'id=${link.id}';
        final linkText =
            '\x1B]8;$params;${link.url}\x07${link.url}\x1B]8;;\x07';
        buffer.write('${dim.render('[$refNumber]')} $linkText');
      } else {
        buffer.write('[$refNumber] ${link.url}');
      }
    }

    return buffer.toString();
  }

  void clear() {
    _links.clear();
    _counter = 0;
  }
}

class _LinkEntry {
  _LinkEntry({required this.url, required this.text, required this.id});

  final String url;
  final String text;
  final String id;
}
