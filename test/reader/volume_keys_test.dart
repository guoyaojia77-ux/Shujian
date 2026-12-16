import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shujian/contracts/reader_bridge.dart';
import 'package:shujian/reader/volume_keys.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const ch = MethodChannel('shujian/volume_keys');

  test('音量键开关：旧设置没有该字段时默认开，存取往返不丢', () {
    expect(ReaderStyle.fromJson(const {}).volumeKeys, isTrue);
    final off = const ReaderStyle().copyWith(volumeKeys: false);
    expect(ReaderStyle.fromJson(off.toJson()).volumeKeys, isFalse);
  });

  test('attach 让原生开始拦截，原生发来 turn 交给回调；detach 关掉', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ch, (c) async => calls.add(c));
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, null));

    final turns = <int>[];
    await VolumeKeys.attach(turns.add);
    expect(calls.single.method, 'setEnabled');
    expect(calls.single.arguments, isTrue);

    Future<void> nativeSends(int dir) => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(ch.name, ch.codec.encodeMethodCall(MethodCall('turn', dir)), (_) {});
    await nativeSends(1);
    await nativeSends(-1);
    expect(turns, [1, -1]);

    await VolumeKeys.detach();
    expect(calls.last.arguments, isFalse);
    await nativeSends(1);
    expect(turns, [1, -1]); // 关掉后不再翻
  });
}
