import 'package:pdf/widgets.dart' as pw;
import 'package:trideta_v2/services/photo_store.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'report_designs.dart';

/// One part of a subject's score, as the school's result method defines it.
class ReportPart {
  final String key; // ca_attendance, ca_assignment, ca_midterm or exam_score
  final String label;
  final num max;
  const ReportPart(this.key, this.label, this.max);

  static const standard = [
    ReportPart('ca_attendance', 'Attendance', 5),
    ReportPart('ca_assignment', 'Assignment', 10),
    ReportPart('ca_midterm', 'Mid-Term', 25),
    ReportPart('exam_score', 'Exam', 60),
  ];

  static List<ReportPart> fromJson(dynamic parts) {
    if (parts is! List || parts.isEmpty) return standard;
    final out = <ReportPart>[];
    for (final p in parts) {
      if (p is! Map) continue;
      final key = (p['key'] ?? '').toString();
      final max = p['max'] is num ? p['max'] as num : 0;
      if (key.isEmpty || max <= 0) continue;
      out.add(ReportPart(key, (p['label'] ?? key).toString(), max));
    }
    return out.isEmpty ? standard : out;
  }
}

class ReportSubject {
  final String name;
  final Map<String, num?> parts;
  final num? total;
  final String? grade;
  final String? remark;

  const ReportSubject({
    required this.name,
    required this.parts,
    this.total,
    this.grade,
    this.remark,
  });

  /// Sum of the continuous-assessment parts (everything except the exam), or
  /// null when none was entered.
  num? get caTotal {
    num sum = 0;
    var any = false;
    parts.forEach((k, v) {
      if (k != 'exam_score' && v != null) {
        sum += v;
        any = true;
      }
    });
    return any ? sum : null;
  }

  num? get exam => parts['exam_score'];
}

/// Everything a report sheet shows, loaded once and handed to a design.
class ReportCardData {
  final String schoolName;
  final String? schoolAddress;
  final String? schoolPhone;
  final String? brandColorHex;
  final pw.ImageProvider? logo;
  final pw.ImageProvider? photo;

  final String studentName;
  final String admissionNo;
  final String className;
  final String session;
  final String term;
  final String headTitle;

  final int? position;
  final String positionSuffix;
  final int classTotal;
  final num? average;
  final num? totalScore;

  final String? teacherRemark;
  final String? principalRemark;
  final Map<String, int?> traits;
  final List<ReportSubject> subjects;
  final List<ReportPart> parts;

  const ReportCardData({
    required this.schoolName,
    this.schoolAddress,
    this.schoolPhone,
    this.brandColorHex,
    this.logo,
    this.photo,
    required this.studentName,
    required this.admissionNo,
    required this.className,
    required this.session,
    required this.term,
    required this.headTitle,
    this.position,
    this.positionSuffix = '',
    this.classTotal = 0,
    this.average,
    this.totalScore,
    this.teacherRemark,
    this.principalRemark,
    this.traits = const {},
    this.subjects = const [],
    this.parts = ReportPart.standard,
  });

  static const traitLabels = {
    'punctuality': 'Punctuality',
    'neatness': 'Neatness',
    'honesty': 'Honesty',
    'peer_relationship': 'Peer Relationship',
    'manual_dexterity': 'Manual Dexterity',
  };

  /// "3rd of 28", or "N/A" before positions are published.
  String get positionText {
    if (position == null || position! <= 0) return 'N/A';
    final of = classTotal > 0 ? ' of $classTotal' : '';
    return '$position$positionSuffix$of';
  }

  String get averageText =>
      average == null ? 'N/A' : '${average!.toStringAsFixed(1)}%';

  /// Who writes the head's remark for a class: "Headmaster" for creche,
  /// nursery and primary classes, "Principal" for secondary (JSS, SS, JAISS).
  ///
  /// Schools name classes freely, so this reads the name:
  ///  - Principal: JSS / JAISS / SSS / SS 1 / "Senior" / "Junior" /
  ///    "Secondary", and Basic 7 to 9 (junior secondary).
  ///  - Headmaster: Primary, Nursery (also misspelt, like "Nusury"),
  ///    Creche, KG, Kindergarten, Pre-school, Playgroup, Reception,
  ///    Basic 1 to 6, and "Class 3" style names.
  ///  - Anything else (an Islamiyya or a named class): Principal, as before.
  /// The same rule is used where the remarks are typed and on the report
  /// card, so the two always match.
  static String headTitleFor(String className) =>
      isPrimaryClass(className) ? 'Headmaster' : 'Principal';

  static bool isPrimaryClass(String className) {
    final c = className.toLowerCase().trim();
    final basic = RegExp(r'\bbasic').hasMatch(c);
    if (basic) {
      final upper = RegExp(r'\b(7|8|9|seven|eight|nine)\b|basic\s*[789]').hasMatch(c);
      return !upper;
    }
    final secondary = c.contains('jss') ||
        c.contains('jaiss') ||
        c.contains('sss') ||
        RegExp(r'\bs{2,3}(\b|\d)').hasMatch(c) ||
        c.contains('senior') ||
        c.contains('junior') ||
        c.contains('secondary');
    if (secondary) return false;
    return c.contains('primary') ||
        RegExp(r'\bnu[rs]').hasMatch(c) ||
        c.contains('creche') ||
        c.contains('crèche') ||
        RegExp(r'\bkg').hasMatch(c) ||
        c.contains('kinder') ||
        RegExp(r'\bpre').hasMatch(c) ||
        c.contains('playgroup') ||
        c.contains('play group') ||
        c.contains('reception') ||
        RegExp(r'\bclass\s*\d').hasMatch(c);
  }

  /// Loads one student's report and the design chosen for their class.
  static Future<(ReportCardData, String)> fetch({
    required SupabaseClient supabase,
    required String studentId,
    required String schoolId,
    required String session,
    required String term,
    required String className,
    required String studentName,
    required String admissionNo,
  }) async {
    final school = await supabase
        .from('schools')
        .select('name, address, contact_phone, logo_url, brand_color, report_designs')
        .eq('id', schoolId)
        .single();

    final result = await supabase
        .from('term_results')
        .select()
        .eq('student_id', studentId)
        .eq('academic_session', session)
        .eq('term', term)
        .maybeSingle();

    final scores = await supabase
        .from('exam_scores')
        .select()
        .eq('student_id', studentId)
        .eq('academic_session', session)
        .eq('term', term)
        .order('subject_name', ascending: true);

    final affective = await supabase
        .from('affective_traits')
        .select()
        .eq('student_id', studentId)
        .eq('academic_session', session)
        .eq('term', term)
        .maybeSingle();

    final student = await supabase
        .from('students')
        .select('id, passport_url, class_id')
        .eq('id', studentId)
        .single();

    // "Position x of N": N is the number of students ranked with this student
    // that term (the same list the position came from). Asked of the server,
    // because a parent can't see the rest of the class.
    var classTotal = 0;
    final classId = result?['class_id'] ?? student['class_id'];
    try {
      final ranked = await supabase.rpc('class_ranked_count', params: {
        'p_student_id': studentId,
        'p_session': session,
        'p_term': term,
      });
      if (ranked is num) classTotal = ranked.toInt();
    } catch (_) {}
    try {
      if (classTotal == 0 && classId != null) {
        final ranked = await supabase
            .from('term_results')
            .select('id')
            .eq('school_id', schoolId)
            .eq('class_id', classId)
            .eq('academic_session', session)
            .eq('term', term);
        classTotal = ranked.length;
      }
      if (classTotal == 0) {
        final inClass = await supabase
            .from('students')
            .select('id')
            .eq('school_id', schoolId)
            .eq('class_level', className);
        classTotal = inClass.length;
      }
    } catch (_) {}

    var parts = ReportPart.standard;
    try {
      parts = ReportPart.fromJson(
        await supabase.rpc('school_result_parts', params: {'p_school_id': schoolId}),
      );
    } catch (_) {}

    // A Premium design only applies while the school's plan includes it.
    var design = ReportDesigns.forClass(school['report_designs'], classId?.toString());
    if (design != ReportDesigns.classic) {
      try {
        final allowed = await supabase.rpc(
          'school_has_feature',
          params: {'p_school_id': schoolId, 'p_feature': 'report_designs'},
        );
        if (allowed != true) design = ReportDesigns.classic;
      } catch (_) {
        design = ReportDesigns.classic;
      }
    }

    pw.ImageProvider? logo;
    if ((school['logo_url'] ?? '').toString().isNotEmpty) {
      try {
        logo = await PhotoStore.pdfImage(school['logo_url']);
      } catch (_) {}
    }
    pw.ImageProvider? photo;
    if ((student['passport_url'] ?? '').toString().isNotEmpty) {
      try {
        photo = await PhotoStore.pdfImage(student['passport_url']);
      } catch (_) {}
    }

    int? asInt(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

    final data = ReportCardData(
      schoolName: (school['name'] ?? 'Our School').toString(),
      schoolAddress: school['address']?.toString(),
      schoolPhone: school['contact_phone']?.toString(),
      brandColorHex: school['brand_color']?.toString(),
      logo: logo,
      photo: photo,
      studentName: studentName,
      admissionNo: admissionNo,
      className: className,
      session: session,
      term: term,
      headTitle: headTitleFor(className),
      position: asInt(result?['position']),
      positionSuffix: (result?['position_suffix'] ?? '').toString(),
      classTotal: classTotal,
      average: result?['average_score'] as num?,
      totalScore: result?['total_score'] as num?,
      teacherRemark: affective?['class_teacher_remark']?.toString(),
      principalRemark: result?['principal_remark']?.toString(),
      traits: {
        for (final k in traitLabels.keys) k: asInt(affective?[k]),
      },
      parts: parts,
      subjects: [
        for (final s in scores)
          ReportSubject(
            name: (s['subject_name'] ?? '').toString(),
            parts: {
              'ca_attendance': s['ca_attendance'] as num?,
              'ca_assignment': s['ca_assignment'] as num?,
              'ca_midterm': s['ca_midterm'] as num?,
              'exam_score': s['exam_score'] as num?,
            },
            total: s['total_score'] as num?,
            grade: s['grade']?.toString(),
            remark: s['remark']?.toString(),
          ),
      ],
    );
    return (data, design);
  }
}
