import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Passport photo background removal.
///
/// Goes through the `remove-background` Edge Function, which holds the
/// remove.bg key as a Supabase secret, so no key ships in the app.
/// Returns the cut-out PNG bytes, or null if it failed for any reason (no
/// credits, offline, not allowed); callers then keep the original photo.
Future<Uint8List?> removePhotoBackground(Uint8List photo) async {
  try {
    final res = await Supabase.instance.client.functions.invoke(
      'remove-background',
      body: photo,
    );
    final data = res.data;
    if (data is Uint8List && data.isNotEmpty) return data;
    if (data is List<int> && data.isNotEmpty) return Uint8List.fromList(data);
    debugPrint('Background removal returned no image (${res.status}).');
    return null;
  } catch (e) {
    debugPrint('Background removal failed: $e');
    return null;
  }
}
