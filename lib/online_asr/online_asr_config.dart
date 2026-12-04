library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kOnlineAsrEnabledKey = 'online_asr_enabled';

const String kOnlineAsrProviderKey = 'online_asr_provider';

const String kOnlineAsrBaseUrlKey = 'online_asr_base_url';

const String kOnlineAsrModelKey = 'online_asr_model';

const String kOnlineAsrApiKeySecureKey = 'online_asr_api_key';

const String kOnlineAsrTencentAppIdSecureKey = 'online_asr_tencent_appid';

const String kOnlineAsrTencentSecretIdSecureKey =
    'online_asr_tencent_secret_id';

const String kOnlineAsrTencentSecretKeySecureKey =
    'online_asr_tencent_secret_key';

typedef SecureValueReader = Future<String?> Function(String key);

typedef SecureValueWriter = Future<void> Function(String key, String? value);

Future<String?> _defaultSecureRead(String key) =>
    const FlutterSecureStorage().read(key: key);

Future<void> _defaultSecureWrite(String key, String? value) async {
  const storage = FlutterSecureStorage();
  if (value == null || value.isEmpty) {
    await storage.delete(key: key);
  } else {
    await storage.write(key: key, value: value);
  }
}

class TencentAsrCredentials {
  const TencentAsrCredentials({
    required this.appId,
    required this.secretId,
    required this.secretKey,
  });

  final String appId;
  final String secretId;
  final String secretKey;

  bool get isComplete =>
      appId.trim().isNotEmpty &&
      secretId.trim().isNotEmpty &&
      secretKey.trim().isNotEmpty;
}

const String kDefaultOnlineAsrBaseUrl = 'https://api.siliconflow.cn/v1';

const String kDefaultOnlineAsrModel = 'FunAudioLLM/SenseVoiceSmall';

enum OnlineAsrProvider {
  openai('openai', kDefaultOnlineAsrBaseUrl, kDefaultOnlineAsrModel),

  aliyun(
    'aliyun',
    'https://dashscope.aliyuncs.com/compatible-mode/v1',
    'qwen3-asr-flash',
  ),

  volcengine('volcengine', 'https://openspeech.bytedance.com', 'bigmodel'),

  tencent('tencent', 'https://asr.cloud.tencent.com', '16k_zh');

  const OnlineAsrProvider(this.id, this.defaultBaseUrl, this.defaultModel);

  final String id;

  final String defaultBaseUrl;

  final String defaultModel;

  static OnlineAsrProvider fromId(String? id) =>
      OnlineAsrProvider.values.where((p) => p.id == id).firstOrNull ??
      OnlineAsrProvider.openai;
}

class OnlineAsrConfig {
  const OnlineAsrConfig({
    required this.enabled,
    required this.provider,
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    this.tencent = const TencentAsrCredentials(
      appId: '',
      secretId: '',
      secretKey: '',
    ),
  });

  final bool enabled;

  final OnlineAsrProvider provider;

  final String baseUrl;

  final String model;

  final String apiKey;

  final TencentAsrCredentials tencent;

  bool get isUsable {
    if (!enabled) return false;
    if (provider == OnlineAsrProvider.tencent) {
      return tencent.isComplete && model.trim().isNotEmpty;
    }
    return apiKey.trim().isNotEmpty &&
        baseUrl.trim().isNotEmpty &&
        model.trim().isNotEmpty;
  }

  static Future<OnlineAsrConfig> load({SecureValueReader? secureRead}) async {
    final prefs = await SharedPreferences.getInstance();
    final read = secureRead ?? _defaultSecureRead;
    final provider = OnlineAsrProvider.fromId(
      prefs.getString(kOnlineAsrProviderKey),
    );
    final apiKey = await _readSecure(read, kOnlineAsrApiKeySecureKey);
    final tencent = provider == OnlineAsrProvider.tencent
        ? await loadTencentCredentials(secureRead: read)
        : const TencentAsrCredentials(appId: '', secretId: '', secretKey: '');
    return OnlineAsrConfig(
      enabled: prefs.getBool(kOnlineAsrEnabledKey) ?? false,
      provider: provider,
      baseUrl: prefs.getString(kOnlineAsrBaseUrlKey) ?? provider.defaultBaseUrl,
      model: prefs.getString(kOnlineAsrModelKey) ?? provider.defaultModel,
      apiKey: apiKey,
      tencent: tencent,
    );
  }

  static Future<String> _readSecure(SecureValueReader read, String key) async {
    try {
      return await read(key) ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<TencentAsrCredentials> loadTencentCredentials({
    SecureValueReader? secureRead,
  }) async {
    final read = secureRead ?? _defaultSecureRead;
    return TencentAsrCredentials(
      appId: await _readSecure(read, kOnlineAsrTencentAppIdSecureKey),
      secretId: await _readSecure(read, kOnlineAsrTencentSecretIdSecureKey),
      secretKey: await _readSecure(read, kOnlineAsrTencentSecretKeySecureKey),
    );
  }

  static Future<void> save({
    required bool enabled,
    required OnlineAsrProvider provider,
    required String baseUrl,
    required String model,
    required String apiKey,
    TencentAsrCredentials? tencent,
    SecureValueWriter? secureWrite,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kOnlineAsrEnabledKey, enabled);
    await prefs.setString(kOnlineAsrProviderKey, provider.id);
    await prefs.setString(
      kOnlineAsrBaseUrlKey,
      baseUrl.trim().isEmpty ? provider.defaultBaseUrl : baseUrl.trim(),
    );
    await prefs.setString(
      kOnlineAsrModelKey,
      model.trim().isEmpty ? provider.defaultModel : model.trim(),
    );
    final write = secureWrite ?? _defaultSecureWrite;
    await write(kOnlineAsrApiKeySecureKey, apiKey.trim());
    if (provider == OnlineAsrProvider.tencent && tencent != null) {
      await write(kOnlineAsrTencentAppIdSecureKey, tencent.appId.trim());
      await write(kOnlineAsrTencentSecretIdSecureKey, tencent.secretId.trim());
      await write(
        kOnlineAsrTencentSecretKeySecureKey,
        tencent.secretKey.trim(),
      );
    }
  }
}
