import 'package:supabase_flutter/supabase_flutter.dart';

/// The database's own explanation of why it refused a change, in plain words
/// for the user (without the internal code in front, e.g. "RESULTS_PUBLISHED:").
String friendlyDbMessage(Object e) {
  String msg = e is PostgrestException ? e.message : e.toString();
  msg = msg.replaceFirst(RegExp(r'^(Exception|PostgrestException)[:(]\s*'), '');
  final m = RegExp(r'^[A-Z][A-Z_]+:\s*').firstMatch(msg);
  if (m != null) msg = msg.substring(m.end);
  return msg.trim();
}

/// True when the database refused the change because the results have been
/// published (and so are locked).
bool isResultsLocked(Object e) =>
    (e is PostgrestException ? e.message : e.toString()).contains(
      'RESULTS_PUBLISHED',
    );

/// True when the database refused a premium-only choice.
bool isPremiumRequired(Object e) =>
    (e is PostgrestException ? e.message : e.toString()).contains(
      'PREMIUM_REQUIRED',
    );
