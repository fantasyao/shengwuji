import 'package:shared_preferences/shared_preferences.dart';

enum SearchEngine { baidu, bing, google }

const Map<SearchEngine, ({String label, String urlBase})> searchEngines = {
  SearchEngine.baidu: (label: '百度', urlBase: 'https://www.baidu.com/s?wd='),
  SearchEngine.bing: (label: '必应', urlBase: 'https://www.bing.com/search?q='),
  SearchEngine.google: (
    label: 'Google',
    urlBase: 'https://www.google.com/search?q=',
  ),
};

const kSearchEngineKey = 'search_engine';
const kSearchBrowserPackageKey = 'search_browser_package';
const kSearchBrowserNameKey = 'search_browser_name';

String buildSearchUrl(SearchEngine engine, String query) {
  return searchEngines[engine]!.urlBase + Uri.encodeComponent(query);
}

SearchEngine parseSearchEngine(String? raw) {
  return SearchEngine.values.asNameMap()[raw] ?? SearchEngine.baidu;
}

Future<({SearchEngine engine, String browserPackage})>
loadSearchConfig() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  return (
    engine: parseSearchEngine(prefs.getString(kSearchEngineKey)),
    browserPackage: prefs.getString(kSearchBrowserPackageKey) ?? '',
  );
}
