// appDirFor: the program folder, as app_dir() in the PySide6 Flasher.
import 'package:snatchpark_core/flasher_io.dart';
import 'package:test/test.dart';

void main() {
  test('macOS .app: folder that holds the .app', () {
    expect(
      appDirFor(
        '/Users/a/Flasher/flasher.app/Contents/MacOS/flasher',
        macOS: true,
      ),
      '/Users/a/Flasher',
    );
  });
  test('macOS without .app: folder of the executable', () {
    expect(appDirFor('/Users/a/bin/flasher', macOS: true), '/Users/a/bin');
  });
  test('Linux: folder of the executable', () {
    expect(
      appDirFor('/home/a/x.app/Contents/MacOS/flasher', macOS: false),
      '/home/a/x.app/Contents/MacOS',
    );
  });
}
