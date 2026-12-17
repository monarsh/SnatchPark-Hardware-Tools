import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

void main() {
  test('quoted cell with a comma (GUI csv.reader)', () {
    final l = parsePoleCsv('Pole ID,Begate Domain\r\n5,"a,b"\r\n');
    expect(l.poles.single['Begate Domain'], 'a,b');
  });
  test('quoted cell with "" and spaces', () {
    expect(splitCsvLine(' "x""y" ,z'), ['x"y', 'z']);
  });
  test('unknown column warning and no-ID row skipped', () {
    final l = parsePoleCsv('Pole ID,Note\n,1\n7,2\n');
    expect(l.warnings.single.message, contains('Note'));
    expect(l.skipped.single.line, 2);
    expect(l.poles.single.id, '7');
  });
  test('value checks', () {
    expect(checkValue('IP Address', '1.2.3.4'), isNull);
    expect(checkValue('IP Address', '1.2.3.256'), isNotNull);
    expect(checkValue('Gated Log TCP Port', '65535'), isNull);
    expect(checkValue('Gated Log TCP Port', '65536'), isNotNull);
    expect(checkValue('UDP Port Type', 'b'), isNull);
    expect(checkValue('System', 'x'), 'not one of: anpr gated');
    expect(checkValue('Mainboard ID', '12a'), 'not a number');
  });
  test('CSV write and read give the same poles', () {
    final p = Pole.defaults()..values['Mainboard ID'] = '9';
    p.values['Begate Domain'] = 'a,"b"';
    final back = parsePoleCsv(poleCsv([p])).poles.single;
    expect(back.values, p.values);
  });
  test('duplicate IDs', () {
    final l = parsePoleCsv('1\n2\n1\n');
    expect(duplicateIds(l.poles), {'1'});
  });
}
