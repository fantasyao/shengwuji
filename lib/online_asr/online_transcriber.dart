library;

// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import 'online_asr_config.dart';

class OnlineTranscribeException implements Exception {
  const OnlineTranscribeException(this.message);

  final String message;

  @override
  String toString() => 'OnlineTranscribeException: $message';
}

class OnlineTranscriber {
  OnlineTranscriber({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  static const _receiveTimeout = Duration(seconds: 60);

  static const _sentenceMaxSeconds = 58.0;
  static const _sentenceMaxBytes = 2200000;

  static const _wavBytesPerSecond = 32000;
  static const _wavHeaderBytes = 44;

  static double estimateWavSeconds(int bytes) => bytes <= _wavHeaderBytes
      ? 0
      : (bytes - _wavHeaderBytes) / _wavBytesPerSecond;

  Future<String> transcribeFile(
    String wavPath, {
    required String baseUrl,
    required String apiKey,
    required String model,
    OnlineAsrProvider provider = OnlineAsrProvider.openai,
    TencentAsrCredentials? tencent,
  }) async {
    final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (provider != OnlineAsrProvider.tencent && base.isEmpty) {
      throw const OnlineTranscribeException('接口地址为空');
    }
    switch (provider) {
      case OnlineAsrProvider.openai:
        return _transcribeOpenAI(wavPath, base, apiKey, model);
      case OnlineAsrProvider.aliyun:
        return _transcribeAliyun(wavPath, base, apiKey, model);
      case OnlineAsrProvider.volcengine:
        return _transcribeVolcengine(wavPath, base, apiKey, model);
      case OnlineAsrProvider.tencent:
        final cred = tencent;
        if (cred == null || !cred.isComplete) {
          throw const OnlineTranscribeException(
            '腾讯云 APPID / SecretId / SecretKey 未填写完整',
          );
        }
        return _transcribeTencent(wavPath, cred, model);
    }
  }

  Future<String> _transcribeOpenAI(
    String wavPath,
    String base,
    String apiKey,
    String model,
  ) async {
    final form = FormData.fromMap(<String, Object?>{
      'model': model,
      'file': await MultipartFile.fromFile(wavPath, filename: 'audio.wav'),
    });
    final resp = await _post(
      '$base/audio/transcriptions',
      data: form,
      headers: <String, Object?>{'Authorization': 'Bearer $apiKey'},
    );
    final data = resp.data;
    if (data is Map && data['text'] is String) {
      return data['text'] as String;
    }
    throw const OnlineTranscribeException('响应格式不符（缺 text 字段）');
  }

  Future<String> _transcribeAliyun(
    String wavPath,
    String base,
    String apiKey,
    String model,
  ) async {
    final dataUri = await _wavBase64DataUri(wavPath);
    final resp = await _post(
      '$base/chat/completions',
      data: <String, Object?>{
        'model': model,
        'stream': false,
        'messages': [
          {
            'role': 'user',
            'content': [
              {
                'type': 'input_audio',
                'input_audio': {'data': dataUri},
              },
            ],
          },
        ],
      },
      headers: <String, Object?>{'Authorization': 'Bearer $apiKey'},
    );
    final data = resp.data;
    if (data is Map) {
      final choices = data['choices'];
      if (choices is List && choices.isNotEmpty) {
        final message = choices.first['message'];
        if (message is Map && message['content'] is String) {
          return message['content'] as String;
        }
      }
    }
    throw const OnlineTranscribeException(
      '响应格式不符（缺 choices[].message.content）',
    );
  }

  Future<String> _transcribeVolcengine(
    String wavPath,
    String base,
    String apiKey,
    String model,
  ) async {
    final b64 = await _wavBase64(wavPath);
    final resp = await _post(
      '$base/api/v3/auc/bigmodel/recognize/flash',
      data: <String, Object?>{
        'user': {'uid': apiKey},
        'audio': {'format': 'wav', 'data': b64},
        'request': {'model_name': model},
      },
      headers: <String, Object?>{
        'X-Api-Key': apiKey,
        'X-Api-Resource-Id': 'volc.bigasr.auc_turbo',
      },
    );
    final data = resp.data;
    if (data is Map) {
      final result = data['result'];
      if (result is Map && result['text'] is String) {
        return result['text'] as String;
      }
    }
    throw const OnlineTranscribeException('响应格式不符（缺 result.text）');
  }

  Future<String> _transcribeTencent(
    String wavPath,
    TencentAsrCredentials cred,
    String engine,
  ) async {
    final bytes = await File(wavPath).readAsBytes();
    final seconds = estimateWavSeconds(bytes.length);
    if (seconds <= _sentenceMaxSeconds && bytes.length <= _sentenceMaxBytes) {
      print('🌐 [OnlineAsr] 腾讯云分流 → 一句话识别(${seconds.toStringAsFixed(1)}s)');
      try {
        return await _transcribeTencentSentence(bytes, cred, engine);
      } on OnlineTranscribeException catch (e) {
        print('🌐 [OnlineAsr] 腾讯云一句话失败，回落极速版: $e');
      }
    }
    print('🌐 [OnlineAsr] 腾讯云分流 → 极速版(${seconds.toStringAsFixed(1)}s)');
    return _transcribeTencentFlash(bytes, cred, engine);
  }

  Future<String> _transcribeTencentSentence(
    List<int> bytes,
    TencentAsrCredentials cred,
    String engine,
  ) async {
    const host = 'asr.tencentcloudapi.com';
    const service = 'asr';
    const version = '2019-06-14';
    const region = 'ap-shanghai';
    const contentType = 'application/json; charset=utf-8';
    final now = DateTime.now().toUtc();
    final timestamp = now.millisecondsSinceEpoch ~/ 1000;
    final date =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    final payload = jsonEncode(<String, Object?>{
      'EngSerViceType': engine.trim().isEmpty ? '16k_zh' : engine.trim(),
      'SourceType': 1,
      'VoiceFormat': 'wav',
      'Data': base64Encode(bytes),
      'DataLen': bytes.length,
      'ProjectId': 0,
      'SubServiceType': 2,
    });
    final canonicalRequest =
        'POST\n/\n\n'
        'content-type:$contentType\n'
        'host:$host\n\n'
        'content-type;host\n'
        '${sha256.convert(utf8.encode(payload))}';
    final credentialScope = '$date/$service/tc3_request';
    final stringToSign =
        'TC3-HMAC-SHA256\n$timestamp\n$credentialScope\n'
        '${sha256.convert(utf8.encode(canonicalRequest))}';
    final secretDate = Hmac(
      sha256,
      utf8.encode('TC3${cred.secretKey.trim()}'),
    ).convert(utf8.encode(date)).bytes;
    final secretService = Hmac(
      sha256,
      secretDate,
    ).convert(utf8.encode(service)).bytes;
    final secretSigning = Hmac(
      sha256,
      secretService,
    ).convert(utf8.encode('tc3_request')).bytes;
    final signature = Hmac(
      sha256,
      secretSigning,
    ).convert(utf8.encode(stringToSign)).toString();
    final resp = await _post(
      'https://$host/',
      data: payload,
      headers: <String, Object?>{
        'Content-Type': contentType,
        'Authorization':
            'TC3-HMAC-SHA256 Credential=${cred.secretId.trim()}/'
            '$credentialScope, SignedHeaders=content-type;host, '
            'Signature=$signature',
        'X-TC-Action': 'SentenceRecognition',
        'X-TC-Timestamp': '$timestamp',
        'X-TC-Version': version,
        'X-TC-Region': region,
      },
    );
    final data = resp.data;
    if (data is Map) {
      final response = data['Response'];
      if (response is Map) {
        final error = response['Error'];
        if (error is Map) {
          final code = error['Code'] ?? 'Unknown';
          final msg = error['Message'];
          throw OnlineTranscribeException(
            '腾讯云一句话错误($code)${msg is String && msg.isNotEmpty ? '：$msg' : ''}',
          );
        }
        final result = response['Result'];
        if (result is String) return result;
      }
    }
    throw const OnlineTranscribeException('响应格式不符（缺 Response.Result）');
  }

  Future<String> _transcribeTencentFlash(
    List<int> bytes,
    TencentAsrCredentials cred,
    String engine,
  ) async {
    const host = 'asr.cloud.tencent.com';
    final path = '/asr/flash/v1/${cred.appId.trim()}';
    final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final params = <String, String>{
      'engine_type': engine.trim().isEmpty ? '16k_zh' : engine.trim(),
      'first_channel_only': '1',
      'secretid': cred.secretId.trim(),
      'timestamp': '$timestamp',
      'voice_format': 'wav',
    };
    final keys = params.keys.toList()..sort();
    final query = keys.map((k) => '$k=${params[k]}').join('&');
    final signStr = 'POST$host$path?$query';
    final signature = base64Encode(
      Hmac(
        sha1,
        utf8.encode(cred.secretKey.trim()),
      ).convert(utf8.encode(signStr)).bytes,
    );
    final resp = await _post(
      'https://$host$path?$query',
      data: bytes,
      headers: <String, Object?>{
        'Authorization': signature,
        'Content-Type': 'application/octet-stream',
      },
    );
    final data = resp.data;
    if (data is Map) {
      final code = data['code'];
      if (code != 0) {
        final msg = data['message'];
        throw OnlineTranscribeException(
          '腾讯云错误($code)${msg is String && msg.isNotEmpty ? '：$msg' : ''}',
        );
      }
      final results = data['flash_result'];
      if (results is List && results.isNotEmpty) {
        final first = results.first;
        if (first is Map && first['text'] is String) {
          return first['text'] as String;
        }
      }
    }
    throw const OnlineTranscribeException('响应格式不符（缺 flash_result[].text）');
  }

  Future<Response<dynamic>> _post(
    String url, {
    required Object data,
    required Map<String, Object?> headers,
  }) async {
    try {
      return await _dio.post<dynamic>(
        url,
        data: data,
        options: Options(
          headers: headers,
          sendTimeout: _receiveTimeout,
          receiveTimeout: _receiveTimeout,
        ),
      );
    } on DioException catch (e) {
      final body = e.response?.data;
      String detail = '';
      if (body is Map) {
        final msg =
            body['message'] ??
            (body['error'] is Map ? body['error']['message'] : null);
        if (msg is String && msg.isNotEmpty) detail = '：$msg';
      }
      throw OnlineTranscribeException(
        '网络错误${e.response?.statusCode != null ? '(${e.response!.statusCode})' : ''}$detail',
      );
    }
  }

  Future<String> _wavBase64DataUri(String wavPath) async {
    final b64 = await _wavBase64(wavPath);
    return 'data:audio/wav;base64,$b64';
  }

  Future<String> _wavBase64(String wavPath) async {
    try {
      final bytes = await File(wavPath).readAsBytes();
      return base64Encode(bytes);
    } catch (e) {
      throw OnlineTranscribeException('读取音频文件失败: $e');
    }
  }
}
