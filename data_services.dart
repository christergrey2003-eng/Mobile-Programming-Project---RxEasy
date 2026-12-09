import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

enum LabelError { network, timeout, rateLimited, server }

class LabelException implements Exception {
  const LabelException(this.type);
  final LabelError type;
  @override
  String toString() => 'LabelException($type)';
}

/// A label together with how the typed name was understood.
class LookupResult {
  const LookupResult({required this.label, required this.match});
  final LabelResult label;
  final NameMatch match;
}

class _Pick {
  const _Pick(this.label, this.kind, this.brandTerm);
  final LabelResult label;
  final MatchKind kind;
  final String brandTerm;
}

/// All names and labels come from openFDA and RxNorm. There is no local name list.
/// One Philippine brand name and the generic name the user gave for it.
class BrandEntry {
  const BrandEntry({required this.brand, required this.generic});
  final String brand;
  final String generic;
}

/// Philippine brands saved on this phone by earlier versions of RxEasy
/// (brand -> generic). They still work, and can be removed. New names are
/// converted automatically with RxNorm instead.
class BrandBook extends ChangeNotifier {
  static final BrandBook instance = BrandBook();

  static const String _key = 'ph_brands_v1';
  final Map<String, BrandEntry> _entries = {};

  List<BrandEntry> get entries =>
      _entries.values.toList()
        ..sort((a, b) => a.brand.toLowerCase().compareTo(b.brand.toLowerCase()));

  /// The generic name taught for a brand, or null. [normalizedBrand] is the
  /// brand after TextUtils.normalizeName.
  String? genericFor(String normalizedBrand) => _entries[normalizedBrand]?.generic;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null) {
        final data = jsonDecode(raw);
        if (data is Map) {
          data.forEach((key, value) {
            if (key is String &&
                value is Map &&
                value['brand'] is String &&
                value['generic'] is String) {
              _entries[key] = BrandEntry(
                brand: value['brand'] as String,
                generic: value['generic'] as String,
              );
            }
          });
        }
      }
    } catch (_) {
      // Unreadable storage: start with no saved brands.
    }
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          for (final e in _entries.entries)
            e.key: {'brand': e.value.brand, 'generic': e.value.generic},
        }),
      );
    } catch (_) {}
  }

  Future<void> add(String brand, String generic) async {
    final key = TextUtils.normalizeName(brand);
    if (key.isEmpty || TextUtils.normalizeName(generic).isEmpty) return;
    _entries[key] = BrandEntry(brand: brand.trim(), generic: generic.trim());
    notifyListeners();
    await _save();
  }

  Future<void> remove(String brand) async {
    if (_entries.remove(TextUtils.normalizeName(brand)) == null) return;
    notifyListeners();
    await _save();
  }
}

/// Turns a Philippine or international name into the US name using RxNorm (a free US
/// National Library of Medicine service). Any problem gives null.
class RxNormService {
  RxNormService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, String?> _cache = {};

  static const String _host = 'rxnav.nlm.nih.gov';
  static final RegExp _brackets = RegExp(r'\(.*?(\)|$)');

  /// "Cefalexin (As Monohydrate)" -> "cefalexin"
  static String cleanName(String name) => TextUtils.normalizeName(name.replaceAll(_brackets, ' '));

  /// The US ingredient name, or null if RxNorm does not know the name.
  Future<String?> usIngredientName(String name) async {
    final q = cleanName(name);
    if (q.length < 3) return null;
    if (_cache.containsKey(q)) return _cache[q];

    String? result;
    try {
      final rxcui = await _rxcui(q);
      if (rxcui != null) result = await _ingredient(rxcui);
      _cache[q] = result;
    } catch (_) {
      result = null; // not cached, so a later try can work
    }
    return result;
  }

  /// Fuzzy conversion for names RxNorm does not know exactly (misspellings,
  /// brand names). Returns up to [max] different US ingredient names, best
  /// first. Never throws.
  Future<List<String>> approximateIngredientNames(String name, {int max = 4}) async {
    final q = cleanName(name);
    if (q.length < 3) return const [];
    try {
      final data = await _getJson('/REST/approximateTerm.json', {
        'term': q,
        'maxEntries': '8',
        'option': '1',
      });
      final group = data?['approximateGroup'];
      final list = group is Map ? group['candidate'] : null;
      if (list is! List) return const [];

      final ids = <String>[];
      for (final c in list) {
        if (c is! Map || c['rxcui'] == null) continue;
        final score = double.tryParse('${c['score']}') ?? 0;
        final id = '${c['rxcui']}';
        if (score >= 40 && !ids.contains(id)) ids.add(id);
        if (ids.length >= max) break;
      }
      final names = await Future.wait(
        ids.map((id) async {
          try {
            return await _ingredient(id);
          } catch (_) {
            return null;
          }
        }),
      );
      final seen = <String>{};
      final out = <String>[];
      for (final n in names) {
        if (n != null && seen.add(TextUtils.normalizeName(n))) out.add(n);
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, dynamic>?> _getJson(String path, Map<String, String> params) async {
    final res = await _client
        .get(Uri.https(_host, path, params))
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return null;
    final data = jsonDecode(res.body);
    return data is Map ? Map<String, dynamic>.from(data) : null;
  }

  /// Exact match first, then a match that ignores word order and salts.
  Future<String?> _rxcui(String q) async {
    final data = await _getJson('/REST/rxcui.json', {'name': q, 'search': '2'});
    final group = data?['idGroup'];
    final ids = group is Map ? group['rxnormId'] : null;
    return ids is List && ids.isNotEmpty ? '${ids.first}' : null;
  }

  Future<String?> _ingredient(String rxcui) async {
    final data = await _getJson('/REST/rxcui/$rxcui/properties.json', const {});
    final props = data?['properties'];
    if (props is! Map) return null;
    final name = props['name'];
    final type = props['tty'];
    if (name is! String || name.isEmpty) return null;
    if (type == 'IN' || type == 'PIN' || type == 'MIN') return name;

    // A product or brand: look for its ingredient instead.
    final related = await _getJson('/REST/rxcui/$rxcui/related.json', {'tty': 'IN'});
    final groups = related?['relatedGroup'];
    final concepts = groups is Map ? groups['conceptGroup'] : null;
    if (concepts is List) {
      for (final g in concepts) {
        final list = g is Map ? g['conceptProperties'] : null;
        if (list is List && list.isNotEmpty && list.first is Map) {
          final n = (list.first as Map)['name'];
          if (n is String && n.isNotEmpty) return n;
        }
      }
    }
    return null;
  }
}

class OpenFdaService {
  factory OpenFdaService({http.Client? client, RxNormService? rxnorm, BrandBook? brands}) {
    final c = client ?? http.Client();
    return OpenFdaService._(c, rxnorm ?? RxNormService(client: c), brands ?? BrandBook.instance);
  }

  OpenFdaService._(this._client, this._rxnorm, this._brands);

  /// One service for the whole app, so the connection and the caches below
  /// are shared by every screen.
  static final OpenFdaService shared = OpenFdaService();

  /// Labels are large (about 100 KB or more each), so ask for few of them.
  static const int _labelLimit = 10;

  final http.Client _client;
  final RxNormService _rxnorm;
  final BrandBook _brands;
  final Map<String, List<NameSuggestion>> _suggestCache = {};
  final Map<String, LookupResult> _lookupCache = {};

  /// Optional. Run with: flutter run --dart-define=OPENFDA_KEY=your_key
  static const String _apiKey = String.fromEnvironment('OPENFDA_KEY');

  // ---------------------------------------------------------------- lookup

  /// Finds the label for a generic or US brand name. Null if none; throws [LabelException]
  /// on network or server problems.
  Future<LookupResult?> lookup(String typed) async {
    final q = TextUtils.normalizeName(typed);
    if (q.isEmpty) return null;

    // Brands saved by an earlier version come first: start from their generic name.
    final taught = _brands.genericFor(q);
    final key = taught == null ? q : '$q>$taught';

    final cached = _lookupCache[key]; // same search again: no new request
    if (cached != null) return cached;

    LookupResult? found;
    if (taught != null) {
      final r = await _find(typed.trim(), TextUtils.normalizeName(taught), rawName: taught);
      if (r != null) found = _asPhilippineBrand(typed.trim(), taught, r);
    }
    found ??= await _find(typed.trim(), q);
    if (found != null) _lookupCache[key] = found;
    return found;
  }

  LookupResult _asPhilippineBrand(String typed, String generic, LookupResult r) {
    return LookupResult(
      label: r.label,
      match: NameMatch(
        typed: typed,
        usName: r.match.usName,
        kind: MatchKind.philippineBrand,
        converted: true,
        matchedTerm: generic,
      ),
    );
  }

  /// For a name with no label: uses the RxNorm name conversion to find the
  /// likely US names, and keeps only those that have an openFDA label. The user
  /// confirms one, so a wrong guess is never shown as fact. Never throws.
  Future<List<LookupResult>> conversionCandidates(String typed) async {
    final from = TextUtils.normalizeName(typed);
    final names = await _rxnorm.approximateIngredientNames(typed);
    final results = await Future.wait(
      names.map((n) async {
        try {
          final key = TextUtils.normalizeName(n);
          if (key.isEmpty || key == from) return null;
          return await _resolve(typed.trim(), key, correctedFrom: from);
        } catch (_) {
          return null;
        }
      }),
    );
    final seen = <String>{};
    return [
      for (final r in results)
        if (r != null && seen.add(TextUtils.normalizeName(r.match.usName))) r,
    ];
  }

  /// [rawName] is the name to send to RxNorm (it may differ from [typed], for
  /// example when the search starts from a taught generic name).
  Future<LookupResult?> _find(String typed, String q, {String? rawName}) async {
    final direct = await _resolve(typed, q);
    if (direct != null) return direct;

    // A Philippine or international name, for example "paracetamol": ask the
    // US drug-name database what it is called in the US, then search that.
    final us = await _rxnorm.usIngredientName(rawName ?? typed);
    final usKey = us == null ? '' : TextUtils.normalizeName(us);
    if (usKey.isNotEmpty && usKey != q) {
      final converted = await _resolve(typed, usKey);
      if (converted != null) return converted;
    }

    // Not found: maybe a small spelling mistake. Ask openFDA for names that
    // start the same way, and pick the closest one.
    final close = await _closestName(q);
    if (close == null) return null;
    return _resolve(typed, close, correctedFrom: q);
  }

  Future<LookupResult?> _resolve(String typed, String q, {String? correctedFrom}) async {
    // 1) the exact generic name, or a brand with that name
    var raw = await _labels(
      'openfda.generic_name.exact:"${q.toUpperCase()}" openfda.brand_name:"$q"',
    );
    var pick = _choose(raw, q);

    // 2) a looser match, for names that carry a salt, such as
    //    "DIPHENHYDRAMINE HYDROCHLORIDE"
    if (pick == null) {
      raw = await _labels('openfda.generic_name:"$q" openfda.brand_name:"$q"');
      pick = _choose(raw, q);
    }
    if (pick == null) return null;

    final label = pick.label;
    final usName = label.genericName.toLowerCase();
    final typedKey = TextUtils.normalizeName(correctedFrom ?? typed);
    final corrected = correctedFrom != null;

    return LookupResult(
      label: label,
      match: NameMatch(
        typed: typed,
        usName: usName,
        kind: corrected ? MatchKind.corrected : pick.kind,
        converted: TextUtils.normalizeName(usName) != typedKey,
        matchedTerm: corrected ? TextUtils.titleCase(q) : pick.brandTerm,
      ),
    );
  }

  /// Chooses the best matching label. A generic-name match beats a brand
  /// match, and within a group the most complete label wins.
  _Pick? _choose(List<Map<String, dynamic>> raw, String q) {
    bool hasWord(String name) => ' $name '.contains(' $q ');

    int tier(Map<String, dynamic> r) {
      final of = r['openfda'] is Map ? r['openfda'] as Map : const {};
      final g = _names(of['generic_name']);
      final b = _names(of['brand_name']);
      if (g.contains(q)) return 1;
      if (g.any(hasWord)) return 2;
      if (b.contains(q)) return 3;
      if (b.any(hasWord)) return 4;
      return 0;
    }

    var bestTier = 99;
    for (final r in raw) {
      final t = tier(r);
      if (t != 0 && t < bestTier) bestTier = t;
    }
    if (bestTier == 99) return null;

    LabelResult? best;
    Map<String, dynamic>? bestRaw;
    for (final r in raw) {
      if (tier(r) != bestTier) continue;
      final label = LabelResult.fromJson(r);
      if (best == null || label.score > best.score) {
        best = label;
        bestRaw = r;
      }
    }
    if (best == null || bestRaw == null) return null;

    var brand = '';
    if (bestTier >= 3) {
      final of = bestRaw['openfda'] is Map ? bestRaw['openfda'] as Map : const {};
      final original = of['brand_name'];
      if (original is List) {
        for (final b in original.whereType<String>()) {
          final n = TextUtils.normalizeName(b);
          if (n == q || hasWord(n)) {
            brand = TextUtils.titleCase(b);
            break;
          }
        }
      }
    }
    return _Pick(best, bestTier <= 2 ? MatchKind.generic : MatchKind.brand, brand);
  }

  List<String> _names(dynamic v) =>
      v is List ? v.whereType<String>().map(TextUtils.normalizeName).toList() : <String>[];

  /// Looks for the name openFDA uses that is closest to a misspelled one.
  Future<String?> _closestName(String q) async {
    final first = q.split(' ').first;
    if (first.length < 4) return null;
    final prefix = first.substring(0, 3);

    final lists = await Future.wait([
      _countTerms('openfda.generic_name', prefix, 100),
      _countTerms('openfda.brand_name', prefix, 100),
    ]);
    final terms = [...lists[0], ...lists[1]];

    final maxDistance = q.length >= 8 ? 2 : 1;
    String? best;
    var bestDistance = maxDistance + 1;
    for (final term in terms) {
      final n = TextUtils.normalizeName(term);
      for (final candidate in {n, ...n.split(' ')}) {
        if (candidate.length < 4) continue;
        final d = TextUtils.editDistance(q, candidate);
        if (d > 0 && d < bestDistance) {
          best = candidate;
          bestDistance = d;
        }
      }
    }
    return best;
  }

  // ----------------------------------------------------------- suggestions

  /// Names that start like what the user has typed, from openFDA.
  /// Never throws: if anything goes wrong there are simply no suggestions.
  Future<List<NameSuggestion>> suggest(String typed) async {
    final q = TextUtils.normalizeName(typed);
    if (q.length < 3) return const [];
    final cached = _suggestCache[q];
    if (cached != null) return cached;

    final first = q.split(' ').first;
    try {
      final lists = await Future.wait([
        _countTerms('openfda.generic_name', first, 25),
        _countTerms('openfda.brand_name', first, 25),
      ]);
      final generic = lists[0];
      final brand = lists[1];

      List<String> pick(List<String> terms) {
        final seen = <String>{};
        final list =
            terms.where((t) {
              final n = TextUtils.normalizeName(t);
              return n.startsWith(q) || n.split(' ').any((w) => w.startsWith(q));
            }).toList()..sort((a, b) {
              final aStarts = TextUtils.normalizeName(a).startsWith(q) ? 0 : 1;
              final bStarts = TextUtils.normalizeName(b).startsWith(q) ? 0 : 1;
              if (aStarts != bStarts) return aStarts.compareTo(bStarts);
              return a.length.compareTo(b.length);
            });
        return list.where((t) => seen.add(TextUtils.normalizeName(t))).toList();
      }

      final out = <NameSuggestion>[
        for (final t in pick(generic).take(3))
          NameSuggestion(term: t, kind: SuggestionKind.generic),
        for (final t in pick(brand).take(3)) NameSuggestion(term: t, kind: SuggestionKind.brand),
      ];
      _suggestCache[q] = out;
      return out;
    } catch (_) {
      return const [];
    }
  }

  // ----------------------------------------------------------------- http

  Uri _uri(Map<String, String> params) {
    final all = Map<String, String>.of(params);
    if (_apiKey.isNotEmpty) all['api_key'] = _apiKey;
    return Uri.https('api.fda.gov', '/drug/label.json', all);
  }

  Future<http.Response> _get(Uri uri) async {
    try {
      return await _client.get(uri).timeout(const Duration(seconds: 12));
    } on TimeoutException {
      throw const LabelException(LabelError.timeout);
    } catch (_) {
      throw const LabelException(LabelError.network);
    }
  }

  /// Label records for a search. An empty list means no matches.
  Future<List<Map<String, dynamic>>> _labels(String search) async {
    final res = await _get(_uri({'search': search, 'limit': '$_labelLimit'}));
    if (res.statusCode == 404) return const [];
    if (res.statusCode == 429) {
      throw const LabelException(LabelError.rateLimited);
    }
    if (res.statusCode != 200) throw const LabelException(LabelError.server);
    try {
      // Big responses are decoded on another thread so the screen stays smooth.
      return res.body.length > 50000
          ? await compute(_parseLabels, res.body)
          : _parseLabels(res.body);
    } catch (_) {
      throw const LabelException(LabelError.server);
    }
  }

  /// Distinct values of a name field for words that start with [prefix].
  /// Returns an empty list on any problem.
  Future<List<String>> _countTerms(String field, String prefix, int limit) async {
    try {
      final res = await _get(
        _uri({'search': '$field:$prefix*', 'count': '$field.exact', 'limit': '$limit'}),
      );
      if (res.statusCode != 200) return const [];
      final data = jsonDecode(res.body);
      final results = data is Map ? data['results'] : null;
      if (results is! List) return const [];
      return results.whereType<Map>().map((e) => e['term']).whereType<String>().toList();
    } catch (_) {
      return const [];
    }
  }
}

/// Reads the label records out of an openFDA response.
List<Map<String, dynamic>> _parseLabels(String body) {
  final data = jsonDecode(body);
  final results = data is Map ? data['results'] : null;
  if (results is! List) return const [];
  return results.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
}

class AuthException implements Exception {
  const AuthException(this.message);
  final String message;
}

class AuthUser {
  const AuthUser({required this.name, required this.email});
  final String name;
  final String email;
}

/// The screens only depend on this interface, so you can swap the local
/// version below for Firebase Auth or your own server later.
abstract class AuthService {
  AuthUser? get currentUser;
  Future<void> load();
  Future<void> signIn({required String email, required String password});
  Future<void> signUp({required String name, required String email, required String password});
  Future<void> signOut();
}

/// Accounts saved on this phone only (a salted hash, never the password). They do not sync,
/// and a forgotten password cannot be recovered.
class LocalAuthService implements AuthService {
  static const String _accountsKey = 'accounts_v1';
  static const String _sessionKey = 'session_email_v1';
  static const int _rounds = 10000;

  final Map<String, Map<String, dynamic>> _accounts = {};
  AuthUser? _current;

  @override
  AuthUser? get currentUser => _current;

  static String normalizeEmail(String email) => email.trim().toLowerCase();

  static bool looksLikeEmail(String email) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim());

  @override
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_accountsKey);
      if (raw != null) {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        data.forEach((email, value) {
          if (value is Map) _accounts[email] = Map<String, dynamic>.from(value);
        });
      }
      final session = prefs.getString(_sessionKey);
      if (session != null) _current = _userFor(session);
    } catch (_) {
      // Unreadable storage: start signed out.
    }
  }

  AuthUser? _userFor(String email) {
    final account = _accounts[email];
    if (account == null) return null;
    return AuthUser(name: (account['name'] as String?) ?? '', email: email);
  }

  String _newSalt() {
    final random = Random.secure();
    return base64Url.encode(List<int>.generate(16, (_) => random.nextInt(256)));
  }

  /// 10,000 rounds take a moment, so they run on another thread.
  Future<String> _hash(String salt, String password) => compute(_hashPassword, [salt, password]);

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_accountsKey, jsonEncode(_accounts));
  }

  Future<void> _startSession(String email) async {
    _current = _userFor(email);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sessionKey, email);
    } catch (_) {
      // The user is signed in for this session even if it cannot be saved.
    }
  }

  @override
  Future<void> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    final key = normalizeEmail(email);
    if (name.trim().isEmpty) throw const AuthException('Enter your name.');
    if (!looksLikeEmail(key)) {
      throw const AuthException('Enter a valid email, like name@example.com.');
    }
    if (password.length < 8) {
      throw const AuthException('Use at least 8 characters for your password.');
    }
    if (_accounts.containsKey(key)) {
      throw const AuthException('An account with this email already exists. Log in instead.');
    }

    final salt = _newSalt();
    final hash = await _hash(salt, password);
    _accounts[key] = {'name': name.trim(), 'salt': salt, 'hash': hash};
    try {
      await _persist();
    } catch (_) {
      _accounts.remove(key);
      throw const AuthException('Could not save your account on this phone.');
    }
    await _startSession(key);
  }

  @override
  Future<void> signIn({required String email, required String password}) async {
    final key = normalizeEmail(email);
    final account = _accounts[key];
    final ok =
        account != null && account['hash'] == await _hash(account['salt'] as String, password);
    if (!ok) throw const AuthException('Incorrect email or password.');
    await _startSession(key);
  }

  @override
  Future<void> signOut() async {
    _current = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_sessionKey);
    } catch (_) {}
  }
}

/// Salted, repeated SHA-256. Takes [salt, password].
String _hashPassword(List<String> args) {
  final saltBytes = utf8.encode(args[0]);
  var digest = sha256.convert([...saltBytes, ...utf8.encode(args[1])]);
  for (var i = 0; i < LocalAuthService._rounds; i++) {
    digest = sha256.convert([...digest.bytes, ...saltBytes]);
  }
  return base64Url.encode(digest.bytes);
}

/// Sets or cancels phone notifications for a medicine.
abstract class ReminderScheduler {
  Future<void> schedule(SavedMedicine medicine);
  Future<void> cancel(SavedMedicine medicine);
}

/// My Medicine Cabinet. Saved on the phone, so it works offline.
class CabinetStore extends ChangeNotifier {
  CabinetStore({this.scheduler});

  final ReminderScheduler? scheduler;

  static const String _key = 'cabinet_v1';
  static const int maxReminders = 6;

  String _userKey = '';
  String get _storageKey => _userKey.isEmpty ? _key : '$_key:$_userKey';

  final List<SavedMedicine> _items = <SavedMedicine>[];
  int _nextId = 1;

  List<SavedMedicine> get items => List.unmodifiable(_items);
  bool get isEmpty => _items.isEmpty;
  DuplicateReport? _duplicates;

  /// Worked out once per change, not on every screen rebuild.
  DuplicateReport get duplicates => _duplicates ??= DuplicateChecker.check(_items);

  @override
  void notifyListeners() {
    _duplicates = null;
    super.notifyListeners();
  }

  /// Loads the cabinet of one account. Each account has its own cabinet.
  Future<void> load({String userKey = ''}) async {
    _userKey = userKey;
    _nextId = 1;
    _items.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null) {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        _nextId = (data['nextId'] as num?)?.toInt() ?? 1;
        final list = data['items'];
        if (list is List) {
          for (final e in list) {
            try {
              _items.add(SavedMedicine.fromJson(Map<String, dynamic>.from(e as Map)));
            } catch (_) {
              // Skip one damaged item and keep the rest.
            }
          }
        }
      }
    } catch (_) {
      // Unreadable storage: start with an empty cabinet.
    }
    notifyListeners();
    for (final m in _items) {
      try {
        await scheduler?.schedule(m); // keep alarms in step with saved data
      } catch (_) {}
    }
  }

  /// Clears the cabinet from memory and stops its reminders (for log out).
  /// The saved data stays on the phone for the next time this account logs in.
  Future<void> unload() async {
    for (final m in List<SavedMedicine>.of(_items)) {
      try {
        await scheduler?.cancel(m);
      } catch (_) {}
    }
    _items.clear();
    _userKey = '';
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _storageKey,
        jsonEncode({'nextId': _nextId, 'items': _items.map((m) => m.toJson()).toList()}),
      );
    } catch (_) {
      // The cabinet still works for this session if saving fails.
    }
  }

  SavedMedicine? byId(int id) {
    for (final m in _items) {
      if (m.id == id) return m;
    }
    return null;
  }

  SavedMedicine? findByName(String genericName) {
    final key = genericName.trim().toLowerCase();
    for (final m in _items) {
      if (m.name.trim().toLowerCase() == key) return m;
    }
    return null;
  }

  /// Saves a medicine. If it is already saved, returns the saved one.
  Future<SavedMedicine> add({
    required String typed,
    required String usName,
    required LabelResult label,
  }) async {
    final existing = findByName(label.genericName);
    if (existing != null) return existing;
    final m = SavedMedicine(id: _nextId++, typed: typed, usName: usName, label: label);
    _items.insert(0, m);
    notifyListeners();
    await _save();
    return m;
  }

  Future<void> updateNote(int id, String note) async {
    final m = byId(id);
    if (m == null) return;
    m.note = note.trim();
    notifyListeners();
    await _save();
  }

  /// The user chooses the times. This never suggests any.
  Future<void> setReminders(int id, List<ReminderTime> times, {required bool on}) async {
    final m = byId(id);
    if (m == null) return;
    final unique = times.toSet().toList()..sort();
    m.reminders = unique.take(maxReminders).toList();
    m.remindersOn = on;
    notifyListeners();
    await _save();
    await scheduler?.schedule(m);
  }

  /// Records what the user found on the FDA Philippines portal.
  Future<void> setPhStatus(int id, PhStatus status) async {
    final m = byId(id);
    if (m == null) return;
    m.phStatus = status;
    m.phCheckedAt = status == PhStatus.unchecked ? null : DateTime.now();
    notifyListeners();
    await _save();
  }

  Future<void> remove(int id) async {
    final m = byId(id);
    if (m == null) return;
    _items.remove(m);
    notifyListeners();
    try {
      await scheduler?.cancel(m);
    } catch (_) {}
    await _save();
  }
}
