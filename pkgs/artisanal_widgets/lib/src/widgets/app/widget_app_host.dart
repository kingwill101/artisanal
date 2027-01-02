part of 'widget_app.dart';

class _MediaQueryHost extends StatelessWidget {
  _MediaQueryHost({
    super.key,
    required this.data,
    required this.metricsHolder,
    required this.selectionMode,
    this.selectionController,
    required this.child,
  });

  final MediaQueryData data;
  final RenderMetricsHolder metricsHolder;
  final SelectionController? selectionController;
  final TextSelectionMode selectionMode;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: data,
      child: RenderMetricsProvider(
        holder: metricsHolder,
        child: GlobalSelectionScope(
          controller: selectionController,
          mode: selectionMode,
          child: FocusScope(child: child),
        ),
      ),
    );
  }
}

class _ErrorScreen extends StatefulWidget {
  _ErrorScreen({
    required this.error,
    required this.stackTrace,
    required this._onDismiss,
  });

  final String error;
  final String stackTrace;
  final CmdCallback _onDismiss;

  @override
  State<_ErrorScreen> createState() => _ErrorScreenState();
}

class _ErrorScreenState extends State<_ErrorScreen> {
  @override
  Widget build(BuildContext context) {
    final errorStyle = Style()
      ..foreground(Colors.red)
      ..bold(true);
    final detailStyle = Style()..foreground(Colors.red);

    return Column(
      children: [
        Text('Unhandled exception', style: errorStyle),
        Text(widget.error, style: detailStyle),
        Expanded(
          child: SingleChildScrollView(
            child: Text(widget.stackTrace, style: detailStyle),
          ),
        ),
        Button(
          label: 'Copy',
          onPressed: () =>
              Cmd.setClipboard('${widget.error}\n${widget.stackTrace}'),
        ),
        Button(label: 'Dismiss', onPressed: widget._onDismiss),
      ],
    );
  }

  @override
  Cmd? handleIntercept(Msg msg) {
    if (msg is KeyMsg) {
      final key = msg.key;
      if (key.type == KeyType.escape) {
        widget._onDismiss();
        return Cmd.none();
      }
    }
    return null;
  }
}

final class _RenderMetricsInjectionMsg extends Msg {
  const _RenderMetricsInjectionMsg(this.injection);

  final RenderMetricsInjection injection;
}

final class _MountInitReadyMsg extends Msg {
  const _MountInitReadyMsg();
}

final class _DeferredCommandReadyMsg extends Msg {
  const _DeferredCommandReadyMsg();
}

final class _BuildReadyMsg extends Msg {
  const _BuildReadyMsg();
}
