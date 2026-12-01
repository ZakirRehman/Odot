import 'package:flutter/material.dart';

bool wallpaperExists(String path) => path.isNotEmpty;

Widget buildWallpaperImage(String path) {
  return Image.network(
    path,
    fit: BoxFit.cover,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );
}
