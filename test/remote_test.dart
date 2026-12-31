import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:gitea_desktop/services.dart';

void main() {
  test('Klonen, Push, Fetch und Fast-Forward über lokales Bare-Repository',
      () async {
    final dir = await Directory.systemTemp.createTemp('tea-remote');
    addTearDown(() => dir.delete(recursive: true));
    final origin = dir.path + '/origin.git';
    await git(dir.path, ['init', '--bare', '-b', 'main', origin]);
    for (final name in ['a', 'b']) {
      await git(dir.path, ['clone', '--', origin, dir.path + '/' + name]);
    }
    final a = dir.path + '/a', b = dir.path + '/b';
    await File('$a/sample.txt').writeAsString('Gitea Desktop');
    await git(a, ['add', '--', 'sample.txt']);
    await git(a, [
      '-c',
      'user.name=Local',
      '-c',
      'user.email=test@example.invalid',
      '-c',
      'commit.gpgsign=false',
      'commit',
      '-m',
      'Initial'
    ]);
    await git(a, ['push']);
    await git(b, ['fetch']);
    await git(b, ['pull', '--ff-only']);
    expect(await File('$b/sample.txt').readAsString(), 'Gitea Desktop');
  });
}
