import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:public_file_saver/public_file_saver.dart';
import 'package:public_file_saver/public_file_saver_method_channel.dart';
import 'package:public_file_saver/public_file_saver_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final platform = MethodChannelPublicFileSaver();
  final original = PublicFileSaverPlatform.instance;
  final calls = <MethodCall>[];
  final bytes = Uint8List.fromList([1, 2, 3]);

  setUp(() {
    calls.clear();
    PublicFileSaverPlatform.instance = platform;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platform.methodChannel, (call) async {
      calls.add(call);
      return {'fileName': 'a.txt', 'path': '/downloads/a.txt'};
    });
  });
  tearDown(() {
    PublicFileSaverPlatform.instance = original;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platform.methodChannel, null);
  });

  test('public save uses unified native channel for direct writes', () async {
    final result = await PublicFileSaver().save(
      bytes: bytes,
      fileName: 'a.txt',
      subDir: 'MyApp',
    );
    expect(result!.path, '/downloads/a.txt');
    expect(calls.single.method, 'save');
    expect(calls.single.arguments, {
      'bytes': bytes,
      'fileName': 'a.txt',
      'mimeType': 'text/plain',
      'subDir': 'MyApp',
      'useDialog': false,
      'fileSuffixChoices': null,
    });
  });

  test('dialog uses same native channel with mode and suffixes', () async {
    await PublicFileSaver().save(
        bytes: bytes,
        fileName: 'a.txt',
        useDialog: true,
        fileSuffixChoices: ['.txt']);
    expect(calls.single.method, 'save');
    expect(calls.single.arguments['useDialog'], isTrue);
    expect(calls.single.arguments['fileSuffixChoices'], ['.txt']);
  });

  test('deferred URL data also reaches unified native channel', () async {
    await platform.saveBytesWithDialogDeferred(
      data: Future.value(PublicFileSaveData(
          bytes: bytes,
          fileName: 'a.txt',
          mimeType: 'text/plain',
          fileSuffixChoices: ['.txt'])),
      suggestedFileName: 'a.txt',
    );
    expect(calls.single.method, 'save');
    expect(calls.single.arguments['useDialog'], isTrue);
    expect(calls.single.arguments['fileSuffixChoices'], ['.txt']);
  });

  test('legacy public methods use unified native dispatch', () async {
    // ignore: deprecated_member_use_from_same_package
    await PublicFileSaver().saveBytes(bytes: bytes, fileName: 'a.txt');
    expect(calls.single.method, 'save');
    expect(calls.single.arguments['mimeType'], 'application/octet-stream');
  });

  test('legacy platform channel methods remain available', () async {
    await platform.saveBytes(bytes: bytes, fileName: 'a.txt');
    await platform.saveBytesWithDialog(bytes: bytes, fileName: 'a.txt');
    expect(
        calls.map((call) => call.method), ['saveBytes', 'saveBytesWithDialog']);
  });

  test('native cancellation and errors propagate unchanged', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        platform.methodChannel, (_) async => null);
    expect(await platform.save(bytes: bytes, fileName: 'a.txt'), isNull);
    messenger.setMockMethodCallHandler(platform.methodChannel, (_) async {
      throw PlatformException(code: 'SAVE_FAILED', message: 'write failed');
    });
    await expectLater(
        platform.save(bytes: bytes, fileName: 'a.txt'),
        throwsA(isA<PlatformException>()
            .having((e) => e.code, 'code', 'SAVE_FAILED')));
  });
}
