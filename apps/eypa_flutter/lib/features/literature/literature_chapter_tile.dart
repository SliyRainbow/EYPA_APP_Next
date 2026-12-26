import 'package:flutter/material.dart';
import '../../domain/models/literature.dart';

class LiteratureChapterTile extends StatelessWidget {
  const LiteratureChapterTile({
    super.key,
    required this.chapter,
    required this.number,
    required this.onTap,
    this.selected = false,
  });
  final LiteratureChapterSummary chapter;
  final int number;
  final VoidCallback? onTap;
  final bool selected;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: ListTile(
      selected: selected,
      leading: SizedBox(
        width: 28,
        child: Text('$number', textAlign: TextAlign.center),
      ),
      title: Text(
        chapter.title.isEmpty ? '第 $number 章' : chapter.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text('${chapter.wordCount} 字'),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}
