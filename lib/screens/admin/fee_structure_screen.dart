import 'dart:convert';
import 'package:trideta_v2/widgets/t_widgets.dart';
import 'package:trideta_v2/utils/input_kind.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/utils/auth_error_handler.dart';
import 'package:trideta_v2/utils/db_messages.dart';
import 'package:trideta_v2/utils/resilient_request.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:trideta_v2/services/lookup_cache.dart';

class FeeStructureScreen extends StatefulWidget {
  const FeeStructureScreen({super.key});

  @override
  State<FeeStructureScreen> createState() => _FeeStructureScreenState();
}

class _FeeStructureScreenState extends State<FeeStructureScreen>
    with AuthErrorHandler {
  final _supabase = Supabase.instance.client;

  String? _schoolId;

  // Stores the complete class data mapped to the Global Calendar
  List<Map<String, dynamic>> _schoolClassesData = [];

  // 🚨 ENGINE SWAP: State variables for Fees (No Streams)
  List<Map<String, dynamic>> _fees = [];
  bool _isLoading = true;
  bool _hasError = false;
  String _userRole = 'bursar';

  // Anti-Clutter Dashboard Filters
  String _filterSession = "2025/2026";
  String _filterTerm = "1st Term";

  @override
  void initState() {
    super.initState();
    _loadSchoolConfiguration();
  }

  // ignore: unused_element
  List<String> _generateDynamicSessions() {
    int currentYear = DateTime.now().year;
    List<String> sessions = [];
    for (int y = 2023; y <= currentYear + 10; y++) {
      sessions.add("$y/${y + 1}");
    }
    if (!sessions.contains(_filterSession) && _filterSession.isNotEmpty) {
      sessions.add(_filterSession);
      sessions.sort();
    }
    return sessions;
  }

  Future<void> _loadSchoolConfiguration() async {
    if (mounted) setState(() => _isLoading = true);
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      final profile = await _supabase
          .from('profiles')
          .select('school_id, role')
          .eq('id', user.id)
          .single();

      _schoolId = profile['school_id'];
      _userRole = profile['role']?.toString().toLowerCase() ?? 'bursar';

      if (_schoolId != null) {
        final schoolData = await _supabase
            .from('schools')
            .select('current_session, current_term')
            .eq('id', _schoolId!)
            .maybeSingle();

        String globalSession = "2025/2026";
        String globalTerm = "1st Term";

        if (schoolData != null) {
          globalSession = schoolData['current_session'] ?? "2025/2026";
          globalTerm = schoolData['current_term'] ?? "1st Term";

          _filterSession = globalSession;
          _filterTerm = globalTerm;
        }

        final classesData = await _supabase
            .from('classes')
            .select('id, name')
            .eq('school_id', _schoolId!)
            .order('list_order', ascending: true);

        if (mounted) {
          setState(() {
            _schoolClassesData = List<Map<String, dynamic>>.from(classesData)
                .map((c) {
                  return {
                    'id': c['id'].toString(),
                    'name': c['name'].toString(),
                    'current_session': globalSession,
                    'current_term': globalTerm,
                  };
                })
                .toList();
          });
        }

        await _fetchFees(); // 🚨 Fetch the fees using the new standard fetch call
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _hasError = true;
        });
      }
    }
  }

  // 🚨 STABLE FETCH ENGINE FOR FEES
  Future<void> _fetchFees() async {
    if (_schoolId == null) return;
    try {
      final query = _supabase
          .from('fee_structures')
          .select()
          .eq('school_id', _schoolId!)
          .eq('academic_session', _filterSession);

      // Apply term filter unless it is 'All Terms'
      final rawFees = _filterTerm == "All Terms"
          ? await query
          : await query.eq('academic_term', _filterTerm);

      if (mounted) {
        setState(() {
          _fees = List<Map<String, dynamic>>.from(rawFees);
          _isLoading = false;
          _hasError = false;
        });
      }
    } catch (e) {
      debugPrint("Fees Fetch Error: $e");
      if (mounted) {
        setState(() {
          _isLoading = false;
          _hasError = true;
        });
      }
    }
  }

  Future<void> _handleRefresh() async {
    await _loadSchoolConfiguration();
  }

  // ===========================================================================
  // 🚨 SMART DELETION & WALLET REFUND ENGINE (UNTOUCHED)
  // ===========================================================================
  Future<void> _deleteFee(String id, String feeName) async {
    int? action = await showDialog<int>(
      context: context,
      builder: (ctx) {
        final d = TD.dark(ctx);
        return TDialog(
          icon: Icons.delete_outline_rounded,
          danger: true,
          title: "Delete fee",
          message:
              "You are about to delete '$feeName'. What should happen to students who already paid it?",
          content: TGroup(
            color: TD.card(d),
            children: [
              TRow(
                leading: TChip(icon: Icons.account_balance_wallet_rounded, size: 40, color: TD.success(d)),
                title: "Refund to wallets",
                subtitle: "Credit what was paid to each student's wallet. It clears debt or pays future fees.",
                subtitleLines: 4,
                onTap: () => Navigator.pop(ctx, 2),
              ),
              TRow(
                leading: TChip(icon: Icons.delete_forever_rounded, size: 40, color: TD.danger(d)),
                title: "Delete without refund",
                titleColor: TD.danger(d),
                subtitle: "Payments stay in the records but no longer count. No money is refunded.",
                subtitleLines: 4,
                onTap: () => Navigator.pop(ctx, 1),
              ),
            ],
          ),
          actions: [
            Expanded(
              child: TButton("Cancel", secondary: true, height: 52, onPressed: () => Navigator.pop(ctx, 0)),
            ),
          ],
        );
      },
    );

    if (action == null || action == 0) return;

    setState(() => _isLoading = true);

    try {
      // One all-or-nothing database step: credits the wallets (refund only)
      // and removes the fee (its payments are kept, marked voided). If the connection
      // drops and this is retried, the second call finds the fee already
      // gone and changes nothing, so nobody is credited twice.
      final result = await retryIdempotent(
        () async => await _supabase.rpc(
          'delete_fee',
          params: {'p_fee_id': id, 'p_refund': action == 2},
        ),
        timeout: const Duration(seconds: 30),
      );
      final bool notFound = result is Map && result['status'] == 'not_found';
      // Balances changed: finance screens reload them at once.
      FinanceSignal.changed();

      if (mounted) {
        showSuccessDialog(
          notFound ? "Nothing Changed" : "Fee Removed",
          notFound
              ? "This fee was already removed. Nothing was changed and nobody was credited twice."
              : action == 2
              ? "'$feeName' has been deleted and payments were safely credited to the students' wallets."
              : "'$feeName' has been removed without refunds. Its payment records are kept for the school's records.",
        );
        _fetchFees(); // Refresh after delete
      }
    } catch (e) {
      if (mounted) {
        showAuthErrorDialog(
          e is PostgrestException
              ? friendlyDbMessage(e)
              : "An error occurred while deleting the fee. Please try again.",
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final bool isAdmin = _userRole == 'admin';
    final title = isAdmin ? "Fee structure" : "Fee structure";

    if (_isLoading && _fees.isEmpty) return TLoading(title: title);

    final f = NumberFormat.currency(symbol: '₦', decimalDigits: 0);
    final double total = _fees.fold(0.0, (s, r) => s + ((r['amount'] ?? 0) as num).toDouble());

    return TPage(
      title: title,
      onRefresh: _handleRefresh,
      trailing: isAdmin
          ? TRoundButton(
              icon: Icons.add_rounded,
              background: TD.ink(d),
              color: TD.onInk(d),
              tooltip: "Add fee",
              onTap: () => _showAddFeeModal(TD.ink(d), null),
            )
          : null,
      children: [
        TMaxWidth(
          child: _hasError && _fees.isEmpty
              ? TEmpty(
                  icon: Icons.wifi_off_rounded,
                  title: "Could not load fees",
                  message: "Check your connection and pull down to try again.",
                )
              : _fees.isEmpty
              ? _buildEmptyState(d)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    THero(
                      color: TD.yellow(d),
                      label: "${_fees.length} fee items",
                      value: f.format(total),
                      caption: "Sum of all listed fees",
                      trailing: TChip(icon: Icons.account_balance_rounded, size: 44),
                    ),
                    const TLabel("Fees"),
                    for (var i = 0; i < _fees.length; i++)
                      _CollapsibleFeeRuleTile(
                        rule: _fees[i],
                        index: i,
                        isAdmin: isAdmin,
                        onEdit: (rule) => _showAddFeeModal(TD.ink(d), rule),
                        onDelete: (id, name) => _deleteFee(id, name),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  void _showAddFeeModal(Color primaryColor, Map<String, dynamic>? initialData) {
    showTSheet(
      context,
      builder: (context) => AddFeeForm(
        schoolId: _schoolId!,
        schoolClassesData: _schoolClassesData,
        primaryColor: primaryColor,
        initialData: initialData,
        onSuccess: (name, isEdit) {
          showSuccessDialog(
            isEdit ? "Fee Updated" : "Fee Added",
            isEdit
                ? "'$name' rule has been updated successfully."
                : "'$name' rule has been added to the structure.",
          );
          _fetchFees();
        },
      ),
    );
  }

  Widget _buildEmptyState(bool d) {
    return TEmpty(
      icon: Icons.account_balance_rounded,
      title: "No fees yet",
      message: _userRole == 'admin'
          ? "Tap + to add the first fee, e.g. Tuition."
          : "The school has not added any fees.",
    );
  }
}

/// One fee: pastel card with amount; tap to see who it applies to.
class _CollapsibleFeeRuleTile extends StatefulWidget {
  final Map<String, dynamic> rule;
  final int index;
  final bool isAdmin;
  final Function(Map<String, dynamic>) onEdit;
  final Function(String, String) onDelete;

  const _CollapsibleFeeRuleTile({
    required this.rule,
    required this.index,
    required this.isAdmin,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  State<_CollapsibleFeeRuleTile> createState() => _CollapsibleFeeRuleTileState();
}

class _CollapsibleFeeRuleTileState extends State<_CollapsibleFeeRuleTile> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final f = NumberFormat.currency(symbol: '₦', decimalDigits: 0);
    final String displaySession = widget.rule['academic_session'] ?? 'Unknown session';
    final String displayTerm = widget.rule['academic_term'] ?? 'All Terms';

    List<dynamic> parsedClasses = [];
    List<dynamic> parsedCategories = [];
    try {
      parsedClasses = widget.rule['applicable_classes'] is String
          ? jsonDecode(widget.rule['applicable_classes'])
          : (widget.rule['applicable_classes'] ?? []);
      parsedCategories = widget.rule['applicable_categories'] is String
          ? jsonDecode(widget.rule['applicable_categories'])
          : (widget.rule['applicable_categories'] ?? []);
    } catch (e) {
      // Fallback
    }

    return TCard(
      color: TD.pastel(widget.index, d),
      onTap: () => setState(() => _isExpanded = !_isExpanded),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TChip(icon: Icons.payments_rounded, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.rule['fee_name'] ?? 'Fee item',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TD.t(d),
                    ),
                    const SizedBox(height: 2),
                    Text("$displaySession · $displayTerm", style: TD.u(d, size: 13)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                f.format((widget.rule['amount'] ?? 0) as num),
                style: TD.h(d, size: 17),
              ),
              if (widget.isAdmin)
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert_rounded, color: TD.ink(d)),
                  onSelected: (val) {
                    if (val == 'edit') {
                      widget.onEdit(widget.rule);
                    } else if (val == 'delete') {
                      widget.onDelete(widget.rule['id'].toString(), widget.rule['fee_name'] ?? 'Fee');
                    }
                  },
                  itemBuilder: (ctx) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [Icon(Icons.edit_rounded, size: 18), SizedBox(width: 10), Text("Edit")],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline_rounded, size: 18, color: TD.danger(d)),
                          const SizedBox(width: 10),
                          Text("Delete", style: TextStyle(color: TD.danger(d))),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 250),
            crossFadeState: _isExpanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            firstChild: const SizedBox(width: double.infinity, height: 0),
            secondChild: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("Classes", style: TD.u(d, size: 12.5)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (parsedClasses.isEmpty) const TPill("All classes", small: true),
                      for (final c in parsedClasses) TPill(c.toString(), small: true),
                    ],
                  ),
                  if (parsedCategories.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text("Only for", style: TD.u(d, size: 12.5)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [for (final c in parsedCategories) TPill(c.toString(), small: true)],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 🚨 ADD/EDIT FEE FORM (UNTOUCHED)
// ============================================================================
class AddFeeForm extends StatefulWidget {
  final String schoolId;
  final List<Map<String, dynamic>> schoolClassesData;
  final Function(String, bool) onSuccess;
  final Color primaryColor;
  final Map<String, dynamic>? initialData;

  const AddFeeForm({
    super.key,
    required this.schoolId,
    required this.schoolClassesData,
    required this.onSuccess,
    required this.primaryColor,
    this.initialData,
  });

  @override
  State<AddFeeForm> createState() => _AddFeeFormState();
}

class _AddFeeFormState extends State<AddFeeForm> with AuthErrorHandler {
  final _supabase = Supabase.instance.client;
  final _titleController = TextEditingController();
  final _amountController = TextEditingController();

  List<String> _selectedClasses = [];
  final List<String> _allCategories = [
    "Regular",
    "Transfer",
    "Scholarship",
    "Special",
    "Staff Child",
    "Orphan",
  ];
  List<String> _selectedCategories = [];

  String _selectedSession = "2025/2026";
  String _selectedTerm = "1st Term";
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialData != null) {
      _titleController.text = widget.initialData!['fee_name'] ?? '';
      _amountController.text = widget.initialData!['amount']?.toString() ?? '';
      _selectedSession = widget.initialData!['academic_session'] ?? '2025/2026';
      _selectedTerm = widget.initialData!['academic_term'] ?? '1st Term';

      try {
        var rawClasses = widget.initialData!['applicable_classes'];
        List<dynamic> initialClasses = rawClasses is String
            ? jsonDecode(rawClasses)
            : (rawClasses ?? []);
        _selectedClasses = initialClasses.map((e) => e.toString()).toList();

        var rawCats = widget.initialData!['applicable_categories'];
        List<dynamic> initialCats = rawCats is String
            ? jsonDecode(rawCats)
            : (rawCats ?? []);
        _selectedCategories = initialCats.map((e) => e.toString()).toList();
      } catch (e) {
        // Fallback
      }
    } else {
      if (widget.schoolClassesData.isNotEmpty) {
        _selectedSession = widget.schoolClassesData.first['current_session'];
        _selectedTerm = widget.schoolClassesData.first['current_term'];
      }
    }
  }

  List<String> _generateDynamicSessions() {
    int currentYear = DateTime.now().year;
    List<String> sessions = [];
    for (int y = 2023; y <= currentYear + 10; y++) {
      sessions.add("$y/${y + 1}");
    }
    if (!sessions.contains(_selectedSession) && _selectedSession.isNotEmpty) {
      sessions.add(_selectedSession);
      sessions.sort();
    }
    return sessions;
  }

  Future<void> _saveFeeRule() async {
    if (_titleController.text.isEmpty ||
        _amountController.text.isEmpty ||
        _selectedClasses.isEmpty) {
      showAuthErrorDialog(
        "Please fill all fields and select at least one class.",
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final feeName = _titleController.text;

      String rawAmount = _amountController.text
          .replaceAll(',', '')
          .replaceAll(' ', '');
      double? parsedAmount = double.tryParse(rawAmount);

      if (parsedAmount == null) {
        setState(() => _isSaving = false);
        showAuthErrorDialog(
          "Please enter a valid number for the amount (e.g. 50000).",
        );
        return;
      }

      List<String> applicableClassIds = [];

      for (String cName in _selectedClasses) {
        for (var cData in widget.schoolClassesData) {
          if (cData['name'] == cName && cData['id'] != null) {
            applicableClassIds.add(cData['id'].toString());
            break;
          }
        }
      }

      final payload = {
        'school_id': widget.schoolId,
        'fee_name': feeName,
        'amount': parsedAmount,
        'applicable_classes': _selectedClasses,
        'applicable_class_ids': applicableClassIds,
        'applicable_categories': _selectedCategories,
        'academic_session': _selectedSession,
        'academic_term': _selectedTerm,
        'class_level': _selectedClasses.join(', '),
      };

      if (widget.initialData != null) {
        await _supabase
            .from('fee_structures')
            .update(payload)
            .eq('id', widget.initialData!['id']);
      } else {
        await _supabase.from('fee_structures').insert(payload);
      }
      // Balances changed: finance screens reload them at once.
      FinanceSignal.changed();

      if (mounted) {
        Navigator.pop(context);
        widget.onSuccess(feeName, widget.initialData != null);
      }
    } catch (e) {
      setState(() => _isSaving = false);
      showAuthErrorDialog("Failed to save fee: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = TD.dark(context);
    final bool isEdit = widget.initialData != null;
    final classNames = widget.schoolClassesData.map((c) => c['name'].toString()).toList();

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(isEdit ? "Edit fee" : "New fee", style: TD.h(d, size: 24)),
          const SizedBox(height: 4),
          Text("Who pays it, how much and when.", style: TD.u(d)),
          const TLabel("Details"),
          TextField(
            controller: _titleController,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: "Fee name (e.g. Tuition)",
              prefixIcon: Icon(Icons.title_rounded, size: 20),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amountController,
            keyboardType: InputKind.money,
            inputFormatters: InputKind.amount,
            style: TD.h(d, size: 18),
            decoration: const InputDecoration(labelText: "Amount", prefixText: "₦ "),
          ),
          const SizedBox(height: 12),
          TFieldPair(
            minFieldWidth: 150,
            first: TDropdown<String>(
              label: "Session",
              items: _generateDynamicSessions(),
              value: _selectedSession,
              onChanged: (val) => setState(() => _selectedSession = val!),
            ),
            second: TDropdown<String>(
              label: "Term",
              items: const ["1st Term", "2nd Term", "3rd Term", "All Terms"],
              value: _selectedTerm,
              onChanged: (val) => setState(() => _selectedTerm = val!),
            ),
          ),
          TLabel(
            "Classes",
            trailing: GestureDetector(
              onTap: () => setState(() {
                if (_selectedClasses.length == classNames.length) {
                  _selectedClasses = [];
                } else {
                  _selectedClasses = [...classNames];
                }
              }),
              child: Text(
                _selectedClasses.length == classNames.length ? "Clear" : "Select all",
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: TD.ink(d)),
              ),
            ),
          ),
          TMultiChips(
            options: classNames,
            selected: _selectedClasses.toSet(),
            onToggle: (o) => setState(
              () => _selectedClasses.contains(o) ? _selectedClasses.remove(o) : _selectedClasses.add(o),
            ),
          ),
          const TLabel("Only for these students (optional)"),
          TMultiChips(
            options: _allCategories,
            selected: _selectedCategories.toSet(),
            onToggle: (o) => setState(
              () => _selectedCategories.contains(o) ? _selectedCategories.remove(o) : _selectedCategories.add(o),
            ),
          ),
          const SizedBox(height: 6),
          Text("Leave empty to charge every student in the classes.", style: TD.u(d, size: 12.5)),
          const SizedBox(height: 24),
          TButton(
            isEdit ? "Save changes" : "Add fee",
            loading: _isSaving,
            onPressed: _isSaving ? null : _saveFeeRule,
          ),
        ],
      ),
    );
  }
}
