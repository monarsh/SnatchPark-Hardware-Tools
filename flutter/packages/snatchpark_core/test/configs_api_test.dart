import 'dart:convert';

import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

/// Fake server: records the requests, answers from a list.
class FakeApi implements ApiTransport {
  FakeApi(this.answers);
  final List<HttpAnswer> answers;
  final calls = <(String, String, Object?)>[];

  @override
  Future<HttpAnswer> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    List<int>? body,
  ]) async {
    calls.add((
      method,
      url.toString(),
      body == null ? null : jsonDecode(utf8.decode(body)),
    ));
    return answers.removeAt(0);
  }
}

Map<String, Object?> serverConfig(
  String id, {
  String ip = '0.0.0.0',
  String dhcp = '1',
}) => {
  for (final e in serverFields.entries) e.value: configDefaults[e.key],
  'mb_id': id,
  'ip_address': ip,
  'dhcp_enabled': dhcp,
  'firmware_domain': 'fware.snatchpark.com',
  'created_at': '2026-12-01T08:00:00Z',
  'updated_by': 'admin',
};

void main() {
  test('server config <-> table row', () {
    final p = poleFromServer(serverConfig('2006', ip: '10.1.1.5'));
    expect(p.id, '2006');
    expect(p['IP Address'], '10.1.1.5');
    expect(p['Begate Domain'], 'begate.snatchpark.com');
    expect(poleToServer(p)['mb_id'], '2006');
    expect(poleToServer(p).length, serverFields.length);
    // A missing field gets the default.
    expect(poleFromServer({'mb_id': '7'})['Gated Log TCP Port'], '5230');
  });

  test('fetch: list of configs', () async {
    final http = FakeApi([
      jsonAnswer(200, [serverConfig('2006'), serverConfig('2007')]),
    ]);
    final got = await ConfigsApi(http).fetch();
    expect(got.keys, ['2006', '2007']);
    expect(http.calls.single.$1, 'GET');
    expect(http.calls.single.$2, '$defaultFirmwareUrl/api/configs-api/gated');
  });

  test('errors: 401 with the server message', () async {
    final http = FakeApi([
      jsonAnswer(401, {'error': 'unknown key'}),
    ]);
    expect(
      () => ConfigsApi(http).fetch(),
      throwsA(
        isA<ConfigsApiError>()
            .having((e) => e.status, 'status', 401)
            .having((e) => e.message, 'message', contains('unknown key')),
      ),
    );
  });

  test('plan: add, change only the changed fields, rename, server only', () {
    final server = {
      for (final id in ['2006', '2007', '2008', '2009'])
        id: poleToServer(poleFromServer(serverConfig(id))),
    };
    final same = poleFromFields(server['2006']!);
    final edited = poleFromFields(server['2007']!)
      ..values['IP Address'] = '10.1.1.100'
      ..values['DHCP Enabled'] = '0'
      ..values['Firmware Domain'] =
          'FWARE.snatchpark.com'; // case only: no change
    final renamed = poleFromFields(server['2008']!)
      ..values['Mainboard ID'] = '2108';
    final added = Pole.defaults()..values['Mainboard ID'] = '2100';
    final table = [same, edited, renamed, added];
    final plan = planPush(table, server, {
      same: '2006',
      edited: '2007',
      renamed: '2008',
    });
    expect(plan.problems, isEmpty);
    expect(plan.items.map((i) => i.summary), [
      'Change 2007 (dhcp_enabled, ip_address)',
      'Change 2008 to 2108',
      'Add 2100',
    ]);
    expect(plan.items[0].fields, {
      'dhcp_enabled': '0',
      'ip_address': '10.1.1.100',
    });
    expect(plan.items[1].fields, {'mb_id': '2108'});
    expect(plan.items[2].fields.length, serverFields.length);
    expect(plan.serverOnly, ['2009']);
  });

  test('plan: a row from list.csv with an ID on the server is a change, not an add', () {
    final server = {'2006': poleToServer(poleFromServer(serverConfig('2006')))};
    final row = poleFromFields(server['2006']!)..values['Language'] = 'my';
    final plan = planPush([row], server, {});
    expect(plan.items.single.summary, 'Change 2006 (language)');
  });

  test('plan with a base: only the fields the user changed are sent', () {
    final server = {'2006': poleToServer(poleFromServer(serverConfig('2006')))};
    final row = poleFromFields(server['2006']!);
    final base = {row: poleToServer(row)};
    // Another user changes the IP on the server; this user changes the language.
    server['2006']!['ip_address'] = '10.9.9.9';
    row.values['Language'] = 'my';
    var plan = planPush([row], server, {row: '2006'}, gatedSchema, base);
    expect(plan.items.single.fields, {
      'language': 'my',
    }); // the IP stays 10.9.9.9
    // Without a base (old way): the old IP would go back too.
    plan = planPush([row], server, {row: '2006'});
    expect(
      plan.items.single.fields.keys,
      containsAll(['language', 'ip_address']),
    );
    // Both changed the same field: this user's value is sent.
    row.values['IP Address'] = '10.1.1.1';
    plan = planPush([row], server, {row: '2006'}, gatedSchema, base);
    expect(plan.items.single.fields, {
      'language': 'my',
      'ip_address': '10.1.1.1',
    });
    // No user change: nothing is sent, also when the server differs.
    final fresh = poleFromFields(
      poleToServer(poleFromServer(serverConfig('2006'))),
    );
    plan = planPush([fresh], server, {fresh: '2006'}, gatedSchema, {
      fresh: poleToServer(fresh),
    });
    expect(plan.items, isEmpty);
  });

  test('plan: bad values and duplicate IDs block the push', () {
    final a = Pole.defaults()..values['Mainboard ID'] = '2006';
    final b = Pole.defaults()..values['Mainboard ID'] = '2006';
    final c = Pole.defaults()
      ..values['Mainboard ID'] = '0123'
      ..values['IP Address'] = '1.2.3';
    final plan = planPush([a, b, c], {}, {});
    expect(plan.items, isEmpty);
    expect(plan.problems.join('\n'), contains('used more than one time'));
    expect(plan.problems.join('\n'), contains('no leading zero'));
    expect(plan.problems.join('\n'), contains('IP Address'));
  });

  test('plan: rows with problems are skipped, the other rows are sent', () {
    final good = Pole.defaults()..values['Mainboard ID'] = '2100';
    final bad = Pole.defaults()..values['Mainboard ID'] = '0123';
    final plan = planPush([good, bad], {}, {});
    expect(plan.items.single.summary, 'Add 2100');
    expect(plan.problems.single, contains('no leading zero'));
  });

  test('delete: DELETE on the ID, 404 is OK', () async {
    final http = FakeApi([
      jsonAnswer(200, {'deleted': '2100'}),
      jsonAnswer(404, {'error': 'Not found'}),
    ]);
    final api = ConfigsApi(http, base: 'http://x', schema: baylockSchema);
    await api.delete('2100');
    await api.delete('2101');
    expect(http.calls.first.$1, 'DELETE');
    expect(http.calls.first.$2, 'http://x/api/configs-api/baylock/2100');
  });

  test('push: POST for an add, PUT on the old ID for a change', () async {
    final http = FakeApi([
      jsonAnswer(201, serverConfig('2100')),
      jsonAnswer(200, serverConfig('2108')),
    ]);
    final api = ConfigsApi(
      http,
      base: 'http://127.0.0.1:8080/api/configs-api/',
    );
    await api.push(PushItem.add('2100', {'mb_id': '2100'}));
    final after = await api.push(
      PushItem.change('2008', '2108', {'mb_id': '2108'}),
    );
    expect(after['mb_id'], '2108');
    expect(http.calls[0].$1, 'POST');
    expect(http.calls[0].$2, 'http://127.0.0.1:8080/api/configs-api/gated');
    expect(http.calls[0].$3, {'mb_id': '2100'});
    expect(http.calls[1].$1, 'PUT');
    expect(
      http.calls[1].$2,
      'http://127.0.0.1:8080/api/configs-api/gated/2008',
    );
  });

  test('the server CSV header "Mainboard ID" is read as Pole ID', () {
    final list = parsePoleCsv('Mainboard ID,IP Address\r\n2006,10.0.0.1\r\n');
    expect(list.poles.single.id, '2006');
    expect(list.poles.single['IP Address'], '10.0.0.1');
    expect(list.warnings, isEmpty);
  });
}
