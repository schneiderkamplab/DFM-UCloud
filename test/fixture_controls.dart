import 'package:flutter_test/flutter_test.dart';

/// Native integration bindings can settle before platform replies and route
/// transitions. Wait for the intended control and verify it is tappable.
extension FixtureControls on WidgetTester {
  Future<void> waitForControl(Finder control) async {
    for (var i = 0; i < 80; i++) {
      if (control.evaluate().isNotEmpty) return;
      await pump(const Duration(milliseconds: 80));
    }
    fail('Missing fixture control: $control');
  }

  Future<void> tapControl(Finder control) async {
    await waitForControl(control);
    await ensureVisible(control);
    await pumpAndSettle();
    await waitForControl(control.hitTestable());
    await tap(control);
    await pumpAndSettle();
  }
}
