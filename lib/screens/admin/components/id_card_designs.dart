import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/services/photo_store.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// The ID card designs a school can pick (schools.id_card_design).
/// 'classic' is free; the others are Premium (the database refuses them for
/// lower plans). Every design carries the same QR on the back: the student's
/// admission number, which is exactly what the attendance scanner reads.
class IdCardDesigns {
  static const String classic = 'classic';
  static const String confetti = 'confetti';
  static const String badge = 'badge';

  static const List<String> all = [classic, confetti, badge];

  static String label(String id) => switch (id) {
    confetti => 'Confetti',
    badge => 'Lanyard Badge',
    _ => 'Classic',
  };

  static String description(String id) => switch (id) {
    confetti => 'Bright and friendly: round photo, name band, playful shapes.',
    badge => 'Formal: side band, square photo, school band at the bottom.',
    _ => 'The standard Trideta card.',
  };

  static bool isPremium(String id) => id != classic;

  static String normalize(String? id) =>
      all.contains(id) ? id! : classic;
}

/// Everything a card shows, read once by the generator screen.
class IdCardData {
  final Map<String, dynamic> student;
  final String schoolName;
  final String schoolAddress;
  final String schoolPhone;
  final String schoolEmail;
  final String? logoUrl;
  final String session;
  final Color brand;

  /// 'Student' or 'Staff'.
  final String roleLabel;
  bool get isStaff => roleLabel.toLowerCase() == 'staff';

  const IdCardData({
    required this.student,
    required this.schoolName,
    required this.schoolAddress,
    required this.schoolPhone,
    required this.schoolEmail,
    required this.logoUrl,
    required this.session,
    required this.brand,
    this.roleLabel = 'Student',
  });

  String get firstName => student['first_name']?.toString() ?? '';
  String get lastName => student['last_name']?.toString() ?? '';
  String get admissionNo => student['admission_no']?.toString() ?? 'N/A';
  String? get passportUrl => student['passport_url']?.toString();
  String get classLevel => student['class_level']?.toString() ?? '';

  /// Long names are shortened so they fit on one or two lines.
  String get displayName {
    if ((firstName.length + lastName.length) > 18) {
      return "$firstName ${lastName.isNotEmpty ? '${lastName[0]}.' : ''}"
          .toUpperCase();
    }
    return "$firstName $lastName".toUpperCase();
  }
}

// Card size in logical pixels: CR80 proportions (54 x 86 mm).
const double kCardW = 300;
const double kCardH = 478;

const Color _ink = Color(0xFF1A1A2E);
const Color _sun = Color(0xFFFFD54F);

Widget _photo(String? url, {double iconSize = 60}) =>
    url != null && PhotoStore.isUsable(url)
    ? Image(image: PhotoStore.image(url),
        fit: BoxFit.cover,
        errorBuilder: (c, e, s) =>
            Icon(Icons.person, size: iconSize, color: Colors.grey),
      )
    : Icon(Icons.person, size: iconSize, color: Colors.grey);

Widget _logo(String? url, Color fallback, {double size = 28}) => SizedBox(
  width: size,
  height: size,
  child: url != null && PhotoStore.isUsable(url)
      ? Image(image: PhotoStore.image(url),
          fit: BoxFit.contain,
          errorBuilder: (c, e, s) =>
              Icon(Icons.school, color: fallback, size: size),
        )
      : Icon(Icons.school, color: fallback, size: size),
);

Widget _qr(String data, double size) => Container(
  padding: const EdgeInsets.all(8),
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(14),
    border: Border.all(color: Colors.grey.shade300, width: 1.5),
  ),
  child: QrImageView(
    data: data,
    version: QrVersions.auto,
    size: size,
    backgroundColor: Colors.white,
  ),
);

Widget _cardShell({required Widget child}) => Container(
  width: kCardW,
  height: kCardH,
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: Colors.grey.shade300, width: 1),
  ),
  clipBehavior: Clip.antiAlias,
  child: child,
);

// =============================================================================
// CONFETTI: white card, soft round shapes, stripes, round photo, name band.
// =============================================================================
class ConfettiFront extends StatelessWidget {
  final IdCardData d;
  const ConfettiFront(this.d, {super.key});

  @override
  Widget build(BuildContext context) {
    final tint = d.brand.withValues(alpha: 0.18);
    return _cardShell(
      child: Stack(
        children: [
          // Decoration.
          Positioned(top: -40, right: -40, child: _blob(120, tint)),
          Positioned(top: 150, right: -30, child: _blob(90, _sun.withValues(alpha: 0.7))),
          Positioned(bottom: -35, left: -35, child: _blob(100, _sun.withValues(alpha: 0.8))),
          Positioned(top: 18, left: 10, child: _Stripes(color: _ink, count: 4)),
          Positioned(bottom: 30, right: 14, child: _Stripes(color: _ink, count: 4)),
          Positioned(top: 120, left: 22, child: _star(16)),
          Positioned(top: 300, right: 30, child: _star(14)),
          Positioned(top: 74, right: 34, child: _cross(d.brand)),
          Positioned(bottom: 90, left: 20, child: _cross(d.brand)),
          Positioned(top: 196, left: 40, child: _ring(d.brand)),
          // Content.
          Positioned.fill(
            child: Column(
              children: [
                const SizedBox(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _logo(d.logoUrl, d.brand, size: 26),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 190),
                      child: Text(
                        d.schoolName.toUpperCase(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: _ink,
                          height: 1.15,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Container(
                  width: 136,
                  height: 136,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                    border: Border.all(color: _sun, width: 5),
                  ),
                  child: ClipOval(child: _photo(d.passportUrl)),
                ),
                const SizedBox(height: 20),
                Container(
                  width: double.infinity,
                  color: d.brand.withValues(alpha: 0.16),
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                  child: Column(
                    children: [
                      Text(
                        d.displayName,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: _ink,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        d.classLevel.isEmpty ? d.roleLabel : '${d.roleLabel} · ${d.classLevel}',
                        style: const TextStyle(fontSize: 13, color: _ink),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _infoLine('ID', d.admissionNo),
                const SizedBox(height: 3),
                if (d.session.isNotEmpty) _infoLine('Session', d.session),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ConfettiBack extends StatelessWidget {
  final IdCardData d;
  const ConfettiBack(this.d, {super.key});

  @override
  Widget build(BuildContext context) {
    final tint = d.brand.withValues(alpha: 0.18);
    return _cardShell(
      child: Stack(
        children: [
          Positioned(top: -30, left: -30, child: _blob(100, tint)),
          Positioned(top: 120, left: -40, child: _blob(80, _sun.withValues(alpha: 0.7))),
          Positioned(bottom: -70, right: -70, child: _blob(120, tint)),
          Positioned(top: 16, right: 12, child: _Stripes(color: _ink, count: 4)),
          Positioned(bottom: 26, left: 12, child: _Stripes(color: _ink, count: 4)),
          Positioned(top: 26, left: 40, child: _cross(d.brand)),
          Positioned(bottom: 70, right: 36, child: _cross(d.brand)),
          Positioned(top: 250, right: 18, child: _star(14)),
          Positioned(top: 210, left: 18, child: _star(12)),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 26),
              child: Column(
                children: [
                  const SizedBox(height: 32),
                  _logo(d.logoUrl, d.brand, size: 28),
                  const SizedBox(height: 6),
                  Text(
                    d.schoolName.toUpperCase(),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Rules of Use',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'This card belongs to the school. Carry it every school day. '
                    'If found, please return it to the school office.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 10.5, height: 1.45, color: _ink),
                  ),
                  const SizedBox(height: 16),
                  _qr(d.admissionNo, 104),
                  const SizedBox(height: 6),
                  const Text(
                    'Scan for attendance',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.black54,
                    ),
                  ),
                  const Spacer(),
                  if (d.schoolPhone.isNotEmpty)
                    Text(d.schoolPhone, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _ink)),
                  if (d.schoolEmail.isNotEmpty)
                    Text(d.schoolEmail, style: const TextStyle(fontSize: 10.5, color: _ink)),
                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _infoLine(String label, String value) => Text.rich(
  TextSpan(
    children: [
      TextSpan(text: '$label : ', style: const TextStyle(color: Colors.black54)),
      TextSpan(
        text: value,
        style: const TextStyle(fontWeight: FontWeight.w700, color: _ink),
      ),
    ],
  ),
  style: const TextStyle(fontSize: 12.5),
);

Widget _blob(double size, Color c) => Container(
  width: size,
  height: size,
  decoration: BoxDecoration(color: c, shape: BoxShape.circle),
);

Widget _star(double size) => Icon(Icons.star_rounded, color: _sun, size: size);

Widget _cross(Color brand) => Icon(
  Icons.close_rounded,
  color: brand.withValues(alpha: 0.55),
  size: 24,
);

Widget _ring(Color brand) => Container(
  width: 30,
  height: 30,
  decoration: BoxDecoration(
    shape: BoxShape.circle,
    border: Border.all(color: _ink, width: 2.5),
  ),
);

/// A few parallel diagonal lines.
class _Stripes extends StatelessWidget {
  final Color color;
  final int count;
  const _Stripes({required this.color, required this.count});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 46,
    height: 46,
    child: CustomPaint(painter: _StripesPainter(color, count)),
  );
}

class _StripesPainter extends CustomPainter {
  final Color color;
  final int count;
  _StripesPainter(this.color, this.count);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < count; i++) {
      final o = i * 9.0;
      canvas.drawLine(Offset(o, size.height), Offset(size.width, o), p);
    }
  }

  @override
  bool shouldRepaint(covariant _StripesPainter old) =>
      old.color != color || old.count != count;
}

// =============================================================================
// LANYARD BADGE: side band with the role, square photo, school band below.
// =============================================================================
class BadgeFront extends StatelessWidget {
  final IdCardData d;
  const BadgeFront(this.d, {super.key});

  @override
  Widget build(BuildContext context) {
    return _cardShell(
      child: Column(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Side band with the role, written upwards.
                Container(
                  width: 62,
                  margin: const EdgeInsets.only(left: 22),
                  color: d.brand,
                  child: Center(
                    child: RotatedBox(
                      quarterTurns: 3,
                      child: Text(
                        d.roleLabel.toUpperCase(),
                        maxLines: 1,
                        softWrap: false,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 34,
                          fontWeight: FontWeight.w300,
                          letterSpacing: 6,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Lanyard slot (punch guide).
                        Center(
                          child: Container(
                            width: 64,
                            height: 12,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: Colors.grey.shade400, width: 1.2),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Container(
                          width: double.infinity,
                          height: 176,
                          decoration: BoxDecoration(
                            border: Border.all(color: d.brand, width: 2.5),
                          ),
                          child: _photo(d.passportUrl),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          d.displayName,
                          maxLines: 2,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: _ink,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 6),
                        _badgeLine('ID: ${d.admissionNo}'),
                        if (d.classLevel.isNotEmpty) _badgeLine('${d.isStaff ? 'ROLE' : 'CLASS'}: ${d.classLevel.toUpperCase()}'),
                        if (d.session.isNotEmpty) _badgeLine('SESSION: ${d.session}'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          _BadgeSchoolBand(d),
        ],
      ),
    );
  }
}

Widget _badgeLine(String t) => Padding(
  padding: const EdgeInsets.only(top: 1.5),
  child: Text(
    t,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(fontSize: 11.5, color: _ink, letterSpacing: 0.3),
  ),
);

class _BadgeSchoolBand extends StatelessWidget {
  final IdCardData d;
  const _BadgeSchoolBand(this.d);

  @override
  Widget build(BuildContext context) => Container(
    height: 92,
    width: double.infinity,
    color: d.brand,
    padding: const EdgeInsets.symmetric(horizontal: 18),
    child: Row(
      children: [
        Container(
          width: 44,
          height: 44,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
          ),
          child: _logo(d.logoUrl, d.brand, size: 36),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                d.schoolName.toUpperCase(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
              if (d.schoolAddress.isNotEmpty)
                Text(
                  d.schoolAddress.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 8.5,
                    letterSpacing: 0.3,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class BadgeBack extends StatelessWidget {
  final IdCardData d;
  const BadgeBack(this.d, {super.key});

  @override
  Widget build(BuildContext context) {
    return _cardShell(
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 12),
              child: Column(
                children: [
                  Container(
                    width: 64,
                    height: 12,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.grey.shade400, width: 1.2),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Container(height: 4, width: 40, color: d.brand),
                  const SizedBox(height: 10),
                  Text(
                    d.displayName,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _qr(d.admissionNo, 132),
                  const SizedBox(height: 6),
                  Text(
                    'SCAN FOR ATTENDANCE · ${d.admissionNo}',
                    style: const TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: Colors.black54,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const Spacer(),
                  const Text(
                    'This card is the property of the school and must be '
                    'carried at all times. If found, please return it to the '
                    'school office.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 9.5, height: 1.4, color: _ink),
                  ),
                  const SizedBox(height: 8),
                  if (d.schoolPhone.isNotEmpty || d.schoolEmail.isNotEmpty)
                    Text(
                      [d.schoolPhone, d.schoolEmail]
                          .where((s) => s.isNotEmpty)
                          .join('  ·  '),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                      ),
                    ),
                ],
              ),
            ),
          ),
          Container(height: 26, width: double.infinity, color: d.brand),
        ],
      ),
    );
  }
}
