import 'package:artisanal_widgets/widgets.dart' show BuildContext, Widget;
import 'package:signals_core/signals_core.dart' show ReadonlySignal;

import 'hooks/framework.dart';
import 'hooks/signals.dart' show useSignalValue;

typedef SignalValueWidgetBuilder<T> =
    Widget Function(BuildContext context, T value);

/// Builds a subtree from a borrowed signal's current value,
/// rebuilding when the signal changes.
final class SignalValueBuilder<T> extends SignalWidget {
  SignalValueBuilder({
    required this.signal,
    required this.builder,
    super.key,
  });

  final ReadonlySignal<T> signal;
  final SignalValueWidgetBuilder<T> builder;

  @override
  Widget build(BuildContext context) => builder(context, useSignalValue(signal));
}
