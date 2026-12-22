import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('coverage gate fails when a required target is missing', () async {
    final directory = await Directory.systemTemp.createTemp(
      'songbrief-coverage-gate-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final lcov = File('${directory.path}${Platform.pathSeparator}lcov.info');
    final report = File(
      '${directory.path}${Platform.pathSeparator}coverage_report.md',
    );
    await lcov.writeAsString('TN:\nend_of_record\n');

    // Use the Dart bundled with the Flutter SDK running this test, not PATH.
    final packageConfig = File('.dart_tool/package_config.json').absolute;
    final config =
        jsonDecode(await packageConfig.readAsString()) as Map<String, dynamic>;
    final flutter = (config['packages'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .singleWhere((package) => package['name'] == 'flutter');
    final flutterPackage = packageConfig.uri.resolve(
      flutter['rootUri'] as String,
    );
    final executable = Platform.isWindows ? 'dart.exe' : 'dart';
    final dart = Directory.fromUri(flutterPackage).uri
        .resolve('../../bin/cache/dart-sdk/bin/$executable');

    final result = await Process.run(File.fromUri(dart).path, [
      'tool/coverage_report.dart',
      lcov.path,
      report.path,
    ], workingDirectory: Directory.current.path);

    expect(result.exitCode, isNot(0));
    expect(result.stderr, contains('Coverage data is missing'));
    expect(report.existsSync(), isFalse);
  });
}
