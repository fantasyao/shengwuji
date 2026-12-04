enum AppFontChoice {
  wenkai('wenkai', '霞鹜文楷', 'LXGWWenKaiMonoGBScreen'),
  system('system', '系统默认', null);

  const AppFontChoice(this.id, this.label, this.fontFamily);

  final String id;

  final String label;

  final String? fontFamily;
}

const kAppFontPrefKey = 'app_font_family';

const kDefaultAppFontChoice = AppFontChoice.wenkai;

AppFontChoice parseAppFontChoice(String? raw) => switch (raw) {
  'system' => AppFontChoice.system,
  _ => kDefaultAppFontChoice,
};
