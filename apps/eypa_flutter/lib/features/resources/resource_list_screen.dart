import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../domain/models/resource.dart';
import 'resource_feed.dart';

class ResourceListScreen extends StatefulWidget {
  const ResourceListScreen({
    super.key,
    required this.title,
    required this.model,
    required this.images,
    required this.onOpen,
  });
  final String title;
  final PagedListViewModel<Resource> model;
  final MediaImageCache images;
  final ValueChanged<Resource> onOpen;
  @override
  State<ResourceListScreen> createState() => _ResourceListScreenState();
}

class _ResourceListScreenState extends State<ResourceListScreen> {
  @override
  void dispose() {
    widget.model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: ResourceFeed(
      model: widget.model,
      images: widget.images,
      onOpen: widget.onOpen,
    ),
  );
}
