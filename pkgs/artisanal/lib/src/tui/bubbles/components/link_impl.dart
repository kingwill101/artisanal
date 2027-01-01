import 'dart:io' as io;

import 'package:ultraviolet/rendering.dart' show UvAnsi;

import '../../../style/color.dart';
import '../../../style/style.dart';
import '../../../terminal/ansi.dart';
import 'base.dart';
import 'link_support.dart';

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
    final linkText =
        '${UvAnsi.setHyperlink(url, params)}$displayText${UvAnsi.resetHyperlink()}';

    if (styled) {
      return '${Ansi.sgrParams(const [4, 34])}$linkText${Ansi.reset}';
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
  /// honor OSC 8 hyperlinks. See `supportsOsc8Terminal` for the rules;
  /// unknown terminals report `false`.
  static bool supportsOsc8({
    required String term,
    required String termProgram,
    bool hasWtSession = false,
    String? conemuAnsi,
  }) => supportsOsc8Terminal(
    term: term,
    termProgram: termProgram,
    hasWtSession: hasWtSession,
    conemuAnsi: conemuAnsi,
  );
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
    final linkText =
        '${UvAnsi.setHyperlink(url, params)}$displayText${UvAnsi.resetHyperlink()}';

    if (styled) {
      return '${Ansi.sgrParams(const [4, 34])}$linkText${Ansi.reset}';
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
    final linkText =
        '${UvAnsi.setHyperlink(url, params)}$displayText${UvAnsi.resetHyperlink()}';

    if (styled) {
      return '${Ansi.sgrParams(const [4, 34])}$linkText${Ansi.reset}';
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
            '${UvAnsi.setHyperlink(link.url, params)}${link.url}${UvAnsi.resetHyperlink()}';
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
