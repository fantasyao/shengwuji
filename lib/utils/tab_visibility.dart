library;

const int tabIndexRecord = 0;

const int tabIndexList = 1;

const int tabIndexDiary = 2;

const int tabIndexSettings = 3;

const String prefKeyRecordTabHidden = 'record_tab_hidden';

const String prefKeyListTabHidden = 'list_tab_hidden';

List<int> visibleTabStack({
  bool recordTabHidden = false,
  bool listTabHidden = false,
}) => [
  if (!recordTabHidden) tabIndexRecord,
  if (!listTabHidden) tabIndexList,
  tabIndexDiary,
  tabIndexSettings,
];
