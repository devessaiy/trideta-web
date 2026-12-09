import 'package:supabase_flutter/supabase_flutter.dart';

/// Reads every row a query matches, page by page.
///
/// One request to the database returns at most 1,000 rows, and anything past
/// that is silently left out. Use this for any list that can grow past 1,000
/// (a whole school's students or payments, a class's scores for a session).
///
/// [query] must build a fresh query each time it is called. Rows are ordered
/// by [orderBy] (a unique column, `id` by default) so pages never overlap.
Future<List<Map<String, dynamic>>> fetchAllRows(
  PostgrestTransformBuilder<PostgrestList> Function() query, {
  String orderBy = 'id',
  int pageSize = 1000,
}) async {
  final out = <Map<String, dynamic>>[];
  var from = 0;
  while (true) {
    final page = await query()
        .order(orderBy, ascending: true)
        .range(from, from + pageSize - 1);
    out.addAll(page);
    if (page.length < pageSize) break;
    from += pageSize;
  }
  return out;
}
