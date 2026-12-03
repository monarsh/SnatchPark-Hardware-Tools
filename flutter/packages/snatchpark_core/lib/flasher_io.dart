/// dart:io parts for the flasher download: HTTP with HttpClient and a folder on disk.
/// Not for the web. Import with `package:snatchpark_core/flasher_io.dart`.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'src/flasher/firmware_download.dart';

class IoHttpTransport implements HttpTransport {
  IoHttpTransport({this.timeout = const Duration(seconds: 120)});
  final Duration timeout;

  @override
  Future<HttpAnswer> get(Uri url, Map<String, String> headers) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(url).timeout(timeout);
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(timeout);
      final body = await res
          .fold<BytesBuilder>(BytesBuilder(copy: false), (b, d) => b..add(d))
          .timeout(timeout);
      final h = <String, String>{};
      res.headers.forEach((k, v) => h[k.toLowerCase()] = v.join(','));
      return HttpAnswer(res.statusCode, h, body.takeBytes());
    } on TimeoutException {
      throw DownloadError('the server did not answer in time');
    } on SocketException catch (e) {
      throw DownloadError(
        'cannot connect to ${url.authority}: ${e.osError?.message ?? e.message}',
      );
    } on HandshakeException catch (e) {
      throw DownloadError('cannot connect to ${url.authority}: ${e.message}');
    } on HttpException catch (e) {
      throw DownloadError('cannot connect to ${url.authority}: ${e.message}');
    } finally {
      client.close(force: true);
    }
  }
}

/// A folder on disk. The folder is made when the first file is written.
class DirectoryStore implements FileStore {
  DirectoryStore(this.path);
  final String path;

  File _file(String name) => File('$path${Platform.pathSeparator}$name');

  @override
  Future<Uint8List?> read(String name) async {
    final f = _file(name);
    try {
      return await f.exists() ? await f.readAsBytes() : null;
    } on FileSystemException catch (e) {
      throw FileStoreError('${e.message}: ${e.path}');
    }
  }

  @override
  Future<void> write(String name, List<int> bytes) async {
    try {
      await Directory(path).create(recursive: true);
      final tmp = _file('$name.part');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(_file(name).path);
    } on FileSystemException catch (e) {
      throw FileStoreError('${e.message}: ${e.path}');
    }
  }
}
