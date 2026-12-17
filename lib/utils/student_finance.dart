import 'dart:convert';
import 'dart:math' as math;

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/lookup_cache.dart';

/// What a student owes at one moment, worked out the SAME way everywhere
/// (student profile, receipts, ...), following the wallet rule:
///
///  * Past terms = a NEGATIVE wallet: debt carried over from earlier terms.
///  * Credit     = a POSITIVE wallet: overpayment, which reduces this term's fees.
///  * This term  = the fees that apply now, minus what was paid towards them.
///
/// "Past Arrears" payments never count towards this term's fees; they change
/// the wallet instead.
class StudentFinance {
  /// Debt carried over from earlier terms (a negative wallet).
  final double pastArrears;

  /// Overpayment credit (a positive wallet).
  final double credit;

  /// Fees that apply this term, and how much of them has been paid.
  final double thisTermFees;
  final double thisTermPaid;

  /// What is still owed on this term's fees, after any wallet credit.
  final double thisTermOwed;

  /// False for the receipt of an older term, where the wallet at that time
  /// cannot be known; the "previous terms" figure is then left out.
  final bool previousKnown;

  const StudentFinance({
    required this.pastArrears,
    required this.credit,
    required this.thisTermFees,
    required this.thisTermPaid,
    required this.thisTermOwed,
    required this.previousKnown,
  });

  /// Everything the student owes: past terms + this term.
  double get totalOwed => pastArrears + thisTermOwed;
}

/// A receipt's view of the account: before the payment, the payment, after.
class ReceiptFinance {
  final StudentFinance before;
  final StudentFinance after;
  final double paid;
  final String termLabel;

  const ReceiptFinance({
    required this.before,
    required this.after,
    required this.paid,
    required this.termLabel,
  });
}

class _FeeTotals {
  final double expected;
  final double paid;
  final double owed;
  const _FeeTotals(this.expected, this.paid, this.owed);
}

class StudentFinanceCalculator {
  /// The student's standing right now (used by the student profile).
  static Future<StudentFinance> forStudent(
    SupabaseClient db,
    String studentId,
  ) async {
    final r = await _compute(db, studentId, null);
    return r.after;
  }

  /// The account as it stood before and after one payment (used by receipts).
  static Future<ReceiptFinance> forReceipt(
    SupabaseClient db,
    Map<String, dynamic> tx,
  ) {
    return _compute(db, tx['student_id'].toString(), tx);
  }

  static Future<ReceiptFinance> _compute(
    SupabaseClient db,
    String studentId,
    Map<String, dynamic>? tx,
  ) async {
    // ⚡ The student and their payments are read at the same time. Payments
    // are never taken from a saved copy, so the balance is always current.
    final studentFuture = db
        .from('students')
        .select(
          'school_id, class_id, class_level, category, wallet_balance, schools(current_session, current_term)',
        )
        .eq('id', studentId)
        .single()
        .then((v) => v); // a plain Future: the request is sent once
    final paysFuture = db
        .from('transactions')
        .select(
          'id, fee_id, category, amount, academic_session, academic_term, created_at, wallet_credit',
        )
        .eq('student_id', studentId)
        .order('created_at', ascending: true)
        .order('id', ascending: true)
        .then((v) => v); // a plain Future: the request is sent once
    // Started together; an error from either is reported by its await below.
    paysFuture.ignore();
    final student = await studentFuture;

    final String schoolId = student['school_id'].toString();
    final school = student['schools'];
    final String curSession =
        ((school is Map ? school['current_session'] : null) ?? '').toString();
    final String curTerm =
        ((school is Map ? school['current_term'] : null) ?? '1st Term')
            .toString();
    final String sClass = (student['class_level'] ?? '').toString();
    final String sClassId = (student['class_id'] ?? '').toString();
    final String sCategory = (student['category'] ?? '').toString();
    final double walletNow = _num(student['wallet_balance']);

    // Which session and term is this about?
    String session = curSession;
    String term = curTerm;
    bool isCurrent = true;
    if (tx != null) {
      final ts = (tx['academic_session'] ?? '').toString();
      final tt = (tx['academic_term'] ?? '').toString();
      final sameSession = ts.isEmpty || ts == curSession;
      final sameTerm = tt.isEmpty || tt == 'All Terms' || tt == curTerm;
      isCurrent = sameSession && sameTerm;
      if (!isCurrent) {
        if (ts.isNotEmpty) session = ts;
        if (tt.isNotEmpty && tt != 'All Terms') term = tt;
      }
    }

    // The school's fee list: shared by every student of the school, so it is
    // read once and kept for a short while (see LookupCache).
    final rawFees = await LookupCache.feeStructures(db, schoolId);

    final rawPays = await paysFuture;

    final List<Map<String, dynamic>> payments = (rawPays as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    // The fees that apply to this student for this session and term.
    final List<Map<String, dynamic>> applicable = [];
    final Set<String> termFeeIds = {};
    for (final raw in (rawFees as List)) {
      final fee = Map<String, dynamic>.from(raw as Map);
      final feeSession = (fee['academic_session'] ?? '').toString();
      final feeTerm = (fee['academic_term'] ?? 'All Terms').toString();
      if (!(feeSession == session || feeSession.isEmpty)) continue;
      // "All Terms" fees are charged once, in 1st Term. Whatever is left
      // unpaid then moves to past arrears (the wallet).
      if (!(feeTerm == term ||
          (feeTerm == 'All Terms' && term == '1st Term'))) {
        continue;
      }
      termFeeIds.add(fee['id'].toString());
      bool classMatch;
      final ids = fee['applicable_class_ids'];
      if (ids is List && ids.isNotEmpty && sClassId.isNotEmpty) {
        classMatch = ids.contains(sClassId);
      } else {
        classMatch = _doesItApply(fee['applicable_classes'], sClass);
      }
      final catMatch = _doesItApply(
        fee['applicable_categories'],
        sCategory,
        isCategory: true,
      );
      if (classMatch && catMatch) applicable.add(fee);
    }

    // Where this receipt sits among the student's payments.
    int idx = -1;
    if (tx != null && tx['id'] != null) {
      idx = payments.indexWhere(
        (p) => p['id'].toString() == tx['id'].toString(),
      );
    }
    final upTo = idx >= 0 ? payments.sublist(0, idx + 1) : payments;
    final strictlyBefore = idx >= 0 ? payments.sublist(0, idx) : payments;
    final later = idx >= 0
        ? payments.sublist(idx + 1)
        : <Map<String, dynamic>>[];

    // The wallet at that moment = the wallet now, minus what later payments
    // added to it (arrears payments and overpayment credit).
    double effectOf(Map<String, dynamic> p) =>
        _isArrears(p) ? _num(p['amount']) : _num(p['wallet_credit']);
    final double walletAfter =
        walletNow - later.fold<double>(0.0, (s, p) => s + effectOf(p));
    final double walletBefore = idx >= 0
        ? walletAfter - effectOf(payments[idx])
        : walletAfter;

    final after = _build(
      _feeTotals(applicable, termFeeIds, upTo, session, term),
      walletAfter,
      isCurrent,
    );
    final before = _build(
      _feeTotals(applicable, termFeeIds, strictlyBefore, session, term),
      walletBefore,
      isCurrent,
    );

    return ReceiptFinance(
      before: before,
      after: after,
      paid: tx != null ? _num(tx['amount']) : 0.0,
      termLabel: '$term $session'.trim(),
    );
  }

  static StudentFinance _build(
    _FeeTotals t,
    double wallet,
    bool previousKnown,
  ) {
    final double arrears = previousKnown && wallet < 0 ? -wallet : 0.0;
    final double credit = previousKnown && wallet > 0 ? wallet : 0.0;
    return StudentFinance(
      pastArrears: arrears,
      credit: credit,
      thisTermFees: t.expected,
      thisTermPaid: t.paid,
      thisTermOwed: math.max(t.owed - credit, 0.0),
      previousKnown: previousKnown,
    );
  }

  static _FeeTotals _feeTotals(
    List<Map<String, dynamic>> applicable,
    Set<String> termFeeIds,
    List<Map<String, dynamic>> payments,
    String session,
    String term,
  ) {
    // Same rule as the database (student_term_fees).
    final applicableIds = applicable.map((f) => f['id'].toString()).toSet();
    double expected = 0, paid = 0, owed = 0;
    for (final fee in applicable) {
      final feeId = fee['id'].toString();
      final feeName = (fee['fee_name'] ?? '').toString().trim().toLowerCase();
      final amt = _num(fee['amount']);
      double p = 0;
      for (final pay in payments) {
        final payFee = (pay['fee_id'] ?? '').toString();
        if (payFee.isNotEmpty) {
          // Linked to a fee: counts for that fee, whatever term it was
          // stamped with. Linked to another fee of this term that no longer
          // applies to the student (paid before a class change): by name.
          if (payFee == feeId) {
            p += _num(pay['amount']);
          } else if (!applicableIds.contains(payFee) &&
              termFeeIds.contains(payFee) &&
              (pay['category'] ?? '').toString().trim().toLowerCase() ==
                  feeName) {
            p += _num(pay['amount']);
          }
        } else if (!_isArrears(pay)) {
          // Not linked (older records): match on session, term and name.
          final paySession = (pay['academic_session'] ?? '').toString();
          final payTerm = (pay['academic_term'] ?? '').toString();
          final sessionOk = paySession.isEmpty || paySession == session;
          final termOk =
              payTerm.isEmpty || payTerm == 'All Terms' || payTerm == term;
          final name = (pay['category'] ?? '').toString().trim().toLowerCase();
          if (sessionOk && termOk && name == feeName) p += _num(pay['amount']);
        }
      }
      expected += amt;
      paid += math.min(p, amt);
      owed += math.max(amt - p, 0.0);
    }
    return _FeeTotals(expected, paid, owed);
  }

  static bool _isArrears(Map<String, dynamic> p) {
    final noFee = (p['fee_id'] ?? '').toString().isEmpty;
    final cat = (p['category'] ?? '').toString().toLowerCase();
    return noFee && cat.contains('arrear');
  }

  static double _num(dynamic v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  // ---- same class / category matching the rest of the app uses ----

  static String _standardizeClass(String val) {
    String v = val.replaceAll(' ', '').toLowerCase();
    v = v
        .replaceAll('one', '1')
        .replaceAll('two', '2')
        .replaceAll('three', '3');
    v = v
        .replaceAll('four', '4')
        .replaceAll('five', '5')
        .replaceAll('six', '6');
    v = v
        .replaceAll('seven', '7')
        .replaceAll('eight', '8')
        .replaceAll('nine', '9');
    return v;
  }

  static bool _doesItApply(
    dynamic columnData,
    String studentData, {
    bool isCategory = false,
  }) {
    String cleanStudentData = isCategory
        ? studentData.replaceAll(' ', '').toLowerCase()
        : _standardizeClass(studentData);
    if (isCategory &&
        (cleanStudentData.isEmpty || cleanStudentData == 'notfound')) {
      cleanStudentData = 'regular';
    }
    if (cleanStudentData.isEmpty || cleanStudentData == 'notfound') {
      return false;
    }
    if (columnData == null) return true;

    String colStr = isCategory
        ? columnData.toString().replaceAll(' ', '').toLowerCase()
        : _standardizeClass(columnData.toString());
    if (colStr.isEmpty ||
        colStr == 'all' ||
        colStr == '[]' ||
        colStr == '["all"]') {
      return true;
    }

    if (columnData is List) {
      if (columnData.isEmpty) return true;
      for (var item in columnData) {
        String cleanItem = isCategory
            ? item.toString().replaceAll(' ', '').toLowerCase()
            : _standardizeClass(item.toString());
        if (cleanItem == 'all' || cleanItem == cleanStudentData) return true;
      }
      return false;
    }

    try {
      List<dynamic> targetList = jsonDecode(columnData.toString());
      for (var item in targetList) {
        String cleanItem = isCategory
            ? item.toString().replaceAll(' ', '').toLowerCase()
            : _standardizeClass(item.toString());
        if (cleanItem == 'all' || cleanItem == cleanStudentData) return true;
      }
      return false;
    } catch (e) {
      return colStr.contains(cleanStudentData);
    }
  }
}
