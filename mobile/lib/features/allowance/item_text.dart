import '../../models/product.dart';

/// Name, brand and description in lower case, for keyword rules.
String itemText(Product product) =>
    [product.name, product.brand, product.description].where((part) => part != null && part.isNotEmpty).join(' ').toLowerCase();

final _patterns = <String, RegExp>{};

/// True when [text] holds one of [keywords] as whole words, allowing a plural
/// `s`: "cable" matches "USB-C cables" but not "cabled".
bool hasKeyword(String text, Iterable<String> keywords) =>
    keywords.any((k) => _patterns.putIfAbsent(k, () => RegExp('(^|[^a-z])${RegExp.escape(k)}(e?s)?([^a-z]|\$)')).hasMatch(text));
