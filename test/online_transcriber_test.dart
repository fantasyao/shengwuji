// OpenAI 兼容一次性转写客户端单测：假 HttpClientAdapter 回罐头响应，
// 不打真网。覆盖成功解析 / 错误体透出 / 响应格式不符三类路径。
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/online_asr/online_asr_config.dart';
import 'package:shengwuji_app/online_asr/online_transcriber.dart';

/// 假适配器：按 handler 回罐头 ResponseBody
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);
}

OnlineTranscriber _make(
  Future<ResponseBody> Function(RequestOptions) handler,
) => OnlineTranscriber(dio: Dio()..httpClientAdapter = _FakeAdapter(handler));

void main() {
  // MultipartFile.fromFile 要求真实存在的文件
  late Directory tmpDir;
  late String wavPath;
  setUp(() async {
    tmpDir = await Directory.systemTemp.createTemp('online_asr_test');
    wavPath = '${tmpDir.path}/audio.wav';
    File(wavPath).writeAsBytesSync(List.filled(128, 1));
  });
  tearDown(() async {
    // Windows 上 MultipartFile 的文件流可能还持有句柄，删不掉不影响断言
    try {
      tmpDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('成功：解析 {"text": ...}', () async {
    final t = _make((options) async {
      expect(options.uri.path, endsWith('/audio/transcriptions'));
      expect(options.headers['Authorization'], 'Bearer sk-test');
      return ResponseBody.fromString(
        jsonEncode({'text': '在线识别结果'}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    });
    expect(
      await t.transcribeFile(
        wavPath,
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'sk-test',
        model: 'm',
      ),
      '在线识别结果',
    );
  });

  test('baseUrl 末尾多余斜杠归一（不产生 //audio/...）', () async {
    String? requestedPath;
    final t = _make((options) async {
      requestedPath = options.uri.toString();
      return ResponseBody.fromString(
        jsonEncode({'text': 'x'}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    });
    await t.transcribeFile(
      wavPath,
      baseUrl: 'https://api.example.com/v1///',
      apiKey: 'k',
      model: 'm',
    );
    expect(requestedPath, contains('/v1/audio/transcriptions'));
    expect(requestedPath, isNot(contains('//audio')));
  });

  test('401 + 错误体 message 透出', () async {
    final t = _make(
      (options) async => ResponseBody.fromString(
        jsonEncode({'message': 'Invalid token'}),
        401,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      ),
    );
    await expectLater(
      t.transcribeFile(
        wavPath,
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'bad',
        model: 'm',
      ),
      throwsA(
        isA<OnlineTranscribeException>().having(
          (e) => e.message,
          'message',
          contains('Invalid token'),
        ),
      ),
    );
  });

  test('200 但缺 text 字段 → 格式错误', () async {
    final t = _make(
      (options) async => ResponseBody.fromString(
        jsonEncode({'unexpected': 1}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      ),
    );
    await expectLater(
      t.transcribeFile(
        wavPath,
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'k',
        model: 'm',
      ),
      throwsA(isA<OnlineTranscribeException>()),
    );
  });

  test(
    '阿里 adapter：chat/completions + input_audio base64 → message.content',
    () async {
      String? requestedUrl;
      Map<String, dynamic>? sentBody;
      final t = _make((options) async {
        requestedUrl = options.uri.toString();
        sentBody = options.data as Map<String, dynamic>;
        return ResponseBody.fromString(
          jsonEncode({
            'choices': [
              {
                'message': {'role': 'assistant', 'content': '阿里识别结果'},
              },
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final text = await t.transcribeFile(
        wavPath,
        baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
        apiKey: 'sk-ali',
        model: 'qwen3-asr-flash',
        provider: OnlineAsrProvider.aliyun,
      );
      expect(text, '阿里识别结果');
      expect(requestedUrl, endsWith('/chat/completions'));
      expect(requestedUrl, isNot(contains('/audio/transcriptions')));
      expect(sentBody!['model'], 'qwen3-asr-flash');
      // 音频走 base64 data URI（input_audio.data），不是 multipart
      final content = (sentBody!['messages'] as List).first['content'] as List;
      final audio = content.first['input_audio']['data'] as String;
      expect(audio, startsWith('data:audio/wav;base64,'));
      expect(
        options_check(sentBody!),
        isTrue,
        reason: '结构守卫：content[0].type == input_audio',
      );
    },
  );

  test('火山 adapter：极速版 recognize/flash + X-Api-Key → result.text', () async {
    String? requestedUrl;
    Map<String, dynamic>? sentBody;
    Map<String, dynamic>? sentHeaders;
    final t = _make((options) async {
      requestedUrl = options.uri.toString();
      sentBody = options.data as Map<String, dynamic>;
      sentHeaders = options.headers;
      return ResponseBody.fromString(
        jsonEncode({
          'result': {'text': '火山识别结果'},
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    });
    final text = await t.transcribeFile(
      wavPath,
      baseUrl: 'https://openspeech.bytedance.com',
      apiKey: 'volc-key',
      model: 'bigmodel',
      provider: OnlineAsrProvider.volcengine,
    );
    expect(text, '火山识别结果');
    expect(requestedUrl, endsWith('/api/v3/auc/bigmodel/recognize/flash'));
    expect(sentHeaders!['X-Api-Key'], 'volc-key');
    expect(sentHeaders!['X-Api-Resource-Id'], 'volc.bigasr.auc_turbo');
    expect((sentBody!['audio'] as Map)['format'], 'wav');
    expect(
      (sentBody!['audio'] as Map)['data'] as String,
      isNotEmpty,
      reason: '音频 base64 已带上',
    );
    expect((sentBody!['request'] as Map)['model_name'], 'bigmodel');
  });

  test('腾讯云短音频 → 一句话识别：TC3 签名 + base64 Data → Response.Result', () async {
    String? requestedUrl;
    Map<String, dynamic>? sentHeaders;
    Map<String, dynamic>? sentBody;
    String? sentPayload;
    final t = _make((options) async {
      requestedUrl = options.uri.toString();
      sentHeaders = Map<String, dynamic>.from(options.headers);
      sentPayload = options.data as String;
      sentBody = jsonDecode(sentPayload!) as Map<String, dynamic>;
      return ResponseBody.fromString(
        jsonEncode({
          'Response': {'RequestId': 'req-1', 'Result': '一句话结果'},
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    });
    final text = await t.transcribeFile(
      wavPath,
      baseUrl: OnlineAsrProvider.tencent.defaultBaseUrl,
      apiKey: '',
      model: '16k_zh',
      provider: OnlineAsrProvider.tencent,
      tencent: const TencentAsrCredentials(
        appId: '125000',
        secretId: 'sid',
        secretKey: 'skey',
      ),
    );
    expect(text, '一句话结果');
    expect(requestedUrl, 'https://asr.tencentcloudapi.com/');
    expect(sentHeaders!['X-TC-Action'], 'SentenceRecognition');
    expect(sentHeaders!['X-TC-Version'], '2019-06-14');
    expect(sentHeaders!['X-TC-Region'], 'ap-shanghai');
    expect(sentBody!['EngSerViceType'], '16k_zh');
    expect(sentBody!['SourceType'], 1);
    expect(sentBody!['VoiceFormat'], 'wav');
    expect(sentBody!['SubServiceType'], 2, reason: '2 = 一句话识别（同步）');
    expect(sentBody!['DataLen'], 128);
    expect(base64Decode(sentBody!['Data'] as String).length, 128);

    // TC3 签名本地复算（时间戳从请求头取，不依赖本机时钟）
    final ts = int.parse(sentHeaders!['X-TC-Timestamp'] as String);
    final utc = DateTime.fromMillisecondsSinceEpoch(ts * 1000, isUtc: true);
    final dateStr =
        '${utc.year.toString().padLeft(4, '0')}-'
        '${utc.month.toString().padLeft(2, '0')}-'
        '${utc.day.toString().padLeft(2, '0')}';
    const contentType = 'application/json; charset=utf-8';
    final canonicalRequest =
        'POST\n/\n\n'
        'content-type:$contentType\n'
        'host:asr.tencentcloudapi.com\n\n'
        'content-type;host\n'
        '${sha256.convert(utf8.encode(sentPayload!))}';
    final scope = '$dateStr/asr/tc3_request';
    final stringToSign =
        'TC3-HMAC-SHA256\n$ts\n$scope\n'
        '${sha256.convert(utf8.encode(canonicalRequest))}';
    final kDate = Hmac(
      sha256,
      utf8.encode('TC3skey'),
    ).convert(utf8.encode(dateStr)).bytes;
    final kService = Hmac(sha256, kDate).convert(utf8.encode('asr')).bytes;
    final kSigning = Hmac(
      sha256,
      kService,
    ).convert(utf8.encode('tc3_request')).bytes;
    final expected = Hmac(
      sha256,
      kSigning,
    ).convert(utf8.encode(stringToSign)).toString();
    expect(sentHeaders!['Authorization'], contains('Signature=$expected'));
  });

  test('腾讯云长音频（>60s）→ 极速版：HMAC-SHA1 签名 + 原始 WAV body', () async {
    // 1.9MB ≈ 59.4 秒（16k/16bit/mono），超过 58 秒安全阈值
    final longPath = '${tmpDir.path}/long.wav';
    File(longPath).writeAsBytesSync(List.filled(1900000, 1));

    String? requestedUrl;
    Map<String, dynamic>? sentHeaders;
    Object? sentBody;
    final t = _make((options) async {
      requestedUrl = options.uri.toString();
      sentHeaders = Map<String, dynamic>.from(options.headers);
      sentBody = options.data;
      return ResponseBody.fromString(
        jsonEncode({
          'code': 0,
          'message': '',
          'flash_result': [
            {'channel_id': 0, 'text': '腾讯识别结果'},
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    });
    final text = await t.transcribeFile(
      longPath,
      baseUrl: OnlineAsrProvider.tencent.defaultBaseUrl,
      apiKey: '',
      model: '16k_zh',
      provider: OnlineAsrProvider.tencent,
      tencent: const TencentAsrCredentials(
        appId: '125000',
        secretId: 'sid',
        secretKey: 'skey',
      ),
    );
    expect(text, '腾讯识别结果');
    expect(requestedUrl, contains('/asr/flash/v1/125000?'));
    expect(requestedUrl, contains('engine_type=16k_zh'));
    expect(requestedUrl, contains('secretid=sid'));
    expect(requestedUrl, contains('voice_format=wav'));
    expect(sentHeaders!['Content-Type'], 'application/octet-stream');
    expect(sentBody, isA<List<int>>());
    expect((sentBody! as List<int>).length, 1900000, reason: '原始 WAV 字节直传');
    // 签名可本地复算：POST + host + path + ? + 字典序参数串
    final uri = Uri.parse(requestedUrl!);
    final signStr = 'POST${uri.host}${uri.path}?${uri.query}';
    final expected = base64Encode(
      Hmac(sha1, utf8.encode('skey')).convert(utf8.encode(signStr)).bytes,
    );
    expect(sentHeaders!['Authorization'], expected);
  });

  test('腾讯云两路都失败 → 抛极速版错误且两路都尝试过', () async {
    final hosts = <String>[];
    final t = _make((options) async {
      hosts.add(options.uri.host);
      if (options.uri.host == 'asr.tencentcloudapi.com') {
        return ResponseBody.fromString(
          jsonEncode({
            'Response': {
              'Error': {
                'Code': 'AuthFailure.SignatureFailure',
                'Message': '一句话签名校验失败',
              },
              'RequestId': 'req-2',
            },
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      return ResponseBody.fromString(
        jsonEncode({'code': 4003, 'message': '极速版签名校验失败'}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    });
    await expectLater(
      t.transcribeFile(
        wavPath,
        baseUrl: OnlineAsrProvider.tencent.defaultBaseUrl,
        apiKey: '',
        model: '16k_zh',
        provider: OnlineAsrProvider.tencent,
        tencent: const TencentAsrCredentials(
          appId: '125000',
          secretId: 'sid',
          secretKey: 'skey',
        ),
      ),
      throwsA(
        isA<OnlineTranscribeException>().having(
          (e) => e.message,
          'message',
          contains('极速版签名校验失败'),
        ),
      ),
    );
    expect(hosts, ['asr.tencentcloudapi.com', 'asr.cloud.tencent.com']);
  });

  test('腾讯云一句话失败自动回落极速版（额度用完也照常出结果）', () async {
    final hosts = <String>[];
    final t = _make((options) async {
      hosts.add(options.uri.host);
      if (options.uri.host == 'asr.tencentcloudapi.com') {
        return ResponseBody.fromString(
          jsonEncode({
            'Response': {
              'Error': {
                'Code': 'FailedOperation.UserHasNoFreeAmount',
                'Message': '免费额度已用完',
              },
              'RequestId': 'req-3',
            },
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      return ResponseBody.fromString(
        jsonEncode({
          'code': 0,
          'message': '',
          'flash_result': [
            {'channel_id': 0, 'text': '回落结果'},
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    });
    final text = await t.transcribeFile(
      wavPath,
      baseUrl: OnlineAsrProvider.tencent.defaultBaseUrl,
      apiKey: '',
      model: '16k_zh',
      provider: OnlineAsrProvider.tencent,
      tencent: const TencentAsrCredentials(
        appId: '125000',
        secretId: 'sid',
        secretKey: 'skey',
      ),
    );
    expect(text, '回落结果');
    expect(hosts, ['asr.tencentcloudapi.com', 'asr.cloud.tencent.com']);
  });

  test('腾讯云极速版 code != 0 → 错误消息透出', () async {
    final longPath = '${tmpDir.path}/long_err.wav';
    File(longPath).writeAsBytesSync(List.filled(1900000, 1));

    final t = _make(
      (options) async => ResponseBody.fromString(
        jsonEncode({'code': 4003, 'message': '签名校验失败'}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      ),
    );
    await expectLater(
      t.transcribeFile(
        longPath,
        baseUrl: OnlineAsrProvider.tencent.defaultBaseUrl,
        apiKey: '',
        model: '16k_zh',
        provider: OnlineAsrProvider.tencent,
        tencent: const TencentAsrCredentials(
          appId: '125000',
          secretId: 'sid',
          secretKey: 'skey',
        ),
      ),
      throwsA(
        isA<OnlineTranscribeException>().having(
          (e) => e.message,
          'message',
          contains('签名校验失败'),
        ),
      ),
    );
  });
}

/// 阿里请求体结构守卫（content[0].type == 'input_audio'）
bool options_check(Map<String, dynamic> body) =>
    ((body['messages'] as List).first['content'] as List).first['type'] ==
    'input_audio';
