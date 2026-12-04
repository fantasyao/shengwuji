import 'dart:developer' as developer;
import 'dart:io';

import 'package:dart_jieba/dart_jieba.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:sqflite/sqflite.dart' show getDatabasesPath;

class BigBangToken {
  final String text;
  final bool selectable;
  const BigBangToken(this.text, {this.selectable = true});
}

class BigBangTokenizer {
  static JiebaSegmenter? _seg;
  static Future<JiebaSegmenter?>? _loading;

  static final RegExp _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static bool isSelectable(String token) => _wordChar.hasMatch(token);

  static bool isWhitespace(String token) => token.trim().isEmpty;

  static List<BigBangToken> fromRawTokens(List<String> raw) {
    final repaired = <String>[];
    final buf = StringBuffer();
    for (final t in raw) {
      if (t.isEmpty) continue;
      buf.write(t);
      final last = t.codeUnitAt(t.length - 1);
      if (last >= 0xD800 && last <= 0xDBFF) continue;
      repaired.add(buf.toString());
      buf.clear();
    }
    if (buf.isNotEmpty) repaired.add(buf.toString());
    return [
      for (final t in repaired) BigBangToken(t, selectable: isSelectable(t)),
    ];
  }

  static List<BigBangToken> charSplit(String text) {
    final tokens = <BigBangToken>[];
    final buf = StringBuffer();
    final asciiWord = RegExp(r'[A-Za-z0-9]');
    void flush() {
      if (buf.isNotEmpty) {
        tokens.add(BigBangToken(buf.toString()));
        buf.clear();
      }
    }

    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      if (!isSelectable(ch)) {
        flush();
        tokens.add(BigBangToken(ch, selectable: false));
      } else if (asciiWord.hasMatch(ch)) {
        buf.write(ch);
      } else {
        flush();
        tokens.add(BigBangToken(ch));
      }
    }
    flush();
    return tokens;
  }

  static List<BigBangToken> explodeToChars(String text) => [
    for (final rune in text.runes)
      BigBangToken(
        String.fromCharCode(rune),
        selectable: isSelectable(String.fromCharCode(rune)),
      ),
  ];

  static String joinSelected(List<BigBangToken> tokens, Set<int> selected) {
    if (selected.isEmpty) return '';
    final sorted = selected.toList()..sort();
    final buf = StringBuffer();
    var runStart = sorted.first;
    var prev = sorted.first;
    for (var i = 1; i <= sorted.length; i++) {
      final cur = i < sorted.length ? sorted[i] : -1;
      var sameRun = cur == prev + 1;
      if (!sameRun && cur > prev + 1) {
        sameRun = true;
        for (var j = prev + 1; j < cur; j++) {
          if (tokens[j].selectable) {
            sameRun = false;
            break;
          }
        }
      }
      if (i < sorted.length && sameRun) {
        prev = cur;
        continue;
      }
      for (var j = runStart; j <= prev; j++) {
        buf.write(tokens[j].text);
      }
      if (i < sorted.length) {
        if (isWhitespace(tokens[prev + 1].text) ||
            isWhitespace(tokens[cur - 1].text)) {
          buf.write(' ');
        }
        runStart = cur;
        prev = cur;
      }
    }
    return buf.toString();
  }

  static Future<JiebaSegmenter?> _load() {
    return _loading ??= () async {
      try {
        String baseDir;
        try {
          baseDir = await getDatabasesPath();
        } catch (_) {
          baseDir = Directory.systemTemp.path;
        }
        final dictFile = File('$baseDir/jieba_dict.dgz');
        if (!dictFile.existsSync()) {
          final bytes = await rootBundle.load('assets/jieba_dict.dgz');
          await dictFile.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
        }
        _seg = await JiebaSegmenter.load(dictPath: dictFile.path);
        developer.log('[BigBangTokenizer] jieba 分词器已就绪（大爆炸词级切分）');
      } catch (e) {
        developer.log('[BigBangTokenizer] jieba 初始化失败，大爆炸回退字符级切分: $e');
      }
      return _seg;
    }();
  }

  static Future<List<BigBangToken>> tokenize(String text) async {
    if (text.isEmpty) return const [];
    final seg = _seg ?? await _load();
    if (seg == null) return charSplit(text);
    try {
      return fromRawTokens(seg.cut(text));
    } catch (e) {
      developer.log('[BigBangTokenizer] jieba 切分失败，回退字符级: $e');
      return charSplit(text);
    }
  }
}
