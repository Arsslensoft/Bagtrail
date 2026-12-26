import 'package:uuid/uuid.dart';

const _uuid = Uuid();

/// A random RFC 4122 v4 id, as `crypto.randomUUID()` made them.
String generateId() => _uuid.v4();
