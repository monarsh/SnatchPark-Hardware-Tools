/// Sign in to the SnatchPark OTA server with a user account (no API keys since server
/// v2.0.0-rc.11). See FLASHER_API.md and CONFIGS_API.md section 1 in
/// monarsh/Mainboard-OTA-Firmware.
///
///   POST `<root>/api/auth/login` (header `X-SP-Request: 1`, JSON email and password; server
///     v3.0.0-rc.1: the programs sign in with the email, never with the user name)
///     -> token in the `Set-Cookie: sp_session=<token>` header
///   The apps save the token, so the session stays after a restart; it ends only with Sign Out
///   or a 401 answer (user 2026-12-18).
///   every call: `Authorization: Bearer <token>`; on 401 the session is signed out: the person
///   clicks Sign In again (user 2026-12-18: "logout if session gets 401"). Never an automatic
///   sign-in: with one session per user (server v2.0.0-rc.12) it would end the other session.
///   POST `<root>/api/auth/logout` at the end
///
/// Pure Dart: the app gives the HTTP transport.
library;

import 'dart:convert';

import 'flasher/firmware_download.dart';

/// One HTTP request. Throw an exception with a message if the server cannot be reached.
abstract class ApiTransport {
  Future<HttpAnswer> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    List<int>? body,
  ]);
}

/// The server root (`https://fware.snatchpark.com/mbfirmware`) of a saved URL: empty gives
/// the default, the old path /firmware gives /mbfirmware, an API path at the end is removed.
String serverRoot(String url) => serverBase(
  url
      .trim()
      .replaceFirst(RegExp(r'/+$'), '')
      .replaceFirst(RegExp(r'/api(/configs-api|/flasher)?$'), ''),
);

/// Sign-in failed. [status] is the HTTP status (null: no answer or no token).
class SignInError implements Exception {
  SignInError(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// Text for the server error "Password change required" (403).
const passwordChangeText =
    'the user must set a new password first: sign in once in a browser on the OTA portal '
    'and set a new password';

/// Text for the server error 401 "Signed in elsewhere".
const signedInElsewhereText =
    'this user signed in on another copy of this program, so this session ended. '
    'Use one OTA portal user for each PC or phone that runs this program';

/// True for the 401 answer "Signed in elsewhere" (do not sign in again).
bool isSignedInElsewhere(int status, String error) =>
    status == 401 && error.toLowerCase().contains('signed in elsewhere');

/// The `error` text of a JSON error answer ('' if none).
String errorText(HttpAnswer a) => _error(a);

String _error(HttpAnswer a) {
  try {
    final j = jsonDecode(utf8.decode(a.body, allowMalformed: true));
    if (j is Map && j['error'] != null) return '${j['error']}';
  } catch (_) {}
  return '';
}

/// True for a text that looks like an email (an old saved user name is not one).
bool looksLikeEmail(String s) =>
    RegExp(r'^[^@\s]+@[^@\s]+$').hasMatch(s.trim());

/// Text for a 401 answer: the session is signed out.
const signedOutText = 'signed out: the session ended. Click Sign In';

/// A session of a user account. [signIn] first (the Sign In button); then use it as the
/// transport of the API calls: it adds the token. A call without a session throws
/// [SignInError]. A 401 answer signs the session out and calls [onSignedOut].
class ServerSession implements ApiTransport, HttpTransport {
  ServerSession(
    this.http, {
    required String root,
    required this.user,
    required this.password,
    this.userAgent = 'SnatchPark-Hardware-Tools',
    this.app = '',
    this.displayName = '',
    String? token,
  }) : root = serverRoot(root),
       _token = (token == null || token.isEmpty) ? null : token;

  final ApiTransport http;
  final String root;

  /// The email of the account (the sign-in name, server v3.0.0-rc.1).
  final String user;

  /// `user.display_name` of the sign-in answer (server v3.0.0-rc.1), shown as the signed-in
  /// name. A saved session gives it back at the start.
  String displayName;

  /// The name to show: the display name, else the email.
  String get name =>
      displayName.trim().isNotEmpty ? displayName.trim() : user.trim();
  final String password;
  final String userAgent;

  /// The server app of the session (server v2.0.0-rc.13): `flasher` or `configs`. One session
  /// per user and app: a sign-in ends only the other session of the same app. '' = web page.
  final String app;
  String? _token;

  /// Called when a 401 answer signs the session out, with the reason.
  void Function(String reason)? onSignedOut;

  bool get signedIn => _token != null;

  /// The session token, to keep the session after a program restart (user 2026-12-18: "The
  /// session stays open until you click Sign Out or any 401 from the server. Closing the
  /// program not sign out"). null when signed out.
  String? get token => _token;

  /// A 401 answer with this `error` text (also from a call outside [send], for example a
  /// streamed download): the session is signed out. No automatic sign-in.
  void signedOutBy(String error) {
    if (_token == null) return;
    _token = null;
    onSignedOut?.call(
      isSignedInElsewhere(401, error)
          ? signedInElsewhereText
          : 'the session ended',
    );
  }

  /// POST /api/auth/login. Throws [SignInError].
  Future<void> signIn() async {
    _token = null;
    if (user.trim().isEmpty || password.isEmpty) {
      throw SignInError('no email or password');
    }
    final a = await http.send(
      'POST',
      Uri.parse('$root/api/auth/login'),
      {
        'Content-Type': 'application/json',
        'X-SP-Request': '1',
        'Accept': 'application/json',
        'User-Agent': userAgent,
      },
      utf8.encode(
        jsonEncode({
          'email': user.trim(),
          'password': password,
          if (app.isNotEmpty) 'app': app,
        }),
      ),
    );
    final detail = _error(a);
    if (a.status != 200) {
      final msg = switch (a.status) {
        400 when detail.toLowerCase().contains('email') =>
          'sign in with the email of the OTA portal user, not the user name',
        401 =>
          'email or password is wrong, or the user is not active. '
              'The OTA portal user needs an email (Users page)',
        403 when detail.toLowerCase().contains('password change') =>
          passwordChangeText,
        429 => 'too many failed sign-ins. Wait 15 minutes',
        _ => 'server error',
      };
      throw SignInError(
        'Sign-in failed: HTTP ${a.status}: $msg'
        '${detail.isNotEmpty && a.status != 403 ? ' ($detail)' : ''}',
        a.status,
      );
    }
    try {
      final j = jsonDecode(utf8.decode(a.body, allowMalformed: true));
      if (j is Map && j['user'] is Map) {
        if (j['user']['must_change_password'] == true) {
          throw SignInError('Sign-in failed: $passwordChangeText', 403);
        }
        final n = j['user']['display_name'] ?? j['user']['username'];
        if (n is String && n.trim().isNotEmpty) displayName = n.trim();
      }
    } on FormatException {
      // The token is in the cookie. The body is not needed.
    }
    final m = RegExp(r'(?:^|[;,\s])sp_session=([^;,\s]+)')
        .firstMatch(a.headers['set-cookie'] ?? '');
    if (m == null) {
      throw SignInError('Sign-in failed: the server sent no session token');
    }
    _token = m.group(1);
  }

  Future<HttpAnswer> _send(
    String method,
    Uri url,
    Map<String, String> headers,
    List<int>? body,
  ) => http.send(method, url, {
    ...headers,
    'Authorization': 'Bearer $_token',
  }, body);

  @override
  Future<HttpAnswer> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    List<int>? body,
  ]) async {
    if (_token == null) throw SignInError('Not signed in. Click Sign In.');
    final a = await _send(method, url, headers, body);
    if (a.status == 401) signedOutBy(_error(a));
    return a;
  }

  @override
  Future<HttpAnswer> get(Uri url, Map<String, String> headers) =>
      send('GET', url, headers);

  /// POST /api/auth/logout. Errors are ignored.
  Future<void> signOut() async {
    if (_token == null) return;
    try {
      await _send('POST', Uri.parse('$root/api/auth/logout'), {
        'User-Agent': userAgent,
      }, null);
    } catch (_) {}
    _token = null;
  }
}
