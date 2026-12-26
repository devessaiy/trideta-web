import 'dart:io' show Directory, File;

import 'package:flutter/foundation.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:trideta_v2/services/photo_store.dart';

/// Lets the user crop and rotate a passport photo before it is saved.
///
/// Returns the finished photo (JPEG), or null if they backed out. On phones
/// this opens Android's / iOS's own cropper (uCrop / TOCropViewController),
/// which is much lighter than the full photo editor the app used before.
/// On the website there is no cropper: the photo is only shrunk (at most
/// 1000 px, JPEG), so it still fits the 500 KB limit.
Future<Uint8List?> cropPhoto(BuildContext context, Uint8List bytes) async {
  if (kIsWeb) return PhotoStore.compress(bytes, maxSide: 1000);

  final dark = Theme.of(context).brightness == Brightness.dark;
  final ink = dark ? Colors.white : const Color(0xFF111111);
  final bar = dark ? const Color(0xFF0B0B0C) : Colors.white;
  final accent = Theme.of(context).primaryColor;

  final Directory tmp = await getTemporaryDirectory();
  final stamp = DateTime.now().microsecondsSinceEpoch;
  final File source = File('${tmp.path}/crop_source_$stamp.png');
  await source.writeAsBytes(bytes, flush: true);
  String? outPath;
  try {
    final cropped = await ImageCropper().cropImage(
      sourcePath: source.path,
      maxWidth: 1000,
      maxHeight: 1000,
      compressFormat: ImageCompressFormat.jpg,
      compressQuality: 85,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'Crop photo',
          toolbarColor: bar,
          toolbarWidgetColor: ink,
          statusBarLight: !dark,
          navBarLight: !dark,
          activeControlsWidgetColor: accent,
          initAspectRatio: CropAspectRatioPreset.original,
          lockAspectRatio: false,
          aspectRatioPresets: const [
            CropAspectRatioPreset.original,
            CropAspectRatioPreset.square,
            CropAspectRatioPreset.ratio4x3,
          ],
        ),
        IOSUiSettings(title: 'Crop photo'),
      ],
    );
    if (cropped == null) return null;
    outPath = cropped.path;
    return await cropped.readAsBytes();
  } finally {
    // Only the saved photo is kept; the working copies are removed.
    try {
      await source.delete();
    } catch (_) {}
    if (outPath != null) {
      try {
        await File(outPath).delete();
      } catch (_) {}
    }
  }
}
