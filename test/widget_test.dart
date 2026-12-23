
import 'package:flutter_test/flutter_test.dart';
import 'package:new_radarmadura/main.dart';

void main() {
  testWidgets('Aplikasi RADAR MADURA MART tampil', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const RadarMaduraApp());

    expect(find.text('RADAR MADURA'), findsOneWidget);
    expect(find.text('Mulai dari\nperan kamu.'), findsOneWidget);
    expect(find.text('Saya Pembeli'), findsOneWidget);
    expect(find.text('Saya Pemilik Warung'), findsOneWidget);
  });
}
