import 'package:clipshrink/main.dart';
import 'package:clipshrink/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('ClipShrink renders empty state and presets', (tester) async {
    await tester.pumpWidget(const ClipShrinkApp());

    expect(find.text('ClipShrink'), findsOneWidget);
    expect(find.text('Free up phone storage'), findsOneWidget);
    expect(find.text('Metadata & date order preserved'), findsOneWidget);
    expect(find.text('High'), findsOneWidget);
    expect(find.text('Balanced'), findsOneWidget);
    expect(find.text('Compact'), findsOneWidget);
  });

  test('formatBytes and formatDuration produce readable output', () {
    expect(formatBytes(0), '0 B');
    expect(formatBytes(1024), '1.0 KB');
    expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
    expect(formatDuration(90000), '1:30');
    expect(formatDuration(3661000), '1:01:01');
  });
}
