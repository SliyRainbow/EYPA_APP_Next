import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/user_center.dart';
import '../../domain/repositories/user_center_repository.dart';
import '../resources/resource_body.dart';

class DocDetailScreen extends StatefulWidget {
  const DocDetailScreen({
    super.key,
    required this.repository,
    required this.summary,
    required this.images,
  });

  final UserCenterRepository repository;
  final DocSummary summary;
  final MediaImageCache images;

  @override
  State<DocDetailScreen> createState() => _DocDetailScreenState();
}

class _DocDetailScreenState extends State<DocDetailScreen> {
  DocDetail? _detail;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.repository.documentDetail(
        widget.summary.slug,
      );
      if (mounted) setState(() => _detail = result);
    } catch (exception) {
      if (mounted) {
        setState(
          () => _error = formatUserError(exception, fallback: '加载文档失败，请稍后重试'),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _detail?.title ?? widget.summary.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: _loading
          ? const Padding(
              padding: EdgeInsets.all(20),
              child: ShimmerSweep(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBlock(width: 96, height: 20, radius: 999),
                    SizedBox(height: 16),
                    SkeletonBlock(height: 26),
                    SizedBox(height: 20),
                    SkeletonBlock(height: 15),
                    SizedBox(height: 10),
                    SkeletonBlock(height: 15),
                    SizedBox(height: 10),
                    SkeletonBlock(width: 240, height: 15),
                  ],
                ),
              ),
            )
          : _error != null
          ? StatePanel(message: _error!, action: _load)
          : _detail == null
          ? const SizedBox.shrink()
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 840),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_detail!.categoryTitle.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _detail!.categoryTitle,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                      Text(
                        _detail!.title,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1.35,
                        ),
                      ),
                      if (_detail!.updatedAt.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          '更新于 ${_detail!.updatedAt}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const Divider(height: 28),
                      ResourceBody(
                        content: _detail!.bodyHtml,
                        images: widget.images,
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
