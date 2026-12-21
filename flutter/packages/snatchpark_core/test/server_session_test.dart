// Sign-in with a user account (FLASHER_API.md / CONFIGS_API.md section 1, server v2.0.0-rc.11).
import 'dart:convert';
import 'dart:typed_data';

import 'package:snatchpark_core/snatchpark_core.dart';
import 'package:test/test.dart';

/// Fake server: login gives a new token each time. [expired] tokens get 401.
class FakeAuthServer implements ApiTransport {
  final calls = <(String, String, Map<String, String>, Object?)>[];
  final expired = <String>{};
  int logins = 0;
  HttpAnswer? loginAnswer;

  @override
  Future<HttpAnswer> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    List<int>? body,
  ]) async {
    calls.add((
      method,
      url.path,
      headers,
      body == null ? null : jsonDecode(utf8.decode(body)),
    ));
    if (url.path.endsWith('/api/auth/login')) {
      if (loginAnswer != null) return loginAnswer!;
      logins++;
      return HttpAnswer(
        200,
        {'set-cookie': 'sp_session=tok$logins; Path=/; HttpOnly; Secure'},
        Uint8List.fromList(
          utf8.encode(
            '{"user": {"username": "u", "display_name": "Bench PC 1"}, '
            '"idle_minutes": 30}',
          ),
        ),
      );
    }
    final auth = headers['Authorization'] ?? '';
    if (!auth.startsWith('Bearer tok') || expired.contains(auth.substring(7))) {
      return jsonAnswer(401, {'error': 'Not signed in'});
    }
    return jsonAnswer(200, [
      {'mb_id': '11', 'system': 'baylock'},
    ]);
  }
}

void main() {
  test('serverRoot: default, old path, API path at the end', () {
    expect(serverRoot(''), defaultFirmwareUrl);
    expect(
      serverRoot('https://fware.snatchpark.com/firmware'),
      defaultFirmwareUrl,
    );
    expect(
      serverRoot('$defaultFirmwareUrl/api/configs-api/'),
      defaultFirmwareUrl,
    );
    expect(serverRoot('http://127.0.0.1:8080/'), 'http://127.0.0.1:8080');
    expect(
      configsBase('http://127.0.0.1:8080'),
      'http://127.0.0.1:8080/api/configs-api',
    );
  });

  test('sign in, send the Bearer token, sign out', () async {
    final s = FakeAuthServer();
    final session = ServerSession(s, root: '', user: ' u ', password: 'p');
    await session.signIn();
    final a = await session.get(Uri.parse('$defaultFirmwareUrl/api/x'), {});
    expect(a.status, 200);
    expect(s.calls[0].$1, 'POST');
    expect(s.calls[0].$2, '/mbfirmware/api/auth/login');
    expect(s.calls[0].$3['X-SP-Request'], '1');
    expect(s.calls[0].$4, {'email': 'u', 'password': 'p'});
    expect(s.calls[1].$3['Authorization'], 'Bearer tok1');
    expect(session.displayName, 'Bench PC 1'); // server v3.0.0-rc.1
    expect(session.name, 'Bench PC 1');
    await session.signOut();
    expect(s.calls.last.$1, 'POST');
    expect(s.calls.last.$2, '/mbfirmware/api/auth/logout');
    expect(s.calls.last.$3['Authorization'], 'Bearer tok1');
    expect(session.signedIn, isFalse);
  });

  test('sign in with the server app (one session per user and app)', () async {
    final s = FakeAuthServer();
    final session = ServerSession(
      s,
      root: '',
      user: 'u',
      password: 'p',
      app: 'configs',
    );
    await session.signIn();
    expect(s.calls[0].$4, {'email': 'u', 'password': 'p', 'app': 'configs'});
  });

  test(
    'email sign-in: 400 for a user name, name falls back to the email',
    () async {
      final s = FakeAuthServer()
        ..loginAnswer = jsonAnswer(400, {
          'error': 'The flasher and the config generator sign in with email, not user name',
        });
      final session = ServerSession(
        s,
        root: '',
        user: 'flasher1',
        password: 'p',
      );
      await expectLater(
        session.signIn(),
        throwsA(
          isA<SignInError>().having(
            (e) => e.message,
            'message',
            contains('sign in with the email of the OTA portal user'),
          ),
        ),
      );
      final saved = ServerSession(
        s,
        root: '',
        user: 'a@b.com',
        password: '',
        token: 't',
      );
      expect(saved.name, 'a@b.com');
      expect(looksLikeEmail(' a@b.com '), isTrue);
      expect(looksLikeEmail('flasher1'), isFalse);
    },
  );

  test(
    '401: signed out, no new sign-in, a call without a session throws',
    () async {
      final s = FakeAuthServer();
      final session = ServerSession(s, root: '', user: 'u', password: 'p');
      final reasons = <String>[];
      session.onSignedOut = reasons.add;
      expect(
        () => session.get(Uri.parse('$defaultFirmwareUrl/x'), {}),
        throwsA(isA<SignInError>()), // not signed in yet
      );
      await session.signIn();
      s.expired.add('tok1');
      final a = await session.send(
        'GET',
        Uri.parse('$defaultFirmwareUrl/x'),
        {},
      );
      expect(a.status, 401);
      expect(session.signedIn, isFalse);
      expect(reasons, ['the session ended']);
      expect(s.logins, 1); // no automatic sign-in
      await expectLater(
        session.get(Uri.parse('$defaultFirmwareUrl/x'), {}),
        throwsA(isA<SignInError>()),
      );
      await session.signIn(); // the Sign In button
      expect(
        (await session.get(Uri.parse('$defaultFirmwareUrl/x'), {})).status,
        200,
      );
    },
  );

  test('401 Signed in elsewhere: signed out, clear messages', () async {
    final s = FakeAuthServer();
    final x = ServerSession(_Elsewhere(s), root: '', user: 'u', password: 'p');
    final reasons = <String>[];
    x.onSignedOut = reasons.add;
    await x.signIn();
    await expectLater(
      listFirmwares(x),
      throwsA(
        isA<DownloadError>().having(
          (e) => e.message,
          'message',
          'HTTP 401: $signedInElsewhereText',
        ),
      ),
    );
    expect(reasons, [signedInElsewhereText]);
    await x.signIn();
    await expectLater(
      ConfigsApi(x).fetch(),
      throwsA(
        isA<ConfigsApiError>().having(
          (e) => e.message,
          'message',
          contains('signed in on another copy'),
        ),
      ),
    );
    expect(s.logins, 2); // only the two Sign In clicks
  });

  test('sign-in errors', () async {
    Future<SignInError> err(HttpAnswer login, {String password = 'p'}) async {
      final s = FakeAuthServer()..loginAnswer = login;
      try {
        await ServerSession(
          s,
          root: '',
          user: 'u',
          password: password,
        ).signIn();
      } on SignInError catch (e) {
        return e;
      }
      throw StateError('no error');
    }

    expect(
      (await err(jsonAnswer(401, {'error': 'Invalid credentials'}))).message,
      contains('email or password is wrong'),
    );
    expect(
      (await err(jsonAnswer(403, {'error': 'Password change required'})))
          .message,
      contains('set a new password'),
    );
    expect(
      (await err(jsonAnswer(429, {'error': 'Too many'}))).message,
      contains('Wait 15 minutes'),
    );
    expect(
      (await err(
        jsonAnswer(200, {
          'user': {'must_change_password': true},
        }),
      )).message,
      contains('set a new password'),
    );
    expect(
      (await err(jsonAnswer(200, {'user': {}}))).message,
      contains('no session token'),
    );
    expect(
      (await err(jsonAnswer(200, {}), password: '')).message,
      contains('no email or password'),
    );
  });

  test('Configs API with a session: Baylock path and fields', () async {
    final s = FakeAuthServer();
    final session = ServerSession(
      s,
      root: 'http://h/mbfirmware',
      user: 'u',
      password: 'p',
    );
    await session.signIn();
    final got = await ConfigsApi(
      session,
      base: session.root,
      schema: baylockSchema,
    ).fetch();
    expect(s.calls.last.$2, '/mbfirmware/api/configs-api/baylock');
    expect(got['11']!['system'], 'baylock');
    expect(got['11']!['baylock_log_tcp_port'], '5240'); // default
    expect(got['11']!.containsKey('begate_domain'), isFalse);
    expect(serverFieldsOf(baylockSchema).length, 16);
  });
}

/// Every call after the sign-in gets 401 "Signed in elsewhere".
class _Elsewhere implements ApiTransport {
  _Elsewhere(this.inner);
  final FakeAuthServer inner;

  @override
  Future<HttpAnswer> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    List<int>? body,
  ]) async {
    if (url.path.endsWith('/api/auth/login')) {
      return inner.send(method, url, headers, body);
    }
    return jsonAnswer(401, {'error': 'Signed in elsewhere'});
  }
}
