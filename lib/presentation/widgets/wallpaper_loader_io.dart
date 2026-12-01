import 'dart:io';

import 'package:flutter/material.dart';

bool wallpaperExists(String path) => path.isNotEmpty && File(path).existsSync();

Widget buildWallpaperImage(String path) {
  return Image.file(
    File(path),
    fit: BoxFit.cover,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );
}
