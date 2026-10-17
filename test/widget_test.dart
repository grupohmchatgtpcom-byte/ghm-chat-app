import 'package:flutter_test/flutter_test.dart';

import 'package:chat_ghm/main.dart';

void main() {
  testWidgets('la app arranca con el nombre de la PWA', (tester) async {
    await tester.pumpWidget(const ChatGhmApp());

    expect(find.text('GHM Chat'), findsOneWidget);
  });
}
