/// Remarks chosen by a student's average score, for filling a whole class's
/// report-card remarks at once. Nothing here saves anything: the screen fills
/// the remarks on the phone and the admin checks them before tapping Save.
class RemarkBand {
  /// The lowest average score (out of 100) that gets [text].
  final double min;
  final String text;
  const RemarkBand(this.min, this.text);
}

class RemarkBands {
  /// Starting bands, close to the usual Nigerian grading. The admin can
  /// change every score and every remark before applying them.
  static const defaults = <RemarkBand>[
    RemarkBand(70, 'Excellent result. Keep it up.'),
    RemarkBand(60, 'Very good result. Keep working hard.'),
    RemarkBand(50, 'Good result. There is room to do even better.'),
    RemarkBand(45, 'Fair result. More effort is needed.'),
    RemarkBand(40, 'A pass. Needs to work much harder.'),
    RemarkBand(0, 'Poor result. Needs serious improvement.'),
  ];

  /// The remark for [score]: the band with the highest minimum that the
  /// score reaches. Null when there is no score or no band covers it.
  static String? remarkFor(double? score, List<RemarkBand> bands) {
    if (score == null || score.isNaN) return null;
    RemarkBand? best;
    for (final b in bands) {
      if (b.text.trim().isEmpty) continue;
      if (score >= b.min && (best == null || b.min > best.min)) best = b;
    }
    return best?.text.trim();
  }

  /// A student's average from their subject totals, as the broadsheet works
  /// it out: the mean of the subject totals. Null with no subjects.
  static double? averageOf(Iterable<num?> subjectTotals) {
    final list = [for (final t in subjectTotals) if (t != null) t.toDouble()];
    if (list.isEmpty) return null;
    return list.reduce((a, b) => a + b) / list.length;
  }
}
