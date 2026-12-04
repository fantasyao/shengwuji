library;

List<T> reorderActiveItems<T>({
  required List<T> items,
  required bool Function(T item) isArchived,
  required bool Function(T item) isPinned,
  required int oldIndex,
  required int newIndex,
}) {
  final pinnedCount = items
      .where((item) => !isArchived(item) && isPinned(item))
      .length;
  final activeCount = items.where((item) => !isArchived(item)).length;
  if (oldIndex < 0 || oldIndex >= activeCount) return items;
  final isOldPinned = oldIndex < pinnedCount;
  if (newIndex > (isOldPinned ? pinnedCount : activeCount)) {
    newIndex = isOldPinned ? pinnedCount : activeCount;
  }
  if (newIndex < (isOldPinned ? 0 : pinnedCount)) {
    newIndex = isOldPinned ? 0 : pinnedCount;
  }
  if (newIndex > oldIndex) newIndex -= 1;
  if (newIndex == oldIndex) return items;
  final result = List<T>.of(items);
  result.insert(newIndex, result.removeAt(oldIndex));
  return result;
}
