import 'package:flutter/widgets.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

/// A dialog of SmartDialog lies over the navigator and never takes the focus by
/// itself.
bool get hasSmartDialog =>
    SmartDialog.checkExist(dialogTypes: {.custom, .attach});

/// The page or dialog on top of the others.
ModalRoute<Object?>? get topRoute {
  Route<Object?>? top;
  // Asks for the last one and pops nothing.
  Get.key.currentState?.popUntil((route) {
    top = route;
    return true;
  });
  return switch (top) {
    final ModalRoute<Object?> route => route,
    _ => null,
  };
}
