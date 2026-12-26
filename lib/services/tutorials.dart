import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// One tutorial video.
///
/// The videos and their list (`tutorials.json`) are files on the "tutorials"
/// GitHub release, not in Supabase, so watching them never touches the
/// database or its download allowance. New videos appear in the app as soon as
/// the list on the release is updated (no app update needed).
class Tutorial {
  final String id;
  final String role; // admin | teacher | bursar | parent
  final String title;
  final String summary;
  final int seconds;
  final int bytes;
  final String file; // e.g. teacher-scores-v1.mp4 (a new name for every new cut)

  const Tutorial({
    required this.id,
    required this.role,
    required this.title,
    required this.summary,
    required this.seconds,
    required this.bytes,
    required this.file,
  });

  String get url => file.startsWith('http') ? file : '${TutorialCatalog.base}$file';

  String get length {
    final m = seconds ~/ 60, s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  /// A still picture from the video, shown in the list
  /// (`teacher-scores-v1.mp4` -> `teacher-scores-v1-preview.webp`), or null
  /// for a video given by full address.
  String? get previewName =>
      file.startsWith('http') || !file.endsWith('.mp4') ? null : '${file.substring(0, file.length - 4)}-preview.webp';

  String get sizeLabel => bytes >= 1000000 ? '${(bytes / 1000000).toStringAsFixed(1)} MB' : '${(bytes / 1000).round()} KB';

  static Tutorial? fromJson(Map<String, dynamic> j) {
    try {
      return Tutorial(
        id: j['id'] as String,
        role: j['role'] as String,
        title: j['title'] as String,
        summary: (j['summary'] ?? '') as String,
        seconds: (j['seconds'] as num).toInt(),
        bytes: (j['bytes'] as num).toInt(),
        file: j['file'] as String,
      );
    } catch (_) {
      return null; // skip a bad entry rather than losing the whole list
    }
  }
}

class TutorialCatalog {
  static const base = 'https://github.com/devessaiy/trideta-web/releases/download/tutorials/';
  static const _listUrl = '${base}tutorials.json';

  /// Shown when the list can't be fetched and none was saved before (and on
  /// the website, where the browser can't read GitHub's list).
  static const builtIn = <Tutorial>[
    Tutorial(
      id: 'teacher-scores',
      role: 'teacher',
      title: 'How to enter scores',
      summary: 'Pick the class and subject, type the scores, and save. Works without internet too.',
      seconds: 102,
      bytes: 4020000,
      file: 'teacher-scores-v1.mp4',
    ),
    Tutorial(
      id: 'teacher-attendance',
      role: 'teacher',
      title: 'How to take attendance',
      summary: 'Mark each pupil, or scan their ID card, then save.',
      seconds: 74,
      bytes: 2800000,
      file: 'teacher-attendance-v1.mp4',
    ),
    Tutorial(
      id: 'teacher-behaviour',
      role: 'teacher',
      title: 'Behaviour and remarks',
      summary: 'Rate each pupil from 1 to 5 and write your remark for the report card.',
      seconds: 72,
      bytes: 2800000,
      file: 'teacher-behaviour-v1.mp4',
    ),
    Tutorial(
      id: 'teacher-lesson-notes',
      role: 'teacher',
      title: 'Lesson notes and quizzes',
      summary: 'Send a lesson note for approval, then check the quiz questions made from it.',
      seconds: 106,
      bytes: 4030000,
      file: 'teacher-lesson-notes-v1.mp4',
    ),
    Tutorial(
      id: 'parent-results',
      role: 'parent',
      title: 'Your child\'s results',
      summary: 'See attendance, subject grades and report sheets for each child.',
      seconds: 71,
      bytes: 2762323,
      file: 'parent-results-v1.mp4',
    ),
    Tutorial(
      id: 'parent-fees',
      role: 'parent',
      title: 'Fees and receipts',
      summary: 'Check what is owed, see every payment, and share a receipt.',
      seconds: 66,
      bytes: 2566547,
      file: 'parent-fees-v1.mp4',
    ),
    Tutorial(
      id: 'parent-profiles',
      role: 'parent',
      title: 'Family profiles and PINs',
      summary: 'Set a PIN for you and each child, switch profiles, and recover a forgotten PIN.',
      seconds: 77,
      bytes: 2846157,
      file: 'parent-profiles-v1.mp4',
    ),
    Tutorial(
      id: 'parent-quiz',
      role: 'parent',
      title: 'Practice quizzes',
      summary: 'How your child practises with quizzes, and the weekly quiz stars.',
      seconds: 78,
      bytes: 2822103,
      file: 'parent-quiz-v1.mp4',
    ),
    Tutorial(
      id: 'admin-students',
      role: 'admin',
      title: 'Admit a new student',
      summary: 'Add a student, their class and their parent\'s login. Brothers and sisters are linked.',
      seconds: 65,
      bytes: 2636628,
      file: 'admin-students-v1.mp4',
    ),
    Tutorial(
      id: 'admin-staff',
      role: 'admin',
      title: 'Add a staff member',
      summary: 'Add a teacher, bursar or principal, and the email and password they sign in with.',
      seconds: 60,
      bytes: 2247858,
      file: 'admin-staff-v1.mp4',
    ),
    Tutorial(
      id: 'admin-results',
      role: 'admin',
      title: 'Publish results',
      summary: 'Check the broadsheet, compute and publish, then print the report cards.',
      seconds: 67,
      bytes: 2832185,
      file: 'admin-results-v1.mp4',
    ),
    Tutorial(
      id: 'admin-lesson-notes',
      role: 'admin',
      title: 'Approve lesson notes',
      summary: 'Read teachers\' lesson notes, then approve them or return them with a comment.',
      seconds: 62,
      bytes: 2723024,
      file: 'admin-lesson-notes-v1.mp4',
    ),
    Tutorial(
      id: 'admin-alerts',
      role: 'admin',
      title: 'Send an alert',
      summary: 'Send a notice to parents, teachers or the website, and remind parents who owe.',
      seconds: 62,
      bytes: 2526321,
      file: 'admin-alerts-v1.mp4',
    ),
  ];

  static Future<File> _savedList() async => File('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}tutorials.json');

  static List<Tutorial> _parse(String body) {
    final j = jsonDecode(body) as Map<String, dynamic>;
    return [
      for (final v in (j['videos'] as List)) ?Tutorial.fromJson(Map<String, dynamic>.from(v as Map)),
    ];
  }

  /// The newest list: from the release, else the copy saved last time, else
  /// the one built into the app.
  static Future<List<Tutorial>> load() async {
    if (kIsWeb) return builtIn;
    try {
      final res = await http.get(Uri.parse(_listUrl)).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final list = _parse(res.body);
        if (list.isNotEmpty) {
          unawaited((await _savedList()).writeAsString(res.body).catchError((_) => File('')));
          return list;
        }
      }
    } catch (_) {
      // offline or GitHub unreachable: fall through to the saved copy
    }
    try {
      final f = await _savedList();
      if (await f.exists()) {
        final list = _parse(await f.readAsString());
        if (list.isNotEmpty) return list;
      }
    } catch (_) {}
    return builtIn;
  }
}

/// Keeps watched videos on the phone so a second viewing costs no data.
///
/// A video is written to `<file>.part` and renamed only when every byte has
/// arrived, so a half download is never played as a whole one. Older cuts of
/// the same tutorial are deleted when a new one is saved.
class TutorialCache {
  static Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}tutorials');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<File> fileFor(Tutorial t) async => File('${(await _dir()).path}${Platform.pathSeparator}${t.file}');

  static Future<File?> saved(Tutorial t) async {
    if (kIsWeb) return null;
    final f = await fileFor(t);
    return await f.exists() ? f : null;
  }

  static Future<Set<String>> savedFiles() async {
    if (kIsWeb) return {};
    try {
      return {
        await for (final e in (await _dir()).list())
          if (e is File && !e.path.endsWith('.part')) e.uri.pathSegments.last,
      };
    } catch (_) {
      return {};
    }
  }

  /// Downloads [t], reporting progress from 0 to 1 (null while the size is
  /// unknown). Throws if it fails; [cancel] stops it.
  static Future<File> download(Tutorial t, {void Function(double?)? onProgress, Completer<void>? cancel}) async {
    final target = await fileFor(t);
    final part = File('${target.path}.part');
    final client = http.Client();
    IOSink? sink;
    try {
      final res = await client.send(http.Request('GET', Uri.parse(t.url))).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw HttpException('The video could not be downloaded (${res.statusCode}).');
      final total = res.contentLength;
      var received = 0;
      sink = part.openWrite();
      final done = Completer<void>();
      late StreamSubscription<List<int>> sub;
      Timer? stall;
      void resetStall() {
        stall?.cancel();
        stall = Timer(const Duration(seconds: 40), () {
          if (!done.isCompleted) done.completeError(const SocketException('The connection stopped.'));
        });
      }

      resetStall();
      sub = res.stream.listen(
        (chunk) {
          sink!.add(chunk);
          received += chunk.length;
          resetStall();
          onProgress?.call(total == null || total == 0 ? null : (received / total).clamp(0.0, 1.0));
        },
        onError: (Object e) {
          if (!done.isCompleted) done.completeError(e);
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
        cancelOnError: true,
      );
      cancel?.future.then((_) {
        if (!done.isCompleted) done.completeError(const _Cancelled());
      });
      try {
        await done.future;
      } finally {
        stall?.cancel();
        await sub.cancel();
        await sink.flush();
        await sink.close();
        sink = null;
      }
      if (total != null && total > 0 && received != total) throw const SocketException('The download was cut short.');
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
      unawaited(_removeOlderCuts(t));
      return target;
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {}
      rethrow;
    } finally {
      client.close();
    }
  }

  static bool isCancel(Object e) => e is _Cancelled;

  static Future<void> _removeOlderCuts(Tutorial t) async {
    try {
      await for (final e in (await _dir()).list()) {
        final name = e.uri.pathSegments.last;
        if (e is File && name != t.file && RegExp('^${RegExp.escape(t.id)}-v[0-9]+\\.mp4(\\.part)?\$').hasMatch(name)) await e.delete();
      }
    } catch (_) {}
  }
}

/// Finds the preview picture for a video. Previews of the videos that came
/// with the app are inside the app, so they use no data at all. A newer
/// video's preview is fetched once from the tutorials release (a few KB) and
/// kept on the phone. With none, the list shows its plain play icon.
class TutorialPreview {
  static final Map<String, Future<TutorialPreviewSource?>> _memo = {};

  static Future<TutorialPreviewSource?> find(Tutorial t) {
    final name = t.previewName;
    if (name == null) return Future.value(null);
    return _memo.putIfAbsent(name, () => _find(name));
  }

  static Future<TutorialPreviewSource?> _find(String name) async {
    try {
      await rootBundle.load('assets/tutorials/$name');
      return TutorialPreviewSource.asset('assets/tutorials/$name');
    } catch (_) {}
    if (kIsWeb) return null;
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}tutorial_previews');
      if (!await dir.exists()) await dir.create(recursive: true);
      final f = File('${dir.path}${Platform.pathSeparator}$name');
      if (await f.exists() && await f.length() > 0) return TutorialPreviewSource.file(f);
      final res = await http.get(Uri.parse('${TutorialCatalog.base}$name')).timeout(const Duration(seconds: 12));
      // Previews are small; anything large is not one, so it is not kept.
      if (res.statusCode != 200 || res.bodyBytes.isEmpty || res.bodyBytes.length > 300000) return null;
      await f.writeAsBytes(res.bodyBytes, flush: true);
      return TutorialPreviewSource.file(f);
    } catch (_) {
      _memo.remove(name); // try again next time the list opens
      return null;
    }
  }
}

class TutorialPreviewSource {
  final String? asset;
  final File? file;
  const TutorialPreviewSource.asset(String this.asset) : file = null;
  const TutorialPreviewSource.file(File this.file) : asset = null;
}

class _Cancelled implements Exception {
  const _Cancelled();
}
