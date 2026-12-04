import 'package:flutter/material.dart';

class OverlayPanelHeader extends StatelessWidget {
  const OverlayPanelHeader({
    super.key,
    required this.dockLeft,
    required this.diariesNotEmpty,
    required this.allExpanded,
    required this.onNewNote,
    required this.onSaveClipboard,
    required this.onToggleExpandAll,
    required this.onOpenDiaryPage,
    required this.onStartVoiceMemo,
  });

  final bool dockLeft;

  final bool diariesNotEmpty;

  final bool allExpanded;

  final VoidCallback onNewNote;

  final VoidCallback onSaveClipboard;

  final VoidCallback onToggleExpandAll;
  final VoidCallback onOpenDiaryPage;

  final VoidCallback onStartVoiceMemo;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: dockLeft ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 8,
              offset: Offset(dockLeft ? 2 : -2, 0),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              onPressed: onNewNote,
              icon: const Icon(Icons.add, color: Colors.white),
              tooltip: '新增笔记',
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              onPressed: onSaveClipboard,
              icon: const Icon(Icons.content_paste, color: Colors.white),
              tooltip: '剪贴板存为笔记',
              visualDensity: VisualDensity.compact,
            ),
            if (diariesNotEmpty)
              IconButton(
                onPressed: onToggleExpandAll,
                icon: Icon(
                  allExpanded ? Icons.unfold_less : Icons.unfold_more,
                  color: Colors.white,
                ),
                tooltip: allExpanded ? '全部收起' : '全部展开',
                visualDensity: VisualDensity.compact,
              ),
            IconButton(
              onPressed: onOpenDiaryPage,
              icon: const Icon(Icons.book, color: Colors.white),
              tooltip: '打开随手记',
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              onPressed: onStartVoiceMemo,
              icon: const Icon(Icons.mic, color: Colors.white),
              tooltip: '语音速记',
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ),
    );
  }
}
