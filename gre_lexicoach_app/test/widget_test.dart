import 'package:flutter_test/flutter_test.dart';
import 'package:gre_lexicoach_app/app.dart';

void main() {
  testWidgets('App renders GRE LexiCoach title', (WidgetTester tester) async {
    await tester.pumpWidget(const GRELexiCoachApp());
    expect(find.text('GRE LexiCoach'), findsOneWidget);
  });
}
