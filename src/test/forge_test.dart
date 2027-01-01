import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:tea_desk/workspace.dart';
import 'package:tea_desk/services.dart';

class Headers extends Fake implements HttpHeaders {
  final fields = <String, Object>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      fields[name] = value;
  @override
  set contentType(ContentType? value) {}
}

class Reply extends Stream<List<int>> implements HttpClientResponse {
  @override
  final int statusCode;
  Reply(this.statusCode);
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream<List<int>>.value(utf8.encode('{"number":12}')).listen(onData,
          onDone: onDone, onError: onError, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Request extends Fake implements HttpClientRequest {
  @override
  final Headers headers = Headers();
  @override
  bool followRedirects = true;
  final data = <int>[];
  int status = 201;
  @override
  void add(List<int> bytes) => data.addAll(bytes);
  @override
  Future<HttpClientResponse> close() async => Reply(status);
}

class Client extends Fake implements HttpClient {
  final request = Request();
  Uri? url;
  String? method;
  @override
  set connectionTimeout(Duration? d) {}
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    this.url = url;
    this.method = method;
    return request;
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('Use an HTTPS subpath and send the token only in headers', () async {
    final client = Client();
    await HttpOverrides.runZoned(() async {
      final web = Uri.parse('https://git.example.test/team/git/a/b');
      final api = Forge(Forge.server(web), 'test-only');
      final data = {'title': 'Ä', 'head': 'topic', 'base': 'main'};
      expect(
          (await api.request(api.endpoint(web) + '/pulls',
              data: data))['number'],
          12);
      expect(client.url.toString(),
          'https://git.example.test/team/git/api/v1/repos/a/b/pulls');
      expect(client.method, 'POST');
      expect(client.request.headers.fields['Authorization'], 'token test-only');
      expect(client.request.followRedirects, isFalse);
      expect(jsonDecode(utf8.decode(client.request.data)), data);
      client.request.status = 302;
      await expectLater(
          api.request('repos/a/b/issues'), throwsA(isA<GiteaHttpError>()));
    }, createHttpClient: (_) => client);
  });
}
