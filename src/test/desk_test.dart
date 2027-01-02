import 'dart:io';
import 'package:flutter/widgets.dart' show EditableText;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tea_desk/main.dart' as app;
import 'package:tea_desk/services.dart';

void main() {
  testWidgets('Start und Klondialog', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final opened = <Uri>[];
    await tester.pumpWidget(app.TeaDesk(
        prefs: prefs,
        launchExternal: (uri) async {
          opened.add(uri);
          return true;
        }));
    await tester.pumpAndSettle();
    expect(find.text('Open folder'), findsOneWidget);
    await tester.tap(find.byTooltip('TeaDesk on GitHub'));
    await tester.pumpAndSettle();
    expect(find.text('https://github.com/AndreasReitberger/TeaDesk'),
        findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Open external link'), findsNothing);
    expect(opened, isEmpty);
    await tester.tap(find.byTooltip('TeaDesk on GitHub'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    await tester.tap(find.text('Open external link').last);
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('https://github.com/AndreasReitberger/TeaDesk')]);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.text('Deutsch')));
    await tester.pumpAndSettle();
    expect(prefs.getString('language'), 'de');
    await tester.pumpAndSettle();
    expect(find.text('TeaDesk'), findsOneWidget);
    expect(find.text('Ordner öffnen'), findsOneWidget);
    await tester.tap(find.text('Von Gitea klonen'));
    await tester.pumpAndSettle();
    expect(find.text('Repositories laden'), findsOneWidget);
  });
  testWidgets('Restore German and switch back to English', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'de'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(app.TeaDesk(prefs: prefs));
    await tester.pumpAndSettle();
    expect(find.text('Ordner öffnen'), findsOneWidget);
    await tester.tap(find.text('Deutsch'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.text('English')));
    await tester.pumpAndSettle();
    expect(prefs.getString('language'), 'en');
    await tester.tap(find.text('Clone from Gitea'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load repositories'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a Gitea token.'), findsOneWidget);
    expect(
        find.byTooltip(
            'Select trusted server certificate (PEM) for repository list'),
        findsOneWidget);
    final fields = find.byType(EditableText);
    await tester.enterText(fields.at(0), 'http://192.0.2.10:3300');
    await tester.enterText(fields.at(1), 'test-token');
    await tester.tap(find.text('Load repositories'));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('Use https:// instead of http://'), findsOneWidget);
  });
  test('HTTPS accepts IPv4 and IPv6 with explicit ports', () {
    for (final host in ['192.0.2.10', '[2001:db8::1]']) {
      final base = 'https://$host:3300';
      expect(serverUri('$base/').toString(), base);
    }
  });
  test('HTTPS und Unterpfade', () {
    expect(serverUri('https://example.org/git/').path, '/git');
    for (final s in [
      'http://example.org',
      'http://192.0.2.10:3300',
      'https://user:pw@example.org',
      'https://example.org?t=1'
    ]) {
      expect(() => serverUri(s), throwsFormatException);
    }
  });
  test('Git-Index und Arbeitskopie', () async {
    final dir = await Directory.systemTemp.createTemp('teadesk');
    addTearDown(() => dir.delete(recursive: true));
    Future<String> g(List<String> args) => git(dir.path, args);
    await g(['init', '-b', 'main']);
    await g(['config', 'user.name', 'Local Test']);
    await g(['config', 'user.email', 'test@example.invalid']);
    const path = 'Ä [1].txt';
    final file = File(dir.path + '/' + path);
    await file.writeAsString('eins\n');
    Future<Change> status() async => Change.parse(await g(
            ['status', '--porcelain=v1', '--no-renames', '-z', '-uall']))
        .single;
    expect((await status()).path, path);
    expect(await preview(dir.path, await status(), false), '+eins');
    await g(['add', '--', path]);
    expect((await status()).staged, isTrue);
    await g(['rm', '--cached', '--', path]);
    expect(await file.exists(), isTrue);
    await g(['add', '--', path]);
    await g(['-c', 'commit.gpgsign=false', 'commit', '-m', 'Initial']);
    await file.writeAsString('zwei\n');
    await g(['add', '--', path]);
    await file.writeAsString('drei\n');
    final c = await status();
    expect(c.code, 'MM');
    expect(await preview(dir.path, c, true), contains('+zwei'));
    expect(await preview(dir.path, c, false), contains('+drei'));
    await g(['restore', '--staged', '--', path]);
    await g(['switch', '-c', 'feature']);
    await g(['switch', '--', 'main']);
    expect((await g(['branch', '--show-current'])).trim(), 'main');
  });
}
