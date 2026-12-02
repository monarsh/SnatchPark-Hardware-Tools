import 'package:flutter_test/flutter_test.dart';

import 'package:flasher/main.dart';

void main() {
  testWidgets('app starts and shows the title', (tester) async {
    await tester.pumpWidget(const App());
    expect(find.textContaining(appTitle), findsOneWidget);
  });
}
