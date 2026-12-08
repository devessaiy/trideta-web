import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/utils/resilient_request.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:trideta_v2/widgets/trideta_loader.dart';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';

import 'package:trideta_v2/screens/admin/receipt_view_screen.dart';
import 'package:trideta_v2/services/app_activity_logger.dart'; // 🚨 INJECTED LOGGER

class RecordPaymentScreen extends StatefulWidget {
  const RecordPaymentScreen({super.key});

  @override
  State<RecordPaymentScreen> createState() => _RecordPaymentScreenState();
}

class _RecordPaymentScreenState extends State<RecordPaymentScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  bool _isLoading = true;
  // ignore: unused_field
  bool _hasFees = false;
  String? _schoolId;

  String _globalSession = "2025/2026";
  String _globalTerm = "1st Term";

  final _searchController = TextEditingController();
  List<Map<String, dynamic>> _searchResults = [];
  Map<String, dynamic>? _selectedStudent;
  double _outstandingBalance = 0.0;

  final _amountController = TextEditingController();
  List<Map<String, dynamic>> _allFeeRules = [];
  List<Map<String, dynamic>> _availableFeeOptions = [];

  List<Map<String, dynamic>> _activeClasses = [];

  String? _selectedCategory;
  String _paymentMethod = "Cash";
  bool _isProcessing = false;

  // Same payment details = same request id. If the connection drops and the
  // user taps again, the database recognises the request and never records
  // the payment twice.
  String? _pendingFingerprint;
  String? _pendingRequestId;
  String? _pendingReceiptNo;

  @override
  void initState() {
    super.initState();
    _initializeData();
  }

  Future<void> _initializeData() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final profile = await _supabase
          .from('profiles')
          .select('school_id')
          .eq('id', user.id)
          .single();
      _schoolId = profile['school_id'];

      final schoolData = await _supabase
          .from('schools')
          .select('current_session, current_term')
          .eq('id', _schoolId!)
          .single();
      _globalSession = schoolData['current_session'] ?? "2025/2026";
      _globalTerm = schoolData['current_term'] ?? "1st Term";

      final rawFeeData = await _supabase
          .from('fee_structures')
          .select()
          .eq('school_id', _schoolId!);
      final classesData = await _supabase
          .from('classes')
          .select('id, name')
          .eq('school_id', _schoolId!)
          .order('list_order', ascending: true);

      if (mounted) {
        setState(() {
          _activeClasses = List<Map<String, dynamic>>.from(classesData);
          _allFeeRules = List<Map<String, dynamic>>.from(rawFeeData);
          _hasFees = _allFeeRules.isNotEmpty;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
      showAuthErrorDialog(
        "Failed to load school financial data. Please check your connection.",
      );
    }
  }

  void _autoFillAmount(String categoryName) {
    try {
      final option = _availableFeeOptions.firstWhere(
        (f) => f['name'] == categoryName,
      );
      setState(() {
        _amountController.text = option['remaining'].toStringAsFixed(0);
      });
    } catch (e) {
      debugPrint("Auto-fill error: $e");
    }
  }

  Future<void> _syncStudentFinancials(Map<String, dynamic> student) async {
    try {
      final studentData = await _supabase
          .from('students')
          .select('class_level, class_id, category, wallet_balance')
          .eq('id', student['id'])
          .single();

      String sClass = (studentData['class_level'] ?? '').toString();
      String sClassId = (studentData['class_id'] ?? '').toString();
      String sCategory = (studentData['category'] ?? '').toString();

      double walletBalance = (studentData['wallet_balance'] ?? 0).toDouble();

      double availableCredit = walletBalance > 0 ? walletBalance : 0.0;
      double totalDebt = 0.0;
      List<Map<String, dynamic>> options = [];

      if (walletBalance < 0) {
        double arrearsOwed = walletBalance.abs();
        options.add({
          'fee_id': 'arrears',
          'name': 'Past Arrears',
          'display': 'Past Arrears (Owes ₦${arrearsOwed.toStringAsFixed(0)})',
          'remaining': arrearsOwed,
          'is_arrears': true,
        });
        totalDebt += arrearsOwed;
      }

      List<Map<String, dynamic>> applicableFees = [];
      for (var rule in _allFeeRules) {
        String ruleSession = (rule['academic_session'] ?? '').toString();
        String ruleTerm = (rule['academic_term'] ?? 'All Terms').toString();

        // "All Terms" fees are charged once, in 1st Term. Whatever is left unpaid at
        // the end of 1st Term moves to Past Arrears, so they are not offered again
        // in 2nd and 3rd Term.
        if (ruleSession == _globalSession &&
            (ruleTerm == _globalTerm ||
                (ruleTerm == 'All Terms' && _globalTerm == '1st Term'))) {
          bool classMatch = false;
          final List<dynamic>? classIdsList = rule['applicable_class_ids'];

          if (classIdsList != null &&
              classIdsList.isNotEmpty &&
              sClassId.isNotEmpty) {
            classMatch = classIdsList.contains(sClassId);
          } else {
            classMatch = _doesItApply(rule['applicable_classes'], sClass);
          }
          bool categoryMatch = _doesItApply(
            rule['applicable_categories'],
            sCategory,
            isCategory: true,
          );

          if (classMatch && categoryMatch) applicableFees.add(rule);
        }
      }

      final txData = await _supabase
          .from('transactions')
          .select('category, amount, academic_session, academic_term, fee_id')
          .eq('student_id', student['id'])
          .eq('academic_session', _globalSession)
          .eq('school_id', _schoolId!);

      for (var fee in applicableFees) {
        String feeId = fee['id'].toString();
        String feeName = fee['fee_name'].toString();
        double expectedAmt = (fee['amount'] ?? 0).toDouble();

        double paidAmt = 0.0;
        for (var tx in txData) {
          String txFeeId = (tx['fee_id'] ?? '').toString();
          if (txFeeId.isNotEmpty) {
            // Linked to a fee: counts towards that fee only, whatever term it
            // was stamped with (so a fee paid in 1st Term stays paid).
            if (txFeeId == feeId) paidAmt += (tx['amount'] ?? 0).toDouble();
          } else {
            // Not linked to a fee (older records): match on term and name.
            String txTerm = (tx['academic_term'] ?? 'All Terms').toString();
            String txCategory = (tx['category'] ?? '').toString();
            if ((txTerm == _globalTerm ||
                    txTerm == 'All Terms' ||
                    _globalTerm == 'All Terms') &&
                txCategory.toLowerCase().trim() ==
                    feeName.toLowerCase().trim()) {
              paidAmt += (tx['amount'] ?? 0).toDouble();
            }
          }
        }

        double remaining = expectedAmt - paidAmt;

        final double feeRoom =
            remaining; // what the fee still needs, before any wallet credit
        if (remaining > 0) {
          if (availableCredit >= remaining) {
            availableCredit -= remaining;
            remaining = 0;
          } else if (availableCredit > 0) {
            remaining -= availableCredit;
            availableCredit = 0;
          }

          if (remaining > 0) {
            options.add({
              'fee_id': feeId,
              'name': feeName,
              'display': '$feeName (Owes ₦${remaining.toStringAsFixed(0)})',
              'remaining': remaining,
              'fee_room': feeRoom,
              'is_arrears': false,
            });
            totalDebt += remaining;
          }
        }
      }

      if (mounted) {
        setState(() {
          // Fees first, Past Arrears last, so a fee payment is not recorded as
          // arrears by accident just because arrears happened to be the default.
          _availableFeeOptions = [
            ...options.where((o) => o['is_arrears'] != true),
            ...options.where((o) => o['is_arrears'] == true),
          ];
          _selectedCategory = _availableFeeOptions.isNotEmpty
              ? _availableFeeOptions.first['name']
              : null;
          if (_selectedCategory != null) _autoFillAmount(_selectedCategory!);
          _outstandingBalance = totalDebt;
        });
      }
    } catch (e) {
      debugPrint("Financial Sync error: $e");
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

  bool _doesItApply(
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

  Future<void> _searchStudent(String query) async {
    if (query.isEmpty) {
      setState(() => _searchResults = []);
      return;
    }
    final res = await _supabase
        .from('students')
        .select('id, first_name, last_name, admission_no, class_level')
        .eq('school_id', _schoolId!)
        .or(
          'first_name.ilike.%$query%,last_name.ilike.%$query%,admission_no.ilike.%$query%',
        )
        .limit(5);
    setState(() => _searchResults = List<Map<String, dynamic>>.from(res));
  }

  void _onStudentSelected(Map<String, dynamic> student) {
    FocusScope.of(context).unfocus();
    _searchController.clear();
    setState(() {
      _selectedStudent = student;
      _searchResults = [];
    });
    _syncStudentFinancials(student);
  }

  void _clearSelectedStudent() {
    setState(() {
      _selectedStudent = null;
      _outstandingBalance = 0.0;
      _availableFeeOptions = [];
      _selectedCategory = null;
      _amountController.clear();
    });
  }

  /// Saves the payment (and the wallet change for arrears) in ONE database
  /// step, so it either fully succeeds or does not happen at all.
  Future<Map<String, dynamic>> _saveTransaction(
    Map<String, dynamic> payload,
    bool isArrears,
  ) async {
    try {
      final result = await retryIdempotent(
        () async => await _supabase.rpc(
          'record_payment',
          params: {'p_payload': payload, 'p_is_arrears': isArrears},
        ),
      );
      return Map<String, dynamic>.from(result as Map);
    } on PostgrestException catch (e) {
      // If the database function has not been installed yet, fall back to
      // the old behaviour so nobody is blocked while we roll this out.
      final functionMissing =
          e.code == 'PGRST202' ||
          e.message.contains('Could not find the function');
      if (!functionMissing) rethrow;
    }

    final legacy = Map<String, dynamic>.of(payload)..remove('request_id');
    final txn = await _supabase
        .from('transactions')
        .insert(legacy)
        .select()
        .single();
    if (isArrears) {
      final studentData = await _supabase
          .from('students')
          .select('wallet_balance')
          .eq('id', payload['student_id'])
          .single();
      double currentBalance = (studentData['wallet_balance'] ?? 0).toDouble();
      await _supabase
          .from('students')
          .update({'wallet_balance': currentBalance + payload['amount']})
          .eq('id', payload['student_id']);
    }
    return txn;
  }

  static const String _pendingKey = 'pending_payments';
  static const Duration _pendingWindow = Duration(hours: 24);

  /// Same payment details within 24 hours = same request id and receipt
  /// number, even if the bursar left this screen or closed the app after a
  /// failed attempt. Returns true when an earlier attempt is being reused.
  Future<bool> _loadPendingPayment(String fingerprint) async {
    final raw = await LocalCache.get(_pendingKey);
    final store = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    final now = DateTime.now();
    store.removeWhere((_, v) {
      final created = v is Map ? DateTime.tryParse('${v['createdAt']}') : null;
      return created == null || now.difference(created) > _pendingWindow;
    });

    final entry = store[fingerprint];
    final reused = entry is Map;
    if (entry is Map) {
      _pendingRequestId = entry['requestId'].toString();
      _pendingReceiptNo = entry['receiptNo'].toString();
    } else {
      _pendingRequestId = newRequestId();
      _pendingReceiptNo =
          "REC-${now.millisecondsSinceEpoch.toString().substring(5)}";
      store[fingerprint] = {
        'requestId': _pendingRequestId,
        'receiptNo': _pendingReceiptNo,
        'createdAt': now.toIso8601String(),
      };
    }
    _pendingFingerprint = fingerprint;
    await LocalCache.put(_pendingKey, store);
    return reused;
  }

  Future<void> _clearPendingPayment() async {
    final fp = _pendingFingerprint;
    if (fp != null) {
      final raw = await LocalCache.get(_pendingKey);
      if (raw is Map) {
        final store = Map<String, dynamic>.from(raw);
        store.remove(fp);
        await LocalCache.put(_pendingKey, store);
      }
    }
    _pendingFingerprint = null;
    _pendingRequestId = null;
    _pendingReceiptNo = null;
  }

  Future<void> _processPayment() async {
    if (_selectedStudent == null ||
        _selectedCategory == null ||
        _amountController.text.isEmpty) {
      return;
    }

    double inputAmount = double.tryParse(_amountController.text) ?? 0.0;
    if (inputAmount <= 0) {
      showAuthErrorDialog("Please enter a valid payment amount.");
      return;
    }

    final selectedFeeOption = _availableFeeOptions.firstWhere(
      (opt) => opt['name'] == _selectedCategory,
    );
    bool isArrears = selectedFeeOption['is_arrears'] ?? false;
    String? targetFeeId = isArrears ? null : selectedFeeOption['fee_id'];

    // Heads-up when the payment is more than what is owed: the extra is saved
    // in the student's wallet as credit and reduces what they owe later.
    final double roomLeft =
        ((isArrears
                    ? selectedFeeOption['remaining']
                    : (selectedFeeOption['fee_room'] ??
                          selectedFeeOption['remaining']))
                as num)
            .toDouble();
    if (inputAmount > roomLeft + 0.5) {
      final double extra = inputAmount - roomLeft;
      final bool? goAhead = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Payment is more than owed'),
          content: Text(
            'This is ₦${extra.toStringAsFixed(0)} more than what is owed on '
            '"${selectedFeeOption['name']}". The extra ₦${extra.toStringAsFixed(0)} '
            'will be saved in the student\'s wallet as credit. Continue?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Go Back'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (goAhead != true || !mounted) return;
    }

    final fingerprint =
        "${_selectedStudent!['id']}|$_selectedCategory|$inputAmount|$_paymentMethod|$_globalSession|$_globalTerm";
    final reused = await _loadPendingPayment(fingerprint);

    setState(() => _isProcessing = true);
    try {
      Map<String, dynamic>? txnData;
      bool alreadyRecorded = false;

      // This exact payment was tried before and we never saw it finish. Check
      // whether it actually reached the server, so it is never recorded twice.
      if (reused) {
        try {
          final existing = await retryRead(
            () async => await _supabase
                .from('transactions')
                .select()
                .eq('request_id', _pendingRequestId!)
                .maybeSingle(),
            maxAttempts: 2,
            timeout: const Duration(seconds: 12),
          );
          if (existing != null) {
            txnData = Map<String, dynamic>.from(existing);
            alreadyRecorded = true;
          }
        } catch (_) {
          // Could not check: carry on and save normally. The database still
          // refuses a second copy of the same request.
        }
      }

      txnData ??= await _saveTransaction({
        'school_id': _schoolId,
        'student_id': _selectedStudent!['id'],
        'fee_id': targetFeeId,
        'student_name':
            "${_selectedStudent!['first_name']} ${_selectedStudent!['last_name']}",
        'amount': inputAmount,
        'category': _selectedCategory,
        'title': _selectedCategory,
        'payment_method': _paymentMethod,
        'academic_session': _globalSession,
        'academic_term': _globalTerm,
        'receipt_no': _pendingReceiptNo,
        'request_id': _pendingRequestId,
      }, isArrears);

      // Saved: the next payment gets a fresh request id.
      await _clearPendingPayment();
      final Map<String, dynamic> receiptData = txnData;

      // 🚨 INJECTED LOGGER
      if (_schoolId != null) {
        AppActivityLogger.log(
          schoolId: _schoolId!,
          module: 'finance',
          action: 'record_payment',
        );
      }

      if (mounted) {
        if (alreadyRecorded) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                "This payment was already recorded earlier. Showing the existing receipt. No second payment was created.",
              ),
              backgroundColor: Colors.orange,
              duration: Duration(seconds: 6),
            ),
          );
        }
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => ReceiptViewScreen(transactionData: receiptData),
          ),
        );
      }
    } catch (e) {
      setState(() => _isProcessing = false);
      showAuthErrorDialog(
        "We couldn't confirm this payment. Please check your connection and tap again. It will not be recorded twice.",
      );
    }
  }

  void _showClassRoster(
    Map<String, dynamic> schoolClass,
    Color primaryColor,
    bool isDark,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (ctx) => _ClassRosterSheet(
        schoolClass: schoolClass,
        schoolId: _schoolId!,
        primaryColor: primaryColor,
        isDark: isDark,
        onStudentSelected: (student) {
          Navigator.pop(ctx);
          _onStudentSelected(student);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    Color bgColor = isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC);
    Color textColor = isDark ? Colors.white : const Color(0xFF1A1A2E);
    Color primaryColor = Theme.of(context).primaryColor;

    if (_isLoading) {
      return Scaffold(
        backgroundColor: bgColor,
        body: Center(child: TridetaLoader(color: primaryColor)),
      );
    }

    Widget mainContent = SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_selectedStudent == null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: _buildLabel("SEARCH STUDENT", isDark, primaryColor),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: TextField(
                controller: _searchController,
                onChanged: _searchStudent,
                style: TextStyle(fontWeight: FontWeight.bold, color: textColor),
                decoration: _inputStyle(
                  "Type name or admission number...",
                  Icons.person_search_rounded,
                  isDark,
                  primaryColor,
                ),
              ),
            ),
            const SizedBox(height: 12),

            if (_searchResults.isNotEmpty)
              Column(
                children: _searchResults.map((s) {
                  return Column(
                    children: [
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 4,
                        ),
                        leading: CircleAvatar(
                          backgroundColor: primaryColor.withValues(alpha: 0.1),
                          child: Text(
                            s['first_name'][0].toUpperCase(),
                            style: TextStyle(
                              color: primaryColor,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        title: Text(
                          "${s['first_name']} ${s['last_name']}",
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: textColor,
                          ),
                        ),
                        subtitle: Text(
                          s['class_level'],
                          style: TextStyle(
                            color: Colors.grey.shade500,
                            fontSize: 12,
                          ),
                        ),
                        trailing: Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.grey.shade400,
                        ),
                        onTap: () => _onStudentSelected(s),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: 88, right: 24),
                        child: Divider(
                          height: 1,
                          color: isDark ? Colors.white10 : Colors.grey.shade200,
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),

            if (_searchController.text.isEmpty &&
                _activeClasses.isNotEmpty) ...[
              const SizedBox(height: 35),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: _buildLabel("OR BROWSE BY CLASS", isDark, primaryColor),
              ),
              const SizedBox(height: 8),

              Column(
                children: _activeClasses.map((c) {
                  return Column(
                    children: [
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 4,
                        ),
                        leading: CircleAvatar(
                          backgroundColor: primaryColor.withValues(alpha: 0.1),
                          child: Icon(
                            Icons.class_rounded,
                            color: primaryColor,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          c['name'],
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: textColor,
                          ),
                        ),
                        trailing: Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.grey.shade400,
                        ),
                        onTap: () => _showClassRoster(c, primaryColor, isDark),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: 88, right: 24),
                        child: Divider(
                          height: 1,
                          color: isDark ? Colors.white10 : Colors.grey.shade200,
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ],
          ],

          if (_selectedStudent != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: _buildBalanceCard(primaryColor, isDark),
            ),
            const SizedBox(height: 35),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: _buildLabel("PAYMENT DETAILS", isDark, primaryColor),
            ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _selectedCategory,
                    isExpanded: true,
                    dropdownColor: isDark
                        ? const Color(0xFF1E1E1E)
                        : Colors.white,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: textColor,
                      fontSize: 14,
                    ),
                    decoration: _inputStyle(
                      "Payment Purpose",
                      Icons.list_alt_rounded,
                      isDark,
                      primaryColor,
                    ),
                    items: _availableFeeOptions
                        .map(
                          (e) => DropdownMenuItem<String>(
                            value: e['name'],
                            child: Text(e['display']),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      setState(() => _selectedCategory = val);
                      if (val != null) _autoFillAmount(val);
                    },
                    disabledHint: const Text(
                      "All fees for this term are fully paid! 🎉",
                      style: TextStyle(
                        color: Colors.green,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _amountController,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Colors.green,
                    ),
                    decoration: _inputStyle(
                      "Amount",
                      Icons.payments_rounded,
                      isDark,
                      Colors.green,
                    ).copyWith(prefixText: "₦ "),
                  ),
                  const SizedBox(height: 20),
                  DropdownButtonFormField<String>(
                    initialValue: _paymentMethod,
                    dropdownColor: isDark
                        ? const Color(0xFF1E1E1E)
                        : Colors.white,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: textColor,
                      fontSize: 14,
                    ),
                    decoration: _inputStyle(
                      "Payment Method",
                      Icons.account_balance_rounded,
                      isDark,
                      primaryColor,
                    ),
                    items: ["Cash", "Bank Transfer", "POS"]
                        .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                        .toList(),
                    onChanged: (val) => setState(() => _paymentMethod = val!),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 35),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: SizedBox(
                width: double.infinity,
                height: 60,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.green.shade600,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: (_isProcessing || _selectedCategory == null)
                      ? null
                      : _processPayment,
                  icon: _isProcessing
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: TridetaLoader(color: Colors.white),
                        )
                      : const Icon(
                          Icons.check_circle_rounded,
                          color: Colors.white,
                        ),
                  label: Text(
                    _selectedCategory == null
                        ? "FEES COMPLETED"
                        : "PROCESS PAYMENT",
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 40),
          ],
        ],
      ),
    );

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text(
          "Record Payment",
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        backgroundColor: bgColor,
        foregroundColor: textColor,
        elevation: 0,
        centerTitle: true,
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth > 800) {
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: Container(
                  decoration: BoxDecoration(
                    color: bgColor,
                    border: Border(
                      left: BorderSide(
                        color: isDark ? Colors.white10 : Colors.grey.shade200,
                        width: 1,
                      ),
                      right: BorderSide(
                        color: isDark ? Colors.white10 : Colors.grey.shade200,
                        width: 1,
                      ),
                    ),
                  ),
                  child: mainContent,
                ),
              ),
            );
          } else {
            return mainContent;
          }
        },
      ),
    );
  }

  Widget _buildLabel(String t, bool isDark, Color pColor) => Padding(
    padding: const EdgeInsets.only(bottom: 12, left: 4),
    child: Text(
      t,
      style: TextStyle(
        fontWeight: FontWeight.w900,
        fontSize: 11,
        color: pColor.withValues(alpha: 0.8),
        letterSpacing: 1.2,
      ),
    ),
  );

  Widget _buildBalanceCard(Color primaryColor, bool isDark) {
    final f = NumberFormat.currency(symbol: '₦', decimalDigits: 0);
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [primaryColor.withValues(alpha: 0.85), primaryColor],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -30,
            top: -30,
            child: CircleAvatar(
              radius: 70,
              backgroundColor: Colors.white.withValues(alpha: 0.1),
            ),
          ),
          Positioned(
            left: -20,
            bottom: -40,
            child: CircleAvatar(
              radius: 60,
              backgroundColor: Colors.white.withValues(alpha: 0.05),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(30),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.person_rounded,
                      color: Colors.white70,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _selectedStudent!['first_name']
                            .toString()
                            .toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          letterSpacing: 1.0,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    InkWell(
                      onTap: _clearSelectedStudent,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Row(
                          children: [
                            Text(
                              "Change",
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            SizedBox(width: 4),
                            Icon(
                              Icons.sync_rounded,
                              color: Colors.white,
                              size: 12,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 25),
                const Text(
                  "OUTSTANDING BALANCE",
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 5),
                FittedBox(
                  child: Text(
                    f.format(_outstandingBalance),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 40,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1.0,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputStyle(
    String label,
    IconData icon,
    bool isDark,
    Color pColor,
  ) {
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: Colors.grey.shade500, fontSize: 14),
      prefixIcon: Icon(icon, color: pColor, size: 20),
      filled: true,
      fillColor: isDark
          ? Colors.white.withValues(alpha: 0.05)
          : Colors.grey.shade100,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: pColor.withValues(alpha: 0.5), width: 2),
      ),
    );
  }
}

class _ClassRosterSheet extends StatefulWidget {
  final Map<String, dynamic> schoolClass;
  final String schoolId;
  final Color primaryColor;
  final bool isDark;
  final Function(Map<String, dynamic>) onStudentSelected;

  const _ClassRosterSheet({
    required this.schoolClass,
    required this.schoolId,
    required this.primaryColor,
    required this.isDark,
    required this.onStudentSelected,
  });

  @override
  State<_ClassRosterSheet> createState() => _ClassRosterSheetState();
}

class _ClassRosterSheetState extends State<_ClassRosterSheet> {
  bool _isLoading = true;
  List<Map<String, dynamic>> _students = [];

  @override
  void initState() {
    super.initState();
    _fetchStudents();
  }

  Future<void> _fetchStudents() async {
    final res = await Supabase.instance.client
        .from('students')
        .select(
          'id, first_name, last_name, admission_no, class_level, class_id, category',
        )
        .eq('class_id', widget.schoolClass['id'])
        .order('first_name');
    if (mounted) {
      setState(() {
        _students = List<Map<String, dynamic>>.from(res);
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    Color textColor = widget.isDark ? Colors.white : const Color(0xFF1A1A2E);
    Color bgColor = widget.isDark
        ? const Color(0xFF121212)
        : const Color(0xFFF8FAFC);

    return Container(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 20),
          Container(
            width: 40,
            height: 5,
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            "${widget.schoolClass['name']} Roster",
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          const SizedBox(height: 20),
          Flexible(
            child: _isLoading
                ? Padding(
                    padding: const EdgeInsets.all(40),
                    child: TridetaLoader(color: widget.primaryColor),
                  )
                : _students.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(40),
                    child: Text(
                      "No students found in this class.",
                      style: TextStyle(color: Colors.grey.shade500),
                    ),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    itemCount: _students.length,
                    itemBuilder: (ctx, i) {
                      final s = _students[i];
                      return Column(
                        children: [
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 8,
                            ),
                            leading: CircleAvatar(
                              backgroundColor: widget.primaryColor.withValues(
                                alpha: 0.1,
                              ),
                              child: Text(
                                s['first_name'][0].toUpperCase(),
                                style: TextStyle(
                                  color: widget.primaryColor,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            title: Text(
                              "${s['first_name']} ${s['last_name']}",
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: textColor,
                              ),
                            ),
                            subtitle: Text(
                              s['admission_no'] ?? 'NO ID',
                              style: TextStyle(
                                color: Colors.grey.shade500,
                                fontSize: 12,
                              ),
                            ),
                            trailing: Icon(
                              Icons.arrow_forward_ios_rounded,
                              color: widget.primaryColor,
                              size: 16,
                            ),
                            onTap: () => widget.onStudentSelected(s),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 88, right: 24),
                            child: Divider(
                              height: 1,
                              color: widget.isDark
                                  ? Colors.white10
                                  : Colors.grey.shade200,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
