import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/supabase_config.dart';

/// Trideta only: copies the photos schools use from the old Supabase buckets
/// to Cloudflare R2, in batches, through the 'photo-storage' function. Each
/// copy is read back and checked by size and SHA-256. Nothing in the database
/// changes and no file is deleted; it can be stopped and run again any time
/// (it carries on where it stopped).
class PhotoMigrationDialog extends StatefulWidget {
  const PhotoMigrationDialog({super.key});

  @override
  State<PhotoMigrationDialog> createState() => _PhotoMigrationDialogState();
}

class _PhotoMigrationDialogState extends State<PhotoMigrationDialog> {
  bool _running = false;
  bool _stop = false;
  bool _done = false;
  int _copied = 0;
  final List<String> _failed = [];
  String? _error;

  Future<void> _run() async {
    setState(() {
      _running = true;
      _stop = false;
      _error = null;
    });
    final client = Supabase.instance.client;
    final endpoint =
        '${Uri.parse(client.rest.url).replace(path: '/functions/v1/photo-storage')}?action=migrate&limit=20';
    var emptyRounds = 0;
    try {
      while (!_stop && mounted) {
        final token = client.auth.currentSession?.accessToken;
        if (token == null) throw 'Please sign in again.';
        final res = await http
            .post(
              Uri.parse(endpoint),
              headers: {
                'Authorization': 'Bearer $token',
                'apikey': supabaseAnonKey,
              },
            )
            .timeout(const Duration(seconds: 150));
        if (res.statusCode != 200) {
          String msg = 'Error ${res.statusCode}';
          try {
            msg = (jsonDecode(res.body) as Map)['error']?.toString() ?? msg;
          } catch (_) {}
          throw msg;
        }
        final data = jsonDecode(res.body) as Map;
        final copied = (data['copied'] as num?)?.toInt() ?? 0;
        final batch = (data['batch'] as num?)?.toInt() ?? 0;
        final failed = (data['failed'] as List?) ?? [];
        setState(() {
          _copied += copied;
          for (final f in failed) {
            _failed.add('${f['url']}: ${f['why']}');
          }
        });
        if (batch == 0) {
          setState(() => _done = true);
          break;
        }
        // A batch where everything failed: stop instead of looping on it.
        if (copied == 0) {
          emptyRounds++;
          if (emptyRounds >= 2) {
            throw 'Some photos keep failing. See the list below.';
          }
        } else {
          emptyRounds = 0;
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Copy photos to R2'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Copies every photo in use (students, staff, logos) to Cloudflare R2 and checks each copy. '
              'The app keeps using the old photos until Trideta switches over, so users notice nothing.',
            ),
            const SizedBox(height: 16),
            if (_running) const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(
              _done
                  ? 'Done. $_copied photos copied in this run.'
                  : 'Copied in this run: $_copied',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
            if (_failed.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Not copied (${_failed.length}):',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 140),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final f in _failed)
                      Text(f, style: const TextStyle(fontSize: 11)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (_running)
          TextButton(
            onPressed: () => setState(() => _stop = true),
            child: const Text('Stop after this batch'),
          )
        else ...[
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          if (!_done)
            FilledButton(
              onPressed: _run,
              child: Text(_copied > 0 || _error != null ? 'Continue' : 'Start'),
            ),
        ],
      ],
    );
  }
}
