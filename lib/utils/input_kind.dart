import 'package:flutter/services.dart';

/// Picks the on-screen keyboard (and capitalisation) for a text field from
/// its label, so shared field builders open the right keyboard: digits for
/// fees, amounts and scores, a phone pad for phone numbers, the "@" keyboard
/// for emails, and letters for names and words.
class InputKind {
  InputKind._();

  static bool _has(String l, List<String> words) =>
      words.any((w) => l.contains(w));

  static bool isEmail(String label) => _has(label.toLowerCase(), ['email']);

  static bool isPhone(String label) =>
      _has(label.toLowerCase(), ['phone', 'mobile', 'whatsapp', 'tel.']);

  static bool isMoney(String label) => _has(label.toLowerCase(), [
    'amount',
    'fee',
    'price',
    'cost',
    '₦',
    'naira',
    'balance',
  ]);

  static bool isNumber(String label) {
    final l = label.toLowerCase();
    if (isEmail(l) ||
        _has(l, [
          'remark',
          'feedback',
          'comment',
          'name',
          'title',
          'description',
          'category',
          'reference',
          'note',
          'reason',
        ])) {
      return false;
    }
    return isMoney(l) ||
        _has(l, [
          'score',
          'max mark',
          'marks',
          'percent',
          '%',
          'quantity',
          'number of',
          'no. of',
          'capacity',
        ]);
  }

  static TextInputType keyboard(String label, {int maxLines = 1}) {
    final l = label.toLowerCase();
    if (isEmail(l)) return TextInputType.emailAddress;
    if (isPhone(l)) return TextInputType.phone;
    if (isNumber(l)) return money;
    if (_has(l, ['website', 'url', 'link'])) return TextInputType.url;
    if (maxLines > 1) return TextInputType.multiline;
    if (_has(l, ['address'])) return TextInputType.streetAddress;
    if (_has(l, ['name', 'surname', 'designation', 'occupation'])) {
      return TextInputType.name;
    }
    return TextInputType.text;
  }

  static TextCapitalization caps(String label, {int maxLines = 1}) {
    final l = label.toLowerCase();
    if (isEmail(l) || isPhone(l) || isNumber(l)) return TextCapitalization.none;
    if (_has(l, ['website', 'url', 'link', 'password', 'username'])) {
      return TextCapitalization.none;
    }
    if (maxLines > 1) return TextCapitalization.sentences;
    if (_has(l, [
      'name',
      'surname',
      'address',
      'designation',
      'occupation',
      'title',
      'class',
      'subject',
      'city',
      'state',
    ])) {
      return TextCapitalization.words;
    }
    return TextCapitalization.sentences;
  }

  /// Money: digits and a decimal point (no commas, so parsing stays exact).
  static final List<TextInputFormatter> amount = [
    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
  ];

  /// Whole numbers only (codes, counts).
  static final List<TextInputFormatter> digits = [
    FilteringTextInputFormatter.digitsOnly,
  ];

  static const TextInputType money = TextInputType.numberWithOptions(
    decimal: true,
  );

  /// Digits-only filters for number fields; phone keeps "+" for +234.
  static List<TextInputFormatter>? formatters(String label) {
    // "Email or phone number" fields must keep letters.
    if (isEmail(label)) return null;
    if (isPhone(label)) {
      return [FilteringTextInputFormatter.allow(RegExp(r'[0-9+]'))];
    }
    if (isNumber(label)) {
      return [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
    }
    return null;
  }
}
