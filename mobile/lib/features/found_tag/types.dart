/// "If found" tags: a QR code on the bag that holds how to reach its owner.
///
/// The code is a contact card, which the camera of any phone reads without
/// an app or a connection. So whoever scans the tag sees what is on it: the
/// owner picks what that is.
library;

import '../../core/json.dart';

/// Field limits. A code that holds all of them at their longest, in any
/// script, still prints in squares of half a millimetre, which phones read.
const foundTagLimits = (label: 50, ownerName: 30, phone: 24, email: 64, note: 100);

/// What the owner puts on a bag's tag.
class FoundTagFields {
  const FoundTagFields({required this.label, this.ownerName = '', this.phone = '', this.email = '', this.note = ''});

  /// What the bag looks like, e.g. "Black Samsonite".
  final String label;

  /// First name shown to the finder. May be empty.
  final String ownerName;

  /// How to reach the owner. A tag has one of them at least.
  final String phone;
  final String email;

  /// Message shown to the finder, e.g. "Reward offered". May be empty.
  final String note;

  bool get hasContact => phone.isNotEmpty || email.isNotEmpty;
}

/// A bag's tag, as the app keeps it in the `found_tags` record.
class FoundTag extends FoundTagFields {
  const FoundTag({
    required this.luggageId,
    required this.createdAt,
    required super.label,
    super.ownerName,
    super.phone,
    super.email,
    super.note,
  });

  FoundTag.of(FoundTagFields fields, {required this.luggageId, required this.createdAt})
    : super(label: fields.label, ownerName: fields.ownerName, phone: fields.phone, email: fields.email, note: fields.note);

  factory FoundTag.fromJson(JsonMap json) => FoundTag(
    luggageId: asString(json['luggageId']) ?? '',
    createdAt: asString(json['createdAt']) ?? '',
    label: asString(json['label']) ?? '',
    ownerName: asString(json['ownerName']) ?? '',
    phone: asString(json['phone']) ?? '',
    email: asString(json['email']) ?? '',
    note: asString(json['note']) ?? '',
  );

  final String luggageId;
  final String createdAt;

  JsonMap toJson() => {
    'luggageId': luggageId,
    'createdAt': createdAt,
    'label': label,
    'ownerName': ownerName,
    'phone': phone,
    'email': email,
    'note': note,
  };
}

/// Text as a vCard writes it (RFC 2426): a comma, a semicolon and a
/// backslash escaped, and new lines as `\n`.
String _vCardText(String text) =>
    text.replaceAll(r'\', r'\\').replaceAll(RegExp(r'\r\n|\r|\n'), r'\n').replaceAll(',', r'\,').replaceAll(';', r'\;');

/// The digits of [phone], with the + that a number for callers abroad
/// starts with; `00` becomes one.
String dialablePhone(String phone) {
  final digits = phone.replaceAll(RegExp(r'[^\d]'), '');
  if (phone.trim().startsWith('+')) return '+$digits';
  return digits.startsWith('00') ? '+${digits.substring(2)}' : digits;
}

/// What the tag's QR code holds: a contact card (vCard 3.0), which iOS and
/// Android cameras show with the number to call and the address to write to.
String foundTagCode(FoundTagFields tag) {
  final name = _vCardText(tag.ownerName.isEmpty ? 'Bag owner' : '${tag.ownerName} (bag owner)');
  final note = ['Lost bag: ${tag.label}', if (tag.note.isNotEmpty) tag.note].join('\n');
  return [
    'BEGIN:VCARD',
    'VERSION:3.0',
    'N:;$name;;;',
    'FN:$name',
    if (tag.phone.isNotEmpty) 'TEL;TYPE=CELL:${dialablePhone(tag.phone)}',
    if (tag.email.isNotEmpty) 'EMAIL:${_vCardText(tag.email)}',
    'NOTE:${_vCardText(note)}',
    'END:VCARD',
    '',
  ].join('\r\n');
}

/// Why a finder abroad couldn't call [phone], or null. Empty is fine.
String? phoneProblem(String phone) {
  if (phone.isEmpty) return null;
  final number = dialablePhone(phone);
  if (!RegExp(r'^[+\d\s().-]+$').hasMatch(phone) || !RegExp(r'^\+?\d{6,15}$').hasMatch(number)) return 'That is not a phone number.';
  return number.startsWith('+') ? null : 'Start with + and the country code, so a finder abroad can call.';
}

/// Why nobody could write to [email], or null. Empty is fine.
String? emailProblem(String email) =>
    email.isEmpty || RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email) ? null : 'That is not an email address.';
