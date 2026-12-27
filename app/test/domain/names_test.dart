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

  test('TSK-005, TSK-006: what is wrong with a name is told, and a good one passes', () {
    const names = {'1': 'urgent'};
    NameProblem? of(String name, {bool isTag = true, String? by}) => nameProblem(names, name, isTag: isTag, by: by);
    expect(
      [of('  '), of(' Urgent '), of('a b'), of('a b', isTag: false)],
      [NameProblem.empty, NameProblem.taken, NameProblem.notOneWord, null],
    );
    expect(
      [of('x' * 40), of('x' * 41), of('x' * 80, isTag: false), of('x' * 81, isTag: false)],
      [null, NameProblem.tooLong, null, NameProblem.tooLong],
    );
    expect(of('Urgent', by: '1'), isNull);
  });

  test('CAP-003: a name fits when the database takes it, counted as it counts', () {
    bool tag(String name) => nameFits(name, isTag: true);
    bool project(String name) => nameFits(name, isTag: false);
    expect([tag(''), tag(' '), tag('x' * 40), tag('x' * 41), tag('\u{1F600}' * 40)], [false, false, true, false, true]);
    expect([project(' ${'x' * 80} '), project('x' * 81)], [true, false]);
  });
}
