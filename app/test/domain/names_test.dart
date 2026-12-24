import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/names.dart';

void main() {
  test('TSK-006, TSK-005: a name is found again whatever its case, but accents count', () {
    const names = {'1': 'urgent', '2': 'École', '3': 'Garden'};
    expect(
      [
        for (final name in ['Urgent', 'école', 'ÉCOLE', 'GARDEN']) idOfName(names, name),
      ],
      ['1', '2', '2', '3'],
    );
    expect(
      [
        for (final name in ['Ecole', 'urgen', 'garden ']) idOfName(names, name),
      ],
      [null, null, null],
    );
  });

  test('TSK-006: a name in use is refused, except for the row that bears it', () {
    const names = {'1': 'urgent', '2': 'home'};
    expect(isNameTaken(names, 'URGENT', by: '2'), isTrue);
    expect(isNameTaken(names, 'URGENT'), isTrue);
    expect(isNameTaken(names, 'Urgent', by: '1'), isFalse);
    expect(isNameTaken(names, 'work', by: '1'), isFalse);
  });
}
