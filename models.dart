/// One summary card (Warnings, What it's for, Possible side effects).
class CardInfo {
  CardInfo({required this.text, required this.sources});

  final String text; // empty when the label has nothing for this card
  final List<String> sources; // label sections the text came from

  bool get isEmpty => text.isEmpty;

  /// The short version shown on the card. Worked out once, not on every build.
  late final String summary = TextUtils.shorten(text);

  Map<String, dynamic> toJson() => {'text': text, 'sources': sources};

  factory CardInfo.fromJson(Map<String, dynamic> j) =>
      CardInfo(text: (j['text'] as String?) ?? '', sources: LabelResult._list(j['sources']));
}

class LabelSection {
  const LabelSection({required this.title, required this.text});
  final String title;
  final String text;

  Map<String, dynamic> toJson() => {'title': title, 'text': text};

  factory LabelSection.fromJson(Map<String, dynamic> j) =>
      LabelSection(title: (j['title'] as String?) ?? '', text: (j['text'] as String?) ?? '');
}

class LabelResult {
  const LabelResult({
    required this.genericName,
    required this.brandNames,
    required this.substances,
    required this.warnings,
    required this.uses,
    required this.sideEffects,
    required this.fullLabel,
    this.productType = '',
    this.manufacturer = '',
    this.labelDate = '',
    this.dosage = const [],
  });

  final String genericName;
  final List<String> brandNames;
  final List<String> substances; // active ingredients (for the duplicate alert later)
  final CardInfo warnings;
  final CardInfo uses;
  final CardInfo sideEffects;
  final List<LabelSection> fullLabel;

  /// US label details, shown in the medicine checker. Empty if not listed.
  final String productType; // Over-the-counter or Prescription
  final String manufacturer;
  final String labelDate; // when this label version took effect

  /// The label's dosage text. It is shown closed at the end of the full label,
  /// as label text and never as advice from RxEasy.
  final List<LabelSection> dosage;

  /// How complete this label is. Higher is better.
  int get score {
    final filled = [warnings, uses, sideEffects].where((c) => !c.isEmpty).length;
    return filled * 10 + (substances.length == 1 ? 5 : 0);
  }

  static const Map<String, String> _titles = {
    'boxed_warning': 'Boxed warning',
    'indications_and_usage': 'Uses',
    'purpose': 'Purpose',
    'dosage_and_administration': 'Dosage and administration',
    'dosage_forms_and_strengths': 'Dosage forms and strengths',
    'contraindications': 'Contraindications',
    'warnings': 'Warnings',
    'warnings_and_cautions': 'Warnings and cautions',
    'do_not_use': 'Do not use',
    'ask_doctor': 'Ask a doctor',
    'ask_doctor_or_pharmacist': 'Ask a doctor or pharmacist',
    'when_using': 'When using this product',
    'stop_use': 'Stop use',
    'pregnancy_or_breast_feeding': 'Pregnancy or breast-feeding',
    'drug_interactions': 'Drug interactions',
    'adverse_reactions': 'Adverse reactions',
    'overdosage': 'Overdose',
    'keep_out_of_reach_of_children': 'Keep out of reach of children',
  };

  // Order of the full label screen. The dosage sections follow separately,
  // closed by default, because RxEasy never gives dosing advice.
  static const List<String> _dosageKeys = [
    'dosage_and_administration',
    'dosage_forms_and_strengths',
  ];

  static const List<String> _fullOrder = [
    'boxed_warning',
    'indications_and_usage',
    'purpose',
    'contraindications',
    'warnings',
    'warnings_and_cautions',
    'do_not_use',
    'ask_doctor',
    'ask_doctor_or_pharmacist',
    'when_using',
    'stop_use',
    'pregnancy_or_breast_feeding',
    'drug_interactions',
    'adverse_reactions',
    'overdosage',
    'keep_out_of_reach_of_children',
  ];

  // Headings that openFDA repeats at the start of some sections.
  static final Map<String, RegExp> _headings = {
    'warnings': RegExp(r'^warnings?\s*[:\-]?\s+', caseSensitive: false),
    'indications_and_usage': RegExp(
      r'^(uses?|indications?\s*(and|&)\s*usage)\s*[:\-]?\s+',
      caseSensitive: false,
    ),
    'adverse_reactions': RegExp(r'^adverse\s+reactions?\s*[:\-]?\s+', caseSensitive: false),
    'purpose': RegExp(r'^purpose\s*[:\-]?\s+', caseSensitive: false),
  };

  static List<String> _list(dynamic v) => v is List
      ? v.whereType<String>().map(TextUtils.clean).where((s) => s.isNotEmpty).toList()
      : <String>[];

  static String _text(Map<String, dynamic> json, String key) {
    final v = json[key];
    var t = '';
    if (v is List) {
      t = v.whereType<String>().map(TextUtils.clean).where((s) => s.isNotEmpty).join(' ');
    } else if (v is String) {
      t = TextUtils.clean(v);
    }
    final pattern = _headings[key];
    if (pattern != null) {
      final stripped = t.replaceFirst(pattern, '');
      if (stripped.isNotEmpty) t = TextUtils.capitalizeFirst(stripped);
    }
    return t;
  }

  static CardInfo _card(Map<String, dynamic> json, List<String> keys, {required bool combine}) {
    final parts = <String>[];
    final sources = <String>[];
    for (final k in keys) {
      final t = _text(json, k);
      if (t.isEmpty) continue;
      parts.add(t);
      sources.add(_titles[k] ?? k);
      if (!combine) break;
    }
    return CardInfo(text: parts.join(' '), sources: sources);
  }

  static List<String> _unique(List<String> items) {
    final seen = <String>{};
    final out = <String>[];
    for (final i in items) {
      if (seen.add(i.toLowerCase())) out.add(i);
    }
    return out;
  }

  static String _productType(dynamic v) {
    final t = _list(v).join(' ').toUpperCase();
    if (t.contains('OTC')) return 'Over-the-counter';
    if (t.contains('PRESCRIPTION')) return 'Prescription';
    return t.isEmpty ? '' : TextUtils.titleCase(t);
  }

  static String _manufacturer(dynamic v) {
    final list = _list(v);
    if (list.isEmpty) return '';
    final m = list.first;
    if (m != m.toUpperCase()) return m;
    return m.split(' ').map(TextUtils.titleCase).join(' ');
  }

  /// "20240315" -> "March 2024"
  static String _labelDate(dynamic v) {
    if (v is! String || v.length < 6) return '';
    final year = v.substring(0, 4);
    final month = int.tryParse(v.substring(4, 6));
    const names = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    if (month == null || month < 1 || month > 12 || int.tryParse(year) == null) {
      return '';
    }
    return '${names[month - 1]} $year';
  }

  factory LabelResult.fromJson(Map<String, dynamic> json) {
    final openfda = json['openfda'] is Map
        ? Map<String, dynamic>.from(json['openfda'] as Map)
        : <String, dynamic>{};
    final generic = _list(openfda['generic_name']);
    final substances = _list(openfda['substance_name']);

    final dosage = <LabelSection>[];
    for (final k in _dosageKeys) {
      final t = _text(json, k);
      if (t.isNotEmpty) dosage.add(LabelSection(title: _titles[k] ?? k, text: t));
    }

    final full = <LabelSection>[];
    for (final k in _fullOrder) {
      final t = _text(json, k);
      if (t.isNotEmpty) full.add(LabelSection(title: _titles[k] ?? k, text: t));
    }

    return LabelResult(
      genericName: generic.isEmpty ? 'Unknown' : TextUtils.titleCase(generic.first),
      brandNames: _unique(_list(openfda['brand_name']).map(TextUtils.titleCase).toList())
          .take(3)
          .toList(),
      substances: _unique(
        (substances.isEmpty ? generic : substances).map(TextUtils.titleCase).toList(),
      ),
      // Warnings: combine every warning-type section, boxed warning first.
      warnings: _card(json, [
        'boxed_warning',
        'warnings',
        'warnings_and_cautions',
        'do_not_use',
      ], combine: true),
      uses: _card(json, ['indications_and_usage', 'purpose'], combine: false),
      // Over-the-counter labels often have no "adverse reactions", so fall
      // back to the "stop use" section.
      sideEffects: _card(json, ['adverse_reactions', 'stop_use'], combine: false),
      fullLabel: full,
      productType: _productType(openfda['product_type']),
      manufacturer: _manufacturer(openfda['manufacturer_name']),
      labelDate: _labelDate(json['effective_time']),
      dosage: dosage,
    );
  }

  /// Used to keep a label on the phone, so saved medicines work offline.
  Map<String, dynamic> toJson() => {
    'genericName': genericName,
    'brandNames': brandNames,
    'substances': substances,
    'warnings': warnings.toJson(),
    'uses': uses.toJson(),
    'sideEffects': sideEffects.toJson(),
    'fullLabel': fullLabel.map((s) => s.toJson()).toList(),
    'productType': productType,
    'manufacturer': manufacturer,
    'labelDate': labelDate,
    'dosage': dosage.map((s) => s.toJson()).toList(),
  };

  factory LabelResult.fromSaved(Map<String, dynamic> j) {
    Map<String, dynamic> map(dynamic v) =>
        v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
    final sections = j['fullLabel'];
    return LabelResult(
      genericName: (j['genericName'] as String?) ?? 'Unknown',
      brandNames: _list(j['brandNames']),
      substances: _list(j['substances']),
      warnings: CardInfo.fromJson(map(j['warnings'])),
      uses: CardInfo.fromJson(map(j['uses'])),
      sideEffects: CardInfo.fromJson(map(j['sideEffects'])),
      fullLabel: sections is List
          ? sections
                .whereType<Map>()
                .map((e) => LabelSection.fromJson(Map<String, dynamic>.from(e)))
                .toList()
          : <LabelSection>[],
      productType: (j['productType'] as String?) ?? '',
      manufacturer: (j['manufacturer'] as String?) ?? '',
      labelDate: (j['labelDate'] as String?) ?? '',
      dosage: j['dosage'] is List
          ? (j['dosage'] as List)
                .whereType<Map>()
                .map((e) => LabelSection.fromJson(Map<String, dynamic>.from(e)))
                .toList()
          : <LabelSection>[],
    );
  }
}

enum MatchKind { generic, brand, corrected, philippineBrand }

/// How RxEasy understood what the user typed. Every name comes from openFDA.
class NameMatch {
  const NameMatch({
    required this.typed,
    required this.usName,
    required this.kind,
    required this.converted,
    this.matchedTerm = '',
  });

  final String typed; // what the user typed
  final String usName; // the generic name on the label, in lowercase
  final MatchKind kind;
  final bool converted; // true when the label's name differs from what was typed
  final String matchedTerm; // the brand or corrected spelling that matched

  /// One sentence for the result screen.
  String get explanation {
    switch (kind) {
      case MatchKind.brand:
        return 'You searched \u201C$typed\u201D, a brand of $usName. '
            'Showing results for $usName.';
      case MatchKind.philippineBrand:
        return 'You searched \u201C$typed\u201D, which was saved earlier as $matchedTerm. '
            'Showing results for $usName.';
      case MatchKind.corrected:
        return 'We read \u201C$typed\u201D as \u201C$matchedTerm\u201D. '
            'Showing results for $usName.';
      case MatchKind.generic:
        return converted
            ? 'You searched \u201C$typed\u201D. Showing results for $usName.'
            : 'Showing results for $usName.';
    }
  }
}

enum SuggestionKind { generic, brand }

/// A name suggested while the user types.
class NameSuggestion {
  const NameSuggestion({required this.term, required this.kind});
  final String term;
  final SuggestionKind kind;
}

/// A reminder time chosen by the user. RxEasy never suggests times.
class ReminderTime implements Comparable<ReminderTime> {
  const ReminderTime(this.hour, this.minute);

  final int hour;
  final int minute;

  int get minutesOfDay => hour * 60 + minute;

  @override
  int compareTo(ReminderTime other) => minutesOfDay.compareTo(other.minutesOfDay);

  @override
  bool operator ==(Object other) => other is ReminderTime && other.minutesOfDay == minutesOfDay;

  @override
  int get hashCode => minutesOfDay;

  Map<String, dynamic> toJson() => {'h': hour, 'm': minute};

  factory ReminderTime.fromJson(Map<String, dynamic> j) => ReminderTime(
    (j['h'] as num).toInt().clamp(0, 23).toInt(),
    (j['m'] as num).toInt().clamp(0, 59).toInt(),
  );
}

/// What the user found on the FDA Philippines portal. RxEasy cannot read the
/// portal itself, so the user records the result.
enum PhStatus { unchecked, registered, notFound }

/// One medicine in My Medicine Cabinet. The label is stored on the phone,
/// so it opens without internet.
class SavedMedicine {
  SavedMedicine({
    required this.id,
    required this.typed,
    required this.usName,
    required this.label,
    this.note = '',
    List<ReminderTime>? reminders,
    this.remindersOn = false,
    this.phStatus = PhStatus.unchecked,
    this.phCheckedAt,
    DateTime? savedAt,
  }) : reminders = reminders ?? <ReminderTime>[],
       savedAt = savedAt ?? DateTime.now();

  final int id;
  final String typed; // what the user typed, e.g. paracetamol
  final String usName; // what was searched, e.g. acetaminophen
  final LabelResult label;
  String note;
  List<ReminderTime> reminders;
  bool remindersOn;
  PhStatus phStatus;
  DateTime? phCheckedAt;
  final DateTime savedAt;

  String get name => label.genericName;

  Map<String, dynamic> toJson() => {
    'id': id,
    'typed': typed,
    'usName': usName,
    'label': label.toJson(),
    'note': note,
    'reminders': reminders.map((r) => r.toJson()).toList(),
    'remindersOn': remindersOn,
    'phStatus': phStatus.name,
    'phCheckedAt': phCheckedAt?.toIso8601String(),
    'savedAt': savedAt.toIso8601String(),
  };

  factory SavedMedicine.fromJson(Map<String, dynamic> j) {
    final rs = j['reminders'];
    return SavedMedicine(
      id: (j['id'] as num).toInt(),
      typed: (j['typed'] as String?) ?? '',
      usName: (j['usName'] as String?) ?? '',
      label: LabelResult.fromSaved(Map<String, dynamic>.from(j['label'] as Map)),
      note: (j['note'] as String?) ?? '',
      reminders: rs is List
          ? rs
                .whereType<Map>()
                .map((e) => ReminderTime.fromJson(Map<String, dynamic>.from(e)))
                .toList()
          : <ReminderTime>[],
      remindersOn: (j['remindersOn'] as bool?) ?? false,
      phStatus: PhStatus.values.firstWhere(
        (s) => s.name == j['phStatus'],
        orElse: () => PhStatus.unchecked,
      ),
      phCheckedAt: DateTime.tryParse((j['phCheckedAt'] as String?) ?? ''),
      savedAt: DateTime.tryParse((j['savedAt'] as String?) ?? ''),
    );
  }
}

class TextUtils {
  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _sentenceEnd = RegExp(r'(?<=[.!?])\s+');
  static final RegExp _notNameChar = RegExp(r'[^a-z0-9 ]');

  /// Collapses line breaks and repeated spaces into single spaces.
  static String clean(String raw) => raw.replaceAll(_spaces, ' ').trim();

  /// "ACETAMINOPHEN" -> "Acetaminophen"
  static String titleCase(String s) {
    final t = s.trim();
    if (t.isEmpty) return t;
    return t[0].toUpperCase() + t.substring(1).toLowerCase();
  }

  static String capitalizeFirst(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  /// Keeps whole sentences up to about [maxChars]; a very long first sentence is cut at a
  /// word and ends with an ellipsis.
  static String shorten(String raw, {int maxChars = 280}) {
    final text = clean(raw);
    if (text.length <= maxChars) return text;

    var out = '';
    for (final s in text.split(_sentenceEnd)) {
      final candidate = out.isEmpty ? s : '$out $s';
      if (out.isNotEmpty && candidate.length > maxChars) break;
      out = candidate;
    }
    if (out.length > maxChars + 120) {
      final cut = out.lastIndexOf(' ', maxChars);
      out = out.substring(0, cut > 0 ? cut : maxChars);
    }
    return out.length < text.length ? '$out \u2026' : out;
  }

  /// Lowercase letters, digits and single spaces only: "Mefenamic  ACID" ->
  /// "mefenamic acid". Used to compare names.
  static String normalizeName(String s) =>
      s.toLowerCase().replaceAll(_notNameChar, ' ').replaceAll(_spaces, ' ').trim();

  /// Number of single-letter changes needed to turn [a] into [b].
  static int editDistance(String a, String b) {
    var previous = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final current = List<int>.filled(b.length + 1, 0);
      current[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        final best = [
          current[j - 1] + 1,
          previous[j] + 1,
          previous[j - 1] + cost,
        ].reduce((x, y) => x < y ? x : y);
        current[j] = best;
      }
      previous = current;
    }
    return previous[b.length];
  }
}

class DuplicateAlert {
  const DuplicateAlert({required this.ingredient, required this.medicines});

  final String ingredient;
  final List<SavedMedicine> medicines;
}

class DuplicateReport {
  const DuplicateReport({required this.alerts, required this.unchecked});

  final List<DuplicateAlert> alerts;

  /// Medicines whose label had no ingredient names, so they were not checked.
  final List<SavedMedicine> unchecked;

  bool get hasAlerts => alerts.isNotEmpty;
}

/// Flags saved medicines that share an ingredient name. It never says a combination is
/// safe or unsafe, and it can miss products (such as different salts).
class DuplicateChecker {
  static DuplicateReport check(List<SavedMedicine> items) {
    final byIngredient = <String, List<SavedMedicine>>{};
    final unchecked = <SavedMedicine>[];

    for (final m in items) {
      final names = m.label.substances
          .map((s) => s.trim().toLowerCase())
          .where((s) => s.isNotEmpty && s != 'unknown')
          .toSet();
      if (names.isEmpty) {
        unchecked.add(m);
        continue;
      }
      for (final n in names) {
        byIngredient.putIfAbsent(n, () => <SavedMedicine>[]).add(m);
      }
    }

    final alerts = <DuplicateAlert>[];
    byIngredient.forEach((ingredient, meds) {
      if (meds.length >= 2) {
        alerts.add(DuplicateAlert(ingredient: TextUtils.titleCase(ingredient), medicines: meds));
      }
    });
    alerts.sort((a, b) => a.ingredient.compareTo(b.ingredient));
    return DuplicateReport(alerts: alerts, unchecked: unchecked);
  }
}
