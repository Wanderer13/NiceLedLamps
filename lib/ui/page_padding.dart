import 'package:material_ui/material_ui.dart';

/// Page padding that also clears the system bars. Android 15 and newer draw the
/// app behind them, and a list with its own padding does not avoid them itself.
EdgeInsets pagePadding(BuildContext context, EdgeInsets padding) {
  final bars = MediaQuery.paddingOf(context);
  return padding + EdgeInsets.only(left: bars.left, right: bars.right, bottom: bars.bottom);
}
