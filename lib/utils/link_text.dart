import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/painting.dart' show TextDecoration, TextSpan, TextStyle;

class TextLink {
  const TextLink({
    required this.start,
    required this.end,
    required this.raw,
    required this.url,
  });

  final int start;
  final int end;

  final String raw;

  final String url;
}

final RegExp _linkPattern = RegExp(
  r'(?<![A-Za-z0-9@])(https?://|www\.)[A-Za-z0-9\-._~:/?#\[\]@!$&()*+,;=%]+',
  caseSensitive: false,
);

const String _trailingPunctuation = '.,;:!?\'"*`';

final Map<String, List<TextLink>> _kLinkCache = <String, List<TextLink>>{};
const int _kLinkCacheLimit = 256;

List<TextLink> findTextLinks(String text) {
  if (text.isEmpty) return const <TextLink>[];
  final cached = _kLinkCache[text];
  if (cached != null) return cached;

  final links = <TextLink>[];
  for (final match in _linkPattern.allMatches(text)) {
    final prefix = match.group(1) ?? '';
    final raw = match.group(0) ?? '';
    final end = _trimTrailing(raw);
    if (end <= prefix.length) continue;

    final literal = raw.substring(0, end);
    final normalized = literal.toLowerCase().startsWith('www.')
        ? 'https://$literal'
        : literal;
    final uri = Uri.tryParse(normalized);
    if (uri == null || !uri.hasAuthority) continue;

    links.add(
      TextLink(
        start: match.start,
        end: match.start + end,
        raw: literal,
        url: normalized,
      ),
    );
  }

  if (_kLinkCache.length >= _kLinkCacheLimit) _kLinkCache.clear();
  _kLinkCache[text] = links;
  return links;
}

int _trimTrailing(String raw) {
  int end = raw.length;
  while (end > 0) {
    final ch = raw[end - 1];
    if (_trailingPunctuation.contains(ch)) {
      end--;
      continue;
    }
    if ((ch == ')' || ch == ']' || ch == '}') &&
        _countPairs(raw, end, ch) > 0) {
      end--;
      continue;
    }
    break;
  }
  return end;
}

int _countPairs(String raw, int end, String closer) {
  final opener = switch (closer) {
    ')' => '(',
    ']' => '[',
    _ => '{',
  };
  int balance = 0;
  for (int i = 0; i < end; i++) {
    if (raw[i] == opener) balance++;
    if (raw[i] == closer) balance--;
  }
  return -balance;
}

List<TextSpan> buildLinkSpans({
  required String text,
  TextStyle? plainStyle,
  required TextStyle linkStyle,
  void Function(TextLink)? onLinkTap,
}) {
  final links = onLinkTap == null ? const <TextLink>[] : findTextLinks(text);
  if (links.isEmpty) {
    return <TextSpan>[TextSpan(text: text, style: plainStyle)];
  }

  final callback = onLinkTap!;
  final spans = <TextSpan>[];
  int lastEnd = 0;
  for (final link in links) {
    if (link.start > lastEnd) {
      spans.add(
        TextSpan(text: text.substring(lastEnd, link.start), style: plainStyle),
      );
    }
    final recognizer = TapGestureRecognizer()..onTap = () => callback(link);
    spans.add(
      TextSpan(
        text: text.substring(link.start, link.end),
        style: linkStyle,
        recognizer: recognizer,
      ),
    );
    lastEnd = link.end;
  }
  if (lastEnd < text.length) {
    spans.add(TextSpan(text: text.substring(lastEnd), style: plainStyle));
  }
  return spans;
}

TextDecoration combineUnderline(TextDecoration? base) {
  if (base == null) return TextDecoration.underline;
  return TextDecoration.combine([base, TextDecoration.underline]);
}
