import 'package:flutter_test/flutter_test.dart';
import 'package:digardog/core/format/money.dart';

void main() {
  test('money uses space and somoni suffix', () {
    expect(formatMoney(12500), '12 500 с.');
    expect(minPrice({'price': 10, 'variants': []}).price, 10);
  });
}
