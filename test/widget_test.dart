import 'package:flutter_test/flutter_test.dart';
import 'package:wifiscope3d/main.dart';

void main() {
  test('rssi color + model', () {
    final room = RoomModel()..preset('Living');
    expect(room.field(0.18, 0.22, 1.2, -30), greaterThan(-50));
    expect(room.field(0.95, 0.95, 1.2, -30), lessThan(-55));
    room.samples.add(Sample(0.9, 0.9, -45));
    expect(room.field(0.9, 0.9, 1.2, -30), greaterThan(-70));
  });
  testWidgets('app renders', (t) async {
    await t.pumpWidget(const WiFiScopeApp());
    expect(find.text('WiFiScope 3D'), findsOneWidget);
  });
}
