/// Model list dialog — searchable list of available models.
library;

import 'package:artisanal/style.dart' as style;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../models/chat_model.dart';
import '../theme.dart';

class ModelListDialog extends w.StatelessWidget {
  /// Shows a [ModelListDialog] in a modal dialog route.
  ///
  /// Returns a [Future] that resolves to the selected [ModelOption] or
  /// `null` if the dialog is dismissed without selection.
  static Future<ModelOption?> show(
    w.NavigatorState navigator, {
    required List<ModelOption> models,
    required String currentModelName,
    void Function(ModelOption model)? onSelect,
    bool barrierDismissible = true,
  }) {
    return navigator.showDialog<ModelOption>(
      barrierDismissible: barrierDismissible,
      builder: (ctx) => ModelListDialog(
        models: models,
        currentModelName: currentModelName,
        onSelect: (model) {
          w.Navigator.of(ctx).pop(model);
          onSelect?.call(model);
        },
        onDismiss: () {
          w.Navigator.of(ctx).pop();
        },
      ),
    );
  }

  ModelListDialog({
    required this.models,
    required this.currentModelName,
    this.onSelect,
    this.onDismiss,
    super.key,
  });

  final List<ModelOption> models;
  final String currentModelName;
  final void Function(ModelOption model)? onSelect;
  final void Function()? onDismiss;

  @override
  w.Widget build(w.BuildContext context) {
    final cpTheme = w.ThemeScope.of(context).commandPaletteTheme;
    final shortcutFg = cpTheme?.shortcutForeground ?? OC.textMuted;

    return w.DialogSelect<ModelOption>(
      width: 64,
      height: 22,
      title: 'Models',
      searchHint: 'Search models...',
      items: [
        for (final model in models)
          w.DialogSelectItem<ModelOption>(
            label: model.modelName,
            value: model,
            // footer is display-only; searchTerms keeps provider searchable.
            footer: model.providerName,
            searchTerms: [model.providerName],
            isCurrent: model.modelName == currentModelName,
          ),
      ],
      onSelect: (item) => onSelect?.call(item.value!),
      onDismiss: onDismiss == null
          ? null
          : () {
              onDismiss!();
              return tui.Cmd.none();
            },
      emptyBuilder: (query) => w.Padding(
        padding: const w.EdgeInsets.only(left: 1),
        child: w.Text(
          query.isEmpty ? 'No models' : 'No models matching "$query"',
          style: style.Style()..foreground(shortcutFg),
        ),
      ),
      trailing: (filteredCount, _) => w.Text(
        '$filteredCount model${filteredCount == 1 ? '' : 's'}',
        style: style.Style()
          ..foreground(shortcutFg)
          ..dim(),
      ),
    );
  }
}
