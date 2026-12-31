import 'package:material_ui/material_ui.dart';

class TvChoice<T> {
  const TvChoice(this.value, this.label, {this.enabled = true});

  final T value;
  final String label;
  final bool enabled;
}

/// A short list to pick one value from; starts at the current one.
class TvChoiceDialog<T> extends StatelessWidget {
  const TvChoiceDialog({
    super.key,
    required this.title,
    required this.choices,
    this.selected,
  });

  final String title;
  final List<TvChoice<T>> choices;
  final T? selected;

  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    required List<TvChoice<T>> choices,
    T? selected,
  }) {
    final theme = Theme.of(context);
    return showDialog<T>(
      context: context,
      builder: (_) => Theme(
        data: theme,
        child: TvChoiceDialog<T>(
          title: title,
          choices: choices,
          selected: selected,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasSelected = choices.any(
      (choice) => choice.enabled && choice.value == selected,
    );
    final firstEnabled = choices.indexWhere((choice) => choice.enabled);
    return AlertDialog(
      title: Text(title),
      contentPadding: const .symmetric(vertical: 12),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: .min,
            children: [
              for (final (index, choice) in choices.indexed)
                ListTile(
                  autofocus: hasSelected
                      ? choice.value == selected
                      : index == firstEnabled,
                  enabled: choice.enabled,
                  selected: choice.value == selected,
                  contentPadding: const .symmetric(horizontal: 24),
                  title: Text(choice.label),
                  trailing: choice.value == selected
                      ? const Icon(Icons.done)
                      : null,
                  onTap: () => Navigator.pop(context, choice.value),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
