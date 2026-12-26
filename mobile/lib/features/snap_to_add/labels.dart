/// What the model answers for a photo of none of the things it knows.
const nothingLabel = 'nothing';

/// Things people pack that have no barcode, or none worth finding: offered as
/// one tap under every photo, since the model takes some for one another.
const commonItems = [
  'Phone charger',
  'USB cable',
  'Travel adapter',
  'Power bank',
  'Headphones',
  'Earbuds',
  'Laptop charger',
  'T-shirt',
  'Underwear',
  'Socks',
  'Trousers',
  'Shorts',
  'Jumper',
  'Jacket',
  'Pyjamas',
  'Swimsuit',
  'Trainers',
  'Sandals',
  'Toothbrush',
  'Razor',
  'Hairbrush',
  'Glasses',
  'Sunglasses',
  'Passport',
  'Book',
  'Towel',
  'Umbrella',
  'Water bottle',
];

/// One of the model's classes, with its confidence.
class Category {
  const Category(this.categoryName, this.score);

  /// The name a traveller would give the item, as the model's label file has it.
  final String categoryName;

  /// 0 to 1.
  final double score;

  @override
  String toString() => 'Category($categoryName, $score)';
}

/// An item name to offer for a photo.
class Suggestion {
  const Suggestion(this.name, this.score);

  final String name;

  /// The model's confidence, 0 to 1.
  final double score;

  @override
  bool operator ==(Object other) => other is Suggestion && other.name == name && other.score == score;

  @override
  int get hashCode => Object.hash(name, score);

  @override
  String toString() => 'Suggestion($name, $score)';
}

/// The model's guesses worth offering, most likely first.
List<Suggestion> toSuggestions(Iterable<Category> categories, {int max = 4, double minScore = 0.05}) {
  final suggestions = [
    for (final (index, category) in categories.indexed)
      if (category.score >= minScore && category.categoryName != nothingLabel) (index, Suggestion(category.categoryName, category.score)),
  ];
  // Equal scores keep the order they came in.
  suggestions.sort((a, b) {
    final byScore = b.$2.score.compareTo(a.$2.score);
    return byScore != 0 ? byScore : a.$1.compareTo(b.$1);
  });
  return [for (final (_, suggestion) in suggestions.take(max)) suggestion];
}
