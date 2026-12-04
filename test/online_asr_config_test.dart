// 在线识别配置持久化单测：prefs 用 mock 初始值，安全存储用注入的
// 假读写函数（FlutterSecureStorage 无官方 mock，平台通道在单测里不可用）。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shengwuji_app/online_asr/online_asr_config.dart';

void main() {
  test('默认值：未配置时预填硅基流动 + 开关关', () async {
    SharedPreferences.setMockInitialValues({});
    final cfg = await OnlineAsrConfig.load(secureRead: (_) async => null);
    expect(cfg.enabled, isFalse);
    expect(cfg.baseUrl, kDefaultOnlineAsrBaseUrl);
    expect(cfg.model, kDefaultOnlineAsrModel);
    expect(cfg.apiKey, '');
    expect(cfg.isUsable, isFalse);
  });

  test('save/load 往返：服务商 + 开关 + 地址 + 模型 + Key 全部落位', () async {
    SharedPreferences.setMockInitialValues({});
    final secure = <String, String>{};
    await OnlineAsrConfig.save(
      enabled: true,
      provider: OnlineAsrProvider.volcengine,
      baseUrl: 'https://openspeech.bytedance.com',
      model: 'bigmodel',
      apiKey: 'sk-abc',
      secureWrite: (key, value) async {
        if (value == null) {
          secure.remove(key);
        } else {
          secure[key] = value;
        }
      },
    );
    final cfg = await OnlineAsrConfig.load(
      secureRead: (key) async => secure[key],
    );
    expect(cfg.enabled, isTrue);
    expect(cfg.provider, OnlineAsrProvider.volcengine);
    expect(cfg.baseUrl, 'https://openspeech.bytedance.com');
    expect(cfg.model, 'bigmodel');
    expect(cfg.apiKey, 'sk-abc');
    expect(cfg.isUsable, isTrue);
  });

  test('save 空 Key = 清除（isUsable 随之变 false）', () async {
    SharedPreferences.setMockInitialValues({});
    final secure = <String, String>{'online_asr_api_key': 'old'};
    await OnlineAsrConfig.save(
      enabled: true,
      provider: OnlineAsrProvider.aliyun,
      baseUrl: '',
      model: '',
      apiKey: '',
      secureWrite: (key, value) async {
        if (value == null) {
          secure.remove(key);
        } else {
          secure[key] = value;
        }
      },
    );
    final cfg = await OnlineAsrConfig.load(
      secureRead: (key) async => secure[key],
    );
    expect(cfg.enabled, isTrue);
    // 空地址/模型回落到当前服务商的默认值（防清空后请求打到空 URL）
    expect(cfg.provider, OnlineAsrProvider.aliyun);
    expect(cfg.baseUrl, OnlineAsrProvider.aliyun.defaultBaseUrl);
    expect(cfg.model, OnlineAsrProvider.aliyun.defaultModel);
    expect(cfg.apiKey, '');
    expect(cfg.isUsable, isFalse);
  });

  test('腾讯云：三件套落安全存储，缺 SecretKey = 不可用', () async {
    SharedPreferences.setMockInitialValues({});
    final secure = <String, String>{};
    Future<void> write(String key, String? value) async {
      if (value == null || value.isEmpty) {
        secure.remove(key);
      } else {
        secure[key] = value;
      }
    }

    await OnlineAsrConfig.save(
      enabled: true,
      provider: OnlineAsrProvider.tencent,
      baseUrl: '',
      model: '',
      apiKey: '',
      tencent: const TencentAsrCredentials(
        appId: '125000',
        secretId: 'sid',
        secretKey: 'skey',
      ),
      secureWrite: write,
    );
    final cfg = await OnlineAsrConfig.load(
      secureRead: (key) async => secure[key],
    );
    expect(cfg.provider, OnlineAsrProvider.tencent);
    expect(cfg.baseUrl, OnlineAsrProvider.tencent.defaultBaseUrl);
    expect(cfg.model, '16k_zh');
    expect(cfg.tencent.appId, '125000');
    expect(cfg.tencent.secretId, 'sid');
    expect(cfg.tencent.secretKey, 'skey');
    expect(cfg.isUsable, isTrue);

    // 切到别的服务商再保存不得抹掉已存三件套（设置页每次保存都带全量字段，
    // 空输入框≠用户清空）
    await OnlineAsrConfig.save(
      enabled: true,
      provider: OnlineAsrProvider.aliyun,
      baseUrl: '',
      model: '',
      apiKey: 'sk-ali',
      secureWrite: write,
    );
    expect(secure[kOnlineAsrTencentAppIdSecureKey], '125000');
    expect(secure[kOnlineAsrTencentSecretIdSecureKey], 'sid');
    expect(secure[kOnlineAsrTencentSecretKeySecureKey], 'skey');

    // 缺 SecretKey → 不可用（空值写安全存储 = 删除）
    await OnlineAsrConfig.save(
      enabled: true,
      provider: OnlineAsrProvider.tencent,
      baseUrl: '',
      model: '',
      apiKey: '',
      tencent: const TencentAsrCredentials(
        appId: '125000',
        secretId: 'sid',
        secretKey: '',
      ),
      secureWrite: write,
    );
    final incomplete = await OnlineAsrConfig.load(
      secureRead: (key) async => secure[key],
    );
    expect(incomplete.isUsable, isFalse);
  });

  test('未存过 provider（旧版升级用户）回落 openai，已存的自定义地址不丢', () async {
    SharedPreferences.setMockInitialValues({
      kOnlineAsrBaseUrlKey: 'https://api.groq.com/openai/v1',
      kOnlineAsrModelKey: 'whisper-large-v3',
      kOnlineAsrEnabledKey: true,
    });
    final cfg = await OnlineAsrConfig.load(secureRead: (_) async => 'k');
    expect(
      cfg.provider,
      OnlineAsrProvider.openai,
      reason: '无 provider key = 旧版 openai 兼容用户',
    );
    expect(cfg.baseUrl, 'https://api.groq.com/openai/v1');
    expect(cfg.model, 'whisper-large-v3');
  });

  test('isUsable 各必要条件独立成立：开关/Key/地址/模型缺一不可', () async {
    OnlineAsrConfig make({
      bool enabled = true,
      String baseUrl = 'https://x/v1',
      String model = 'm',
      String apiKey = 'k',
    }) => OnlineAsrConfig(
      enabled: enabled,
      provider: OnlineAsrProvider.openai,
      baseUrl: baseUrl,
      model: model,
      apiKey: apiKey,
    );
    expect(make().isUsable, isTrue);
    expect(make(enabled: false).isUsable, isFalse);
    expect(make(apiKey: '  ').isUsable, isFalse);
    expect(make(baseUrl: ' ').isUsable, isFalse);
    expect(make(model: '').isUsable, isFalse);
  });
}
