import 'package:flutter/material.dart';

import 'package:eypa/app/app_dependencies.dart';
import 'package:eypa/app/eypa_app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSizeBytes = 48 * 1024 * 1024;
  PaintingBinding.instance.imageCache.maximumSize = 150;
  final dependencies = AppDependencies.create(
    demo: const bool.fromEnvironment('EYPA_DEMO'),
  );
  runApp(EypaApp(dependencies: dependencies));
}
