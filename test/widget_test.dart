import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartslope/main.dart';

void main() {
  testWidgets('SmartSlope login page renders', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: SmartSlopeLogin()),
    );

    expect(find.text('SmartSlope'), findsOneWidget);
    expect(find.text('Open dashboard'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));

    await tester.tap(find.text('Create account'));
    await tester.pump();
    expect(find.text('Register'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(3));

    await tester.ensureVisible(find.text('Back to login'));
    await tester.tap(find.text('Back to login'));
    await tester.pump();
    await tester.ensureVisible(find.text('Forgot password?'));
    await tester.tap(find.text('Forgot password?'));
    await tester.pump();
    expect(find.text('Send reset link'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });
}
