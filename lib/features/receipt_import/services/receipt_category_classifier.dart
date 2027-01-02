import 'package:hive/hive.dart';
import 'package:spendly/core/services/hive_service.dart';
import 'package:spendly/core/utils/schema_validator.dart';
import 'package:spendly/models/expense.dart';

typedef MerchantCategoryBoxReader = Box<dynamic> Function();

class ReceiptCategoryClassifier {
  static const List<String> validUiCategories = [
    'Food',
    'Groceries',
    'Petrol',
    'Recharges',
    'Travel',
    'Gas',
    'Electricity',
    'Medical',
    'Insurances',
    'Rent',
    'Shopping',
    'Entertainment',
    'Education',
    'College',
    'Others',
  ];

  static final Map<String, List<String>> _keywordRules = {
    'Food': [
      'zomato',
      'swiggy',
      'eatsure',
      'dominos',
      'pizza',
      'burger',
      'kfc',
      'mcdonald',
      'subway',
      'starbucks',
      'cafe',
      'coffee',
      'tea',
      'chai',
      'juice',
      'lassi',
      'shake',
      'bakery',
      'sweet',
      'restaurant',
      'dhaba',
      'hotel',
      'biryani',
      'dosa',
      'idli',
      'canteen',
      'tiffin',
      'lunch',
      'dinner',
      'breakfast',
      'snacks',
      'food',
    ],
    'Groceries': [
      'blinkit',
      'zepto',
      'instamart',
      'bigbasket',
      'bbnow',
      'dmart',
      'reliance smart',
      'jiomart',
      'more supermarket',
      'spencer',
      'kirana',
      'provision',
      'grocery',
      'groceries',
      'supermarket',
      'vegetables',
      'fruits',
      'milk',
      'dairy',
      'amul',
      'mother dairy',
      'ration',
    ],
    'Petrol': [
      'petrol',
      'diesel',
      'fuel',
      'hpcl',
      'bpcl',
      'iocl',
      'indian oil',
      'bharat petroleum',
      'hindustan petroleum',
      'shell',
      'nayara',
      'essar',
      'jio-bp',
      'pump',
      'ev charging',
    ],
    'Recharges': [
      'jio',
      'airtel',
      'vodafone',
      'vi ',
      'bsnl',
      'recharge',
      'prepaid',
      'postpaid',
      'dth',
      'tata play',
      'dish tv',
      'sun direct',
      'broadband',
      'fiber',
      'wifi',
    ],
    'Travel': [
      'uber',
      'ola',
      'rapido',
      'namma yatri',
      'irctc',
      'indigo',
      'air india',
      'vistara',
      'akasa',
      'spicejet',
      'makemytrip',
      'goibibo',
      'redbus',
      'metro',
      'rail',
      'railway',
      'fastag',
      'toll',
      'parking',
      'auto',
      'cab',
      'taxi',
      'bus',
      'flight',
      'train',
    ],
    'Gas': [
      'indane',
      'hp gas',
      'bharatgas',
      'bharat gas',
      'mahanagar gas',
      'igl',
      'adani total gas',
      'gujarat gas',
      'lpg',
      'cylinder',
      'piped gas',
      'png',
    ],
    'Electricity': [
      'electricity',
      'electric',
      'bescom',
      'tata power',
      'adani electricity',
      'mseb',
      'mahavitaran',
      'uppcl',
      'bses',
      'cesc',
      'torrent power',
      'dgvcl',
      'pgvcl',
      'mgvcl',
      'ugvcl',
      'power bill',
      'light bill',
    ],
    'Medical': [
      'apollo',
      'pharmeasy',
      '1mg',
      'tata 1mg',
      'netmeds',
      'medplus',
      'pharmacy',
      'chemist',
      'medical',
      'medicine',
      'hospital',
      'clinic',
      'doctor',
      'dr ',
      'diagnostic',
      'pathology',
      'lab',
      'dental',
      'health',
      'practo',
    ],
    'Insurances': [
      'lic',
      'insurance',
      'acko',
      'digit',
      'hdfc ergo',
      'icici lombard',
      'sbi life',
      'hdfc life',
      'max life',
      'bajaj allianz',
      'star health',
      'policybazaar',
      'premium',
    ],
    'Rent': [
      'rent',
      'landlord',
      'house rent',
      'flat rent',
      'pg rent',
      'hostel rent',
      'nobroker',
      'maintenance',
      'society',
    ],
    'Shopping': [
      'amazon',
      'flipkart',
      'myntra',
      'ajio',
      'nykaa',
      'meesho',
      'tatacliq',
      'croma',
      'reliance digital',
      'vijay sales',
      'decathlon',
      'westside',
      'zudio',
      'zara',
      'h&m',
      'uniqlo',
      'mall',
      'store',
      'shopping',
    ],
    'Entertainment': [
      'bookmyshow',
      'pvr',
      'inox',
      'cinepolis',
      'netflix',
      'prime video',
      'hotstar',
      'spotify',
      'youtube',
      'cinema',
      'movie',
      'theatre',
      'gaming',
      'steam',
      'playstation',
    ],
    'Education': [
      'udemy',
      'coursera',
      'byjus',
      'unacademy',
      'physics wallah',
      'khan',
      'tuition',
      'coaching',
      'books',
      'stationery',
      'school',
      'exam',
      'course',
      'education',
    ],
    'College': [
      'college',
      'university',
      'institute',
      'campus',
      'semester',
      'hostel',
      'mess',
      'library',
      'dean',
    ],
  };

  final MerchantCategoryBoxReader _boxReader;

  ReceiptCategoryClassifier({MerchantCategoryBoxReader? boxReader})
      : _boxReader = boxReader ?? (() => HiveService.merchantCategories);

  static String normalizeMerchantKey(String? raw) {
    if (raw == null) return '';
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9@\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Predicts category using strictly user-scoped precedence:
  /// 1. Active user's learned corrections (`HiveService.merchantCategories`)
  /// 2. Active user's past expenses (`userExpenses`)
  /// 3. Curated Indian UPI merchant/keyword dictionary
  /// 4. Fallback: 'Others'
  String classify({
    String? merchantOrPayee,
    String? upiId,
    String? note,
    List<Expense> userExpenses = const [],
  }) {
    final merchantKey = normalizeMerchantKey(merchantOrPayee);
    final upiKey = normalizeMerchantKey(upiId);
    final noteKey = normalizeMerchantKey(note);

    // 1. User-scoped learned preferences
    try {
      final box = _boxReader();
      if (merchantKey.isNotEmpty) {
        final learned = box.get('merchant:$merchantKey') as String?;
        if (_isValidUiCategory(learned)) return learned!;
      }
      if (upiKey.isNotEmpty) {
        final learnedUpi = box.get('upi:$upiKey') as String?;
        if (_isValidUiCategory(learnedUpi)) return learnedUpi!;
      }
    } catch (_) {
      // Ignore if Hive box unavailable in tests
    }

    // 2. Active user's historical expenses (strictly same user)
    if (merchantKey.isNotEmpty && userExpenses.isNotEmpty) {
      final counts = <String, int>{};
      for (final exp in userExpenses) {
        final descNorm = normalizeMerchantKey(exp.description);
        if (descNorm.isEmpty) continue;
        if (descNorm == merchantKey ||
            descNorm.contains(merchantKey) ||
            merchantKey.contains(descNorm)) {
          if (_isValidUiCategory(exp.category)) {
            counts[exp.category] = (counts[exp.category] ?? 0) + 1;
          }
        }
      }
      if (counts.isNotEmpty) {
        final sorted = counts.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        return sorted.first.key;
      }
    }

    // 3. Keyword / merchant dictionary (check note first when present, then merchant + UPI)
    final combinedOrder = [noteKey, merchantKey, upiKey];
    for (final text in combinedOrder) {
      if (text.isEmpty) continue;
      for (final entry in _keywordRules.entries) {
        for (final kw in entry.value) {
          if (text.contains(kw)) {
            return entry.key;
          }
        }
      }
    }

    return 'Others';
  }

  /// Stores a learned correction strictly inside the active user's Hive namespace.
  Future<void> learnCorrection({
    String? merchantOrPayee,
    String? upiId,
    required String category,
  }) async {
    if (!_isValidUiCategory(category)) return;
    try {
      final box = _boxReader();
      final merchantKey = normalizeMerchantKey(merchantOrPayee);
      final upiKey = normalizeMerchantKey(upiId);
      if (merchantKey.isNotEmpty) {
        await box.put('merchant:$merchantKey', category);
      }
      if (upiKey.isNotEmpty) {
        await box.put('upi:$upiKey', category);
      }
    } catch (_) {
      // Never block save flow
    }
  }

  bool _isValidUiCategory(String? cat) {
    if (cat == null) return false;
    if (!validUiCategories.contains(cat)) return false;
    return SchemaValidator.validCategories.contains(cat.toLowerCase());
  }
}
