import 'dart:async';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/utils/input_kind.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/utils/resilient_request.dart';
import 'package:trideta_v2/services/offline_queue.dart';
import 'package:trideta_v2/services/lookup_cache.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';

import 'package:trideta_v2/screens/admin/receipt_view_screen.dart';
import 'package:trideta_v2/services/app_activity_logger.dart'; // 🚨 INJECTED LOGGER

class RecordPaymentScreen extends StatefulWidget {
  /// Optional student to start with (opened from a student profile). Needs
  /// id, first_name, last_name, admission_no and class_level.
  final Map<String, dynamic>? initialStudent;
  const RecordPaymentScreen({super.key, this.initialStudent});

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
        if (widget.initialStudent != null) {
          _onStudentSelected(widget.initialStudent!);
        }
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

  Timer? _searchDebounce;
  int _searchSeq = 0;

  Future<void> _searchStudent(String query) async {
    _searchDebounce?.cancel();
    final mySeq = ++_searchSeq;
    // Characters that would break the search filter are left out.
    query = query.replaceAll(RegExp(r'[,()%*\\]'), ' ').trim();
    if (query.isEmpty) {
      if (mounted) setState(() => _searchResults = []);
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
    // A slower answer to an older search must not replace a newer one.
    if (!mounted || mySeq != _searchSeq) return;
    setState(() => _searchResults = List<Map<String, dynamic>>.from(res));
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    super.dispose();
  }

  void _onStudentSelected(Map<String, dynamic> student) {
    _searchDebounce?.cancel();
    _searchSeq++;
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
      final bool goAhead = await showTConfirm(
        context,
        icon: Icons.savings_rounded,
        title: 'Payment is more than owed',
        message:
            'This is ₦${extra.toStringAsFixed(0)} more than what is owed on '
            '"${selectedFeeOption['name']}". The extra ₦${extra.toStringAsFixed(0)} '
            'will be saved in the student\'s wallet as credit. Continue?',
        cancelLabel: 'Go back',
      );
      if (!goAhead || !mounted) return;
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
      // The balance changed: open finance screens reload it at once.
      FinanceSignal.changed();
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
            SnackBar(
              content: const Text(
                "This payment was already recorded earlier. Showing the existing receipt. No second payment was created.",
              ),
              backgroundColor: TD.warning(TD.dark(context)),
              duration: const Duration(seconds: 6),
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

  void _showClassRoster(Map<String, dynamic> schoolClass) {
    showTSheet(
      context,
      builder: (ctx) => _ClassRosterSheet(
        schoolClass: schoolClass,
        schoolId: _schoolId!,
        onStudentSelected: (student) {
          Navigator.pop(ctx);
          _onStudentSelected(student);
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // UI — presentation only. Search, fee matching and saving above unchanged.
  // ---------------------------------------------------------------------------

  String _fullName(Map<String, dynamic> s) =>
      "${s['first_name'] ?? ''} ${s['last_name'] ?? ''}".trim();

  Widget _buildPicker(bool d) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TSearchField(
          controller: _searchController,
          hint: "Name or admission number",
          // Asks the server once typing stops (or on the keyboard's Search
          // button), not on every letter.
          onChanged: (v) {
            _searchDebounce?.cancel();
            _searchDebounce = Timer(const Duration(milliseconds: 450), () => _searchStudent(v));
            setState(() {});
          },
          onSubmitted: _searchStudent,
          onClear: _searchController.text.isEmpty
              ? null
              : () {
                  _searchController.clear();
                  _searchStudent('');
                  setState(() {});
                },
        ),
        if (_searchResults.isNotEmpty) ...[
          const TLabel("Matches"),
          TGroup(
            children: [
              for (final s in _searchResults)
                TRow(
                  leading: TAvatar(name: (s['first_name'] ?? '').toString(), size: 42),
                  title: _fullName(s),
                  subtitle: [
                    (s['class_level'] ?? '').toString(),
                    if ((s['admission_no'] ?? '').toString().isNotEmpty) s['admission_no'].toString(),
                  ].where((e) => e.isNotEmpty).join(' · '),
                  chevron: true,
                  onTap: () => _onStudentSelected(s),
                ),
            ],
          ),
        ],
        if (_searchController.text.isEmpty && _activeClasses.isNotEmpty) ...[
          const TLabel("Or pick a class"),
          for (var i = 0; i < _activeClasses.length; i++)
            TCard(
              color: TD.pastel(i, d),
              icon: Icons.class_rounded,
              title: (_activeClasses[i]['name'] ?? '').toString(),
              subtitle: "See students",
              trailing: const TPill("Open"),
              onTap: () => _showClassRoster(_activeClasses[i]),
            ),
        ],
        if (_searchController.text.isNotEmpty && _searchResults.isEmpty)
          const TEmpty(
            icon: Icons.person_search_rounded,
            title: "No student found",
            message: "Check the spelling or try the admission number.",
          ),
      ],
    );
  }

  Widget _buildBalanceCard(bool d) {
    final f = NumberFormat.currency(symbol: '₦', decimalDigits: 0);
    final s = _selectedStudent!;
    final owes = _outstandingBalance > 0;
    return THero(
      color: owes ? TD.yellow(d) : TD.mint(d),
      label: owes ? "Outstanding balance" : "Nothing owed",
      value: f.format(_outstandingBalance),
      caption: "$_globalTerm, $_globalSession",
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
          decoration: BoxDecoration(
            color: TD.chip(d),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(
            children: [
              TAvatar(name: (s['first_name'] ?? '').toString(), size: 40, background: TD.card(d)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _fullName(s),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TD.t(d).copyWith(fontSize: 15),
                    ),
                    Text(
                      [
                        (s['class_level'] ?? '').toString(),
                        if ((s['admission_no'] ?? '').toString().isNotEmpty) s['admission_no'].toString(),
                      ].where((e) => e.isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TD.u(d, size: 12.5),
                    ),
                  ],
                ),
              ),
              TPill(
                "Change",
                small: true,
                background: TD.card(d),
                onTap: _isProcessing ? null : _clearSelectedStudent,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPaymentForm(bool d) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildBalanceCard(d),
        const TLabel("Payment details"),
        if (_availableFeeOptions.isEmpty)
          TCard(
            color: TD.mint(d),
            leading: TChip(icon: Icons.check_circle_rounded, color: TD.success(d)),
            title: "All fees for this term are paid",
            titleColor: TD.success(d),
            subtitle: "There is nothing left to record for this student.",
          )
        else
          DropdownButtonFormField<String>(
            initialValue: _selectedCategory,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: "What is this payment for?",
              prefixIcon: Icon(Icons.list_alt_rounded),
            ),
            items: _availableFeeOptions
                .map(
                  (e) => DropdownMenuItem<String>(
                    value: e['name'],
                    child: Text(e['display'], overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (val) {
              setState(() => _selectedCategory = val);
              if (val != null) _autoFillAmount(val);
            },
          ),
        const SizedBox(height: 14),
        TextField(
          controller: _amountController,
          keyboardType: InputKind.money,
          inputFormatters: InputKind.amount,
          style: TD.h(d, size: 24),
          decoration: const InputDecoration(
            labelText: "Amount",
            prefixText: "₦ ",
          ),
        ),
        const SizedBox(height: 14),
        Text("Paid by", style: TD.u(d, size: 13)),
        const SizedBox(height: 8),
        TChoiceRow(
          options: const ["Cash", "Bank Transfer", "POS"],
          selected: _paymentMethod,
          onSelected: (v) => setState(() => _paymentMethod = v),
        ),
        const SizedBox(height: 28),
        TButton(
          _selectedCategory == null ? "Fees completed" : "Record payment",
          icon: Icons.check_circle_rounded,
          loading: _isProcessing,
          onPressed: (_isProcessing || _selectedCategory == null) ? null : _processPayment,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    if (_isLoading) return const TLoading(title: "Record payment");

    return TPage(
      title: "Record payment",
      children: [
        TMaxWidth(
          maxWidth: 640,
          child: _selectedStudent == null ? _buildPicker(d) : _buildPaymentForm(d),
        ),
      ],
    );
  }
}

class _ClassRosterSheet extends StatefulWidget {
  final Map<String, dynamic> schoolClass;
  final String schoolId;
  final Function(Map<String, dynamic>) onStudentSelected;

  const _ClassRosterSheet({
    required this.schoolClass,
    required this.schoolId,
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
    final d = TD.dark(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text("${widget.schoolClass['name']}", style: TD.h(d, size: 22)),
          Text("Pick a student", style: TD.u(d)),
          const SizedBox(height: 14),
          Flexible(
            child: _isLoading
                ? Padding(
                    padding: const EdgeInsets.all(40),
                    child: Center(
                      child: CircularProgressIndicator(strokeWidth: 2.6, color: TD.ink(d)),
                    ),
                  )
                : _students.isEmpty
                ? const TEmpty(
                    icon: Icons.groups_rounded,
                    title: "No students",
                    message: "This class has no students yet.",
                  )
                : SingleChildScrollView(
                    child: TGroup(
                      children: [
                        for (final s in _students)
                          TRow(
                            leading: TAvatar(name: (s['first_name'] ?? '').toString(), size: 42),
                            title: "${s['first_name'] ?? ''} ${s['last_name'] ?? ''}".trim(),
                            subtitle: (s['admission_no'] ?? 'No admission number').toString(),
                            chevron: true,
                            onTap: () => widget.onStudentSelected(s),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
