import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/utils/student_finance.dart';
import 'dart:convert';

class ParentFinancialService {
  final _supabase = Supabase.instance.client;

  /// What the child owes, worked out by the one shared calculation (the same
  /// one the student profile and the receipts use):
  ///   * past terms  = a negative wallet (debt carried from earlier terms)
  ///   * this term   = this term's fees minus payments made towards them,
  ///                   after any wallet credit (overpayment)
  /// "Past Arrears" payments change the wallet; they are never counted as a
  /// payment towards this term's fees.
  Future<Map<String, double>> getFinancialSummary({
    required String schoolId,
    required String studentId,
    required String sClass,
    required String sCategory,
    required String session,
  }) async {
    final fin = await StudentFinanceCalculator.forStudent(_supabase, studentId);
    return {
      'expected': fin.pastArrears + fin.thisTermFees,
      'paid': fin.thisTermPaid,
      'balance': fin.totalOwed,
      'arrears': fin.pastArrears,
      'thisTermOwed': fin.thisTermOwed,
    };
  }

  // --- SYNCHRONIZED MATCHER ---
  bool doesItApply(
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

  String _standardizeClass(String val) {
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
}
