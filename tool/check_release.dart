import 'dart:io';

String read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  final version = RegExp(r'^version: (\S+)', multiLine: true)
      .firstMatch(read('pubspec.yaml'))!
      .group(1)!;
  final readme = read('README.md');
  final changelog = read('CHANGELOG.md');
  final tag = Platform.environment['GITHUB_REF'];

  if (!readme.contains('fluquery: ^$version') ||
      !changelog.contains('## [$version]') ||
      (tag != null &&
          tag.startsWith('refs/tags/') &&
          tag != 'refs/tags/v$version' &&
          tag != 'refs/tags/$version')) {
    throw StateError(
        'Check the manifest, README, changelog and release tag for $version.');
  }

  // Every Dart block in the README must come from the tested quick start.
  String normalize(String code) =>
      code.trim().split('\n').map((line) => line.trimLeft()).join('\n');

  final source = normalize(read('example/lib/quick_start.dart'));
  final snippets = RegExp(r'```dart\n([\s\S]*?)\n```').allMatches(readme);
  if (snippets.isEmpty ||
      snippets.any((match) => !source.contains(normalize(match.group(1)!)))) {
    throw StateError(
        'Sync the README examples with example/lib/quick_start.dart.');
  }
  stdout.writeln(
      'Verified FluQuery $version and ${snippets.length} Dart snippets.');
}
