import '../data/ledger.dart';

/// Kinds of spending most people have: what the category is called, other
/// names people give it, and things that belong in it.
const _kinds = [
  (
    name: 'Food',
    others: 'eating meals dining groceries snacks restaurants canteen mess',
    things:
        'snack snacks lunch dinner breakfast brunch supper meal chai tea '
        'coffee juice milk water biryani thali dosa idli vada pizza burger '
        'maggi noodles rice bread eggs egg chicken paneer fruit fruits '
        'vegetables veggies grocery groceries cafe café canteen mess swiggy '
        'zomato blinkit zepto bakery cake sweets chocolate icecream popcorn '
        'shawarma samosa parotta omelette curd paratha restaurant hotel',
  ),
  (
    name: 'Travel',
    others: 'transport commute commuting fuel cabs trips',
    things:
        'auto bus metro cab uber ola rapido petrol diesel fuel train flight '
        'scooter bike taxi toll parking ticket tickets rickshaw ferry irctc '
        'redbus',
  ),
  (
    name: 'Fun',
    others: 'entertainment movies outings leisure hobbies games',
    things:
        'movie movies cinema concert game games party bowling netflix '
        'spotify hotstar prime arcade club show museum hostel trek',
  ),
  (
    name: 'Shopping',
    others: 'clothes clothing shop',
    things:
        'tshirt shirt shoes jeans dress clothes gift gifts amazon flipkart '
        'myntra bag watch notebook notebooks book books pen stationery '
        'headphones charger slippers jacket',
  ),
  (
    name: 'Bills',
    others: 'utilities recharge rent home house household subscriptions',
    things:
        'recharge rent electricity wifi internet broadband gas maid laundry '
        'phone emi insurance maintenance deposit',
  ),
  (
    name: 'Health',
    others: 'medical medicine medicines fitness care',
    things:
        'medicine medicines doctor hospital pharmacy tablets gym haircut '
        'salon dentist test checkup',
  ),
];

/// Names for a first set of categories, for someone who has none.
const starterCategories = ['Food', 'Travel', 'Fun', 'Shopping'];

/// The words that say what [text] is, without plurals: "Medicals" and
/// "medical" are the same.
Set<String> _words(String text) => {
  for (final w in text.toLowerCase().split(
    RegExp(r'[^\p{L}\p{N}]+', unicode: true),
  ))
    if (w.length > 2)
      w.length > 3 && w.endsWith('s') ? w.substring(0, w.length - 1) : w,
};

/// Whether [word] is an everyday thing or kind of spending, not a name.
bool isThing(String word) =>
    _kindOf(_words(word)) != null || kindOfCategory(word) != null;

/// The category an expense called [name] most likely belongs in: the one you
/// gave it last time, then one you gave something sharing a word with it,
/// then one meant for such things. Null when nothing fits.
Category? guessCategory(Ledger ledger, String name) {
  final words = _words(name);
  if (words.isEmpty) return null;
  final key = name.trim().toLowerCase();
  Expense? same;
  Expense? alike;
  for (final e in ledger.expenses) {
    if (ledger.category(e.categoryId) == null) continue;
    if (e.name.toLowerCase() == key) {
      if (same == null || !e.date.isBefore(same.date)) same = e;
    } else if (_words(e.name).any(words.contains)) {
      if (alike == null || !e.date.isBefore(alike.date)) alike = e;
    }
  }
  if (same != null) return ledger.category(same.categoryId);
  for (final c in ledger.categories) {
    if (_words(c.name).any(words.contains)) return c;
  }
  final kind = _kindOf(words);
  if (kind != null) {
    for (final c in ledger.categories) {
      if (kindOfCategory(c.name) == kind.name) return c;
    }
  }
  return ledger.category(alike?.categoryId);
}

/// Which everyday kind a category called [name] is, like "Food" for
/// "Eating out", or null for one of your own.
String? kindOfCategory(String name) {
  final words = _words(name);
  for (final kind in _kinds) {
    if (words.contains(kind.name.toLowerCase()) ||
        words.any(_words(kind.others).contains)) {
      return kind.name;
    }
  }
  return _kindOf(words)?.name;
}

/// What a category for [name] could be called, when you have none for it.
String? suggestCategory(String name) => _kindOf(_words(name))?.name;

({String name, String others, String things})? _kindOf(Set<String> words) {
  for (final kind in _kinds) {
    if (_words(kind.things).any(words.contains)) return kind;
  }
  return null;
}
