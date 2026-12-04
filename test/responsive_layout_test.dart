import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bim_stress_sim/main.dart';
import 'package:bim_stress_sim/widgets/viewport_3d.dart';

/// Renders the full app at phone, tablet and desktop sizes and fails on any
/// layout error (RenderFlex overflow, unbounded constraints, ...). Also guards
/// against the 3D viewport collapsing to zero height inside the desktop shell.
void main() {
  const sizes = <Size>[
    Size(360, 640),
    Size(412, 915),
    Size(720, 1024),
    Size(900, 700),
    Size(1060, 760),
    Size(1280, 720),
    Size(1600, 940),
    Size(1920, 1080),
  ];

  for (final size in sizes) {
    testWidgets('no layout errors at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final errors = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (details) => errors.add(details.exceptionAsString());
      try {
        await tester.pumpWidget(
          const BimStressSimApp(
            enableAutoUpdateCheck: false,
            backgroundAnalysis: false,
          ),
        );
        await tester.pumpAndSettle();
      } finally {
        FlutterError.onError = previous;
      }

      expect(errors, isEmpty);

      final viewport = find.byType(StructuralViewport3D);
      expect(viewport, findsOneWidget);
      final box = tester.renderObject<RenderBox>(viewport);
      expect(box.size.width, greaterThan(200));
      expect(box.size.height, greaterThan(200));
    });
  }
}
