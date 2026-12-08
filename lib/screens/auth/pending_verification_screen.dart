import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/screens/auth/login_screen.dart';
import 'package:trideta_v2/services/auth_service.dart';

/// Shown to the staff of a school that Trideta has not verified yet.
/// The school admin takes a live photo here (camera only, no gallery);
/// Trideta reviews it and approves or rejects the school.
class PendingVerificationScreen extends StatefulWidget {
  final String schoolId;
  final bool isSchoolAdmin;

  const PendingVerificationScreen({
    super.key,
    required this.schoolId,
    required this.isSchoolAdmin,
  });

  /// 'approved', 'pending_review' or 'rejected'. If it can't be read (no
  /// internet, or an older database), the app lets the user through: the
  /// database still refuses a pending school's changes.
  static Future<String> statusOf(String schoolId) async {
    try {
      final s = await Supabase.instance.client
          .from('schools')
          .select('verification_status')
          .eq('id', schoolId)
          .maybeSingle()
          .timeout(const Duration(seconds: 12));
      return (s?['verification_status'] ?? 'approved').toString();
    } catch (_) {
      return 'approved';
    }
  }

  @override
  State<PendingVerificationScreen> createState() =>
      _PendingVerificationScreenState();
}

class _PendingVerificationScreenState extends State<PendingVerificationScreen> {
  final _supabase = Supabase.instance.client;
  bool _loading = true;
  bool _sending = false;
  String _status = 'pending_review';
  String? _reason;
  String _schoolName = 'Your school';
  bool _photoSent = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final s = await _supabase
          .from('schools')
          .select(
            'name, verification_status, rejection_reason, verification_submitted_at',
          )
          .eq('id', widget.schoolId)
          .single();
      if (!mounted) return;
      _schoolName = (s['name'] ?? _schoolName).toString();
      _status = (s['verification_status'] ?? 'approved').toString();
      _reason = s['rejection_reason']?.toString();
      _photoSent = s['verification_submitted_at'] != null;
      if (_status == 'approved') {
        // Approved: start again from the login routing (setup wizard next).
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const LoginScreen()),
        );
        return;
      }
    } catch (_) {
      _snack('Could not check your school. Check your connection.');
    }
    if (mounted) setState(() => _loading = false);
  }

  void _snack(String msg, {Color? color}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: color),
    );
  }

  Future<void> _takePhoto() async {
    final Uint8List? raw = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(builder: (_) => const _LiveCameraScreen()),
    );
    if (raw == null || !mounted) return;

    setState(() => _sending = true);
    try {
      final jpg = _compress(raw);
      final path =
          '${widget.schoolId}/${DateTime.now().millisecondsSinceEpoch}.jpg';
      await _supabase.storage
          .from('school_verification')
          .uploadBinary(
            path,
            jpg,
            fileOptions: const FileOptions(contentType: 'image/jpeg'),
          )
          .timeout(const Duration(seconds: 60));
      await _supabase.rpc(
        'submit_school_verification',
        params: {'p_photo_path': path},
      );
      _snack(
        'Photo sent. Trideta will review your school shortly.',
        color: Colors.green,
      );
      await _load();
    } on PostgrestException catch (e) {
      _snack(e.message, color: Colors.red);
    } on StorageException catch (e) {
      _snack('The photo could not be uploaded: ${e.message}', color: Colors.red);
    } catch (_) {
      _snack(
        'The photo could not be sent. Check your connection and try again.',
        color: Colors.red,
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// At most 900 px on the long side, JPEG quality 72 (about 100–200 KB).
  Uint8List _compress(Uint8List raw) {
    final decoded = img.decodeImage(raw);
    if (decoded == null) return raw;
    final fixed = img.bakeOrientation(decoded);
    final longSide = fixed.width > fixed.height ? fixed.width : fixed.height;
    final resized = longSide > 900
        ? img.copyResize(
            fixed,
            width: fixed.width >= fixed.height ? 900 : null,
            height: fixed.height > fixed.width ? 900 : null,
          )
        : fixed;
    return Uint8List.fromList(img.encodeJpg(resized, quality: 72));
  }

  Future<void> _logout() async {
    await AuthService().logout();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).primaryColor;
    final grey = Colors.grey.shade600;
    final rejected = _status == 'rejected';
    final needsPhoto = rejected || !_photoSent;

    return Scaffold(
      appBar: AppBar(
        title: const Text('School verification'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            tooltip: 'Check again',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'Log out',
            onPressed: _logout,
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ListView(
                  padding: const EdgeInsets.all(24),
                  shrinkWrap: true,
                  children: [
                    Icon(
                      rejected
                          ? Icons.error_outline_rounded
                          : needsPhoto
                              ? Icons.photo_camera_front_rounded
                              : Icons.hourglass_top_rounded,
                      size: 64,
                      color: rejected ? Colors.red : primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      rejected
                          ? 'We could not verify $_schoolName'
                          : needsPhoto
                              ? 'Verify $_schoolName'
                              : '$_schoolName is waiting for review',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (rejected && (_reason ?? '').isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'Reason: $_reason',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    Text(
                      !widget.isSchoolAdmin
                          ? 'Your school is not verified yet. Please ask your school admin to finish the verification.'
                          : rejected
                              ? 'Please take a new live photo of yourself at the school (for example at the gate or signboard) and send it again.'
                              : needsPhoto
                                  ? 'To keep parents and children safe, Trideta checks every new school. Take a live photo of yourself at the school, for example at the gate or in front of the signboard. Gallery photos are not accepted.'
                                  : 'Thank you. Trideta is reviewing your school. You will get a notification as soon as it is approved, then you can set up classes, fees and staff.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: grey, height: 1.45),
                    ),
                    const SizedBox(height: 24),
                    if (widget.isSchoolAdmin)
                      FilledButton.icon(
                        onPressed: _sending ? null : _takePhoto,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: _sending
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.photo_camera_rounded),
                        label: Text(
                          _sending
                              ? 'Sending...'
                              : needsPhoto
                                  ? 'Take live photo'
                                  : 'Take a new photo',
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Camera preview with a single capture button. No gallery option.
class _LiveCameraScreen extends StatefulWidget {
  const _LiveCameraScreen();

  @override
  State<_LiveCameraScreen> createState() => _LiveCameraScreenState();
}

class _LiveCameraScreenState extends State<_LiveCameraScreen> {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  int _index = 0;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        setState(() => _error = 'No camera was found on this device.');
        return;
      }
      // Front camera first (a selfie at the school), switchable.
      final front = _cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      _index = front >= 0 ? front : 0;
      await _open();
    } catch (e) {
      setState(
        () => _error =
            'The camera could not be opened. Please allow camera access and try again.',
      );
    }
  }

  Future<void> _open() async {
    final old = _controller;
    _controller = null;
    if (mounted) setState(() {});
    await old?.dispose();
    final c = CameraController(
      _cameras[_index],
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );
    await c.initialize();
    if (!mounted) {
      await c.dispose();
      return;
    }
    setState(() => _controller = c);
  }

  Future<void> _capture() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized || _busy) return;
    setState(() => _busy = true);
    try {
      final shot = await c.takePicture();
      final bytes = await shot.readAsBytes();
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Use this photo?'),
          content: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(bytes, fit: BoxFit.contain),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Retake'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Send'),
            ),
          ],
        ),
      );
      if (ok == true && mounted) Navigator.pop(context, bytes);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not take the photo. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Live photo'),
        actions: [
          if (_cameras.length > 1)
            IconButton(
              tooltip: 'Switch camera',
              onPressed: _busy
                  ? null
                  : () {
                      _index = (_index + 1) % _cameras.length;
                      _open();
                    },
              icon: const Icon(Icons.cameraswitch_rounded),
            ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            )
          : c == null || !c.value.isInitialized
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    Expanded(child: Center(child: CameraPreview(c))),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: GestureDetector(
                        onTap: _capture,
                        child: Container(
                          width: 74,
                          height: 74,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 4),
                            color: _busy ? Colors.grey : Colors.white24,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
