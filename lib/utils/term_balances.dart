import 'package:supabase_flutter/supabase_flutter.dart';

/// One student's standing for a term, worked out by the database
/// (student_term_balances), with the same rule End of Term and End of Year
/// use to move money. Screens show these figures instead of working them out
/// themselves, so every screen agrees.
class TermBalance {
  final String studentId;

  /// This term's fees that apply to the student, and what was paid on them.
  final double feesDue;
  final double feesPaid;

  /// This term's fees still unpaid (before any wallet credit). This is what
  /// End of Term moves to the wallet.
  final double termUnpaid;

  final double walletBalance;

  /// Debt from earlier terms (a negative wallet).
  final double pastArrears;

  /// Overpayment credit (a positive wallet).
  final double credit;

  /// This term's unpaid fees after the credit is used.
  final double termOwed;

  /// Everything owed: past arrears + this term.
  final double totalOwed;

  const TermBalance({
    required this.studentId,
    required this.feesDue,
    required this.feesPaid,
    required this.termUnpaid,
    required this.walletBalance,
    required this.pastArrears,
    required this.credit,
    required this.termOwed,
    required this.totalOwed,
  });

  static double _n(dynamic v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  factory TermBalance.fromRow(Map<String, dynamic> r) => TermBalance(
    studentId: r['student_id'].toString(),
    feesDue: _n(r['fees_due']),
    feesPaid: _n(r['fees_paid']),
    termUnpaid: _n(r['term_unpaid']),
    walletBalance: _n(r['wallet_balance']),
    pastArrears: _n(r['past_arrears']),
    credit: _n(r['credit']),
    termOwed: _n(r['term_owed']),
    totalOwed: _n(r['total_owed']),
  );
}

class TermBalances {
  /// Every (not deleted) student of the school, keyed by student id.
  /// Read page by page: one request returns at most 1,000 rows.
  static Future<Map<String, TermBalance>> forSchool(
    SupabaseClient db, {
    required String schoolId,
    required String session,
    required String term,
  }) async {
    const int pageSize = 1000;
    final Map<String, TermBalance> out = {};
    int from = 0;
    while (true) {
      final page = await db
          .rpc(
            'student_term_balances',
            params: {
              'p_school_id': schoolId,
              'p_session': session,
              'p_term': term,
            },
          )
          .order('student_id', ascending: true)
          .range(from, from + pageSize - 1);
      final rows = List<Map<String, dynamic>>.from(page as List);
      for (final r in rows) {
        final b = TermBalance.fromRow(r);
        out[b.studentId] = b;
      }
      if (rows.length < pageSize) break;
      from += pageSize;
    }
    return out;
  }
}
