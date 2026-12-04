import 'package:flutter/material.dart';

import '../hotword/phoneme_corrector.dart';
import '../text_processor.dart';
import '../utils/correction_learner.dart';

Future<void> maybePromptHotwordPromotion(
  BuildContext context, {
  required List<CorrectionPair> matches,
  required TextProcessor processor,
}) async {
  if (matches.isEmpty) return;
  final best = matches.reduce((a, b) => a.hitCount >= b.hitCount ? a : b);
  final hitAfter = best.hitCount + 1;
  if (hitAfter < PhonemeHotwordConfig.promotionHitThreshold) return;
  if (best.correct.isEmpty) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('这个改法已出现 $hitAfter 次，加入热词后发音相似的写法也会自动替换'),
      action: SnackBarAction(
        label: '加入热词',
        onPressed: () async {
          final messenger = ScaffoldMessenger.of(context);
          final added = await processor.appendHotwordPair(
            best.correct,
            best.error,
          );
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                added
                    ? '✅ 已加入热词：「${best.correct} | ${best.error}」'
                    : '热词里已有这条，无需重复添加',
              ),
            ),
          );
        },
      ),
      persist: false,
      duration: const Duration(seconds: 6),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );
}
