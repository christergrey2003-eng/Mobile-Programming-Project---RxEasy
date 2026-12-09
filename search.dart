import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'cabinet.dart';
import 'data_services.dart';
import 'models.dart';
import 'theme.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.userName});

  final String userName;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _controller = TextEditingController();
  final _service = OpenFdaService.shared;
  final List<String> _recent = [];
  List<NameSuggestion> _suggestions = const [];
  Timer? _debounce;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// Asks openFDA for matching names, but only after the user stops typing,
  /// so the free request limit is not used up on every key press.
  void _onChanged(String text) {
    _debounce?.cancel();
    setState(() => _error = null);
    if (text.trim().length < 3) {
      setState(() => _suggestions = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      final found = await _service.suggest(text);
      if (!mounted || _controller.text != text) return; // user kept typing
      setState(() => _suggestions = found);
    });
  }

  void _search(String raw) {
    final q = raw.trim();
    if (q.isEmpty) {
      setState(() => _error = 'Type a medicine name first.');
      return;
    }
    _debounce?.cancel();
    setState(() {
      _error = null;
      _suggestions = const [];
      _recent
        ..remove(q.toLowerCase())
        ..insert(0, q.toLowerCase());
      if (_recent.length > 6) _recent.removeLast();
    });
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ResultPage(typed: q)));
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.teal,
      child: Column(
        children: [
          _WelcomeHeader(name: widget.userName),
          Expanded(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: CenteredList(
                padding: const EdgeInsets.all(20),
                children: [
                  Material(
                    elevation: 6,
                    shadowColor: const Color(0x4D0B3B40),
                    borderRadius: BorderRadius.circular(30),
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.search,
                      autocorrect: false,
                      onChanged: _onChanged,
                      onSubmitted: _search,
                      decoration: InputDecoration(
                        hintText: 'Search a generic or US brand name',
                        prefixIcon: const Icon(Icons.search),
                        errorText: _error,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                        border: _pill,
                        enabledBorder: _pill,
                        focusedBorder: _pill,
                      ),
                    ),
                  ),
                  if (_suggestions.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.line),
                          boxShadow: kSoftShadow,
                        ),
                        child: Column(
                          children: [
                            for (final s in _suggestions)
                              ListTile(
                                title: Text(TextUtils.titleCase(s.term)),
                                subtitle: Text(
                                  s.kind == SuggestionKind.brand ? 'US brand name' : 'Generic name',
                                ),
                                onTap: () {
                                  _controller.text = TextUtils.titleCase(s.term);
                                  _search(s.term);
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => _search(_controller.text),
                    child: const Text('Read the label'),
                  ),
                  const SizedBox(height: 16),
                  Panel(
                    color: AppColors.fill,
                    radius: 12,
                    child: const Text(
                      'Type a generic name or a US brand name. Philippine and international '
                      'names, such as paracetamol, are changed to the US name '
                      '(acetaminophen) for you. If a name is not recognized, RxEasy '
                      'suggests the closest US names to choose from.',
                      style: TextStyle(fontSize: 14),
                    ),
                  ),
                  if (_recent.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    const Text(
                      'Recent searches',
                      style: TextStyle(fontSize: 14, color: AppColors.muted),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final r in _recent)
                          ActionChip(label: Text(r), onPressed: () => _search(r)),
                      ],
                    ),
                  ],
                  const SizedBox(height: 28),
                  const DisclaimerBanner(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ResultPage extends StatefulWidget {
  const ResultPage({super.key, required this.typed, this.service});

  final String typed;
  final OpenFdaService? service; // pass a fake one in tests

  @override
  State<ResultPage> createState() => _ResultPageState();
}

class _ResultPageState extends State<ResultPage> {
  late final OpenFdaService _service = widget.service ?? OpenFdaService.shared;
  late Future<LookupResult?> _future;

  @override
  void initState() {
    super.initState();
    _future = _service.lookup(widget.typed);
  }

  void _retry() {
    setState(() => _future = _service.lookup(widget.typed));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(TextUtils.titleCase(widget.typed))),
      body: Column(
        children: [
          Expanded(
            child: FutureBuilder<LookupResult?>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const _Loading();
                }
                if (snapshot.hasError) {
                  return _errorView(snapshot.error);
                }
                final found = snapshot.data;
                if (found == null) {
                  return _NotFoundView(
                    typed: widget.typed,
                    service: _service,
                    onResolved: (r) => setState(() => _future = Future.value(r)),
                  );
                }
                return _ResultBody(found: found);
              },
            ),
          ),
          // The reminder is on every result screen, in every state.
          const PinnedDisclaimer(),
        ],
      ),
    );
  }

  Widget _errorView(Object? error) {
    var title = 'Something went wrong';
    var message = 'Try again in a few minutes.';
    var icon = Icons.error_outline;
    if (error is LabelException) {
      switch (error.type) {
        case LabelError.network:
          title = 'No internet connection';
          message = 'Check your connection and try again.';
          icon = Icons.wifi_off;
          break;
        case LabelError.timeout:
          title = 'This is taking too long';
          message = 'The label service did not answer in time. Try again.';
          icon = Icons.hourglass_empty;
          break;
        case LabelError.rateLimited:
          title = 'Too many searches';
          message = 'Wait a minute, then try again.';
          icon = Icons.hourglass_empty;
          break;
        case LabelError.server:
          title = 'The label service had a problem';
          message = 'Try again in a few minutes.';
          break;
      }
    }
    return _MessageView(icon: icon, title: title, message: message, onRetry: _retry);
  }
}

class _ResultBody extends StatelessWidget {
  const _ResultBody({required this.found});

  final LookupResult found;

  @override
  Widget build(BuildContext context) {
    final label = found.label;
    final match = found.match;
    final store = CabinetScope.of(context);
    final saved = store.findByName(label.genericName);

    return CenteredList(
      children: [
        Heading(label.genericName, style: kBold26),
        const SizedBox(height: 4),
        Text(match.explanation, style: kMuted14),
        if (label.brandNames.isNotEmpty)
          Text('US brand names: ${label.brandNames.join(', ')}', style: kMuted14),
        const SizedBox(height: 16),
        // Warnings always come first.
        LabelCard(kind: LabelKind.warnings, info: label.warnings),
        const SizedBox(height: 12),
        LabelCard(kind: LabelKind.uses, info: label.uses),
        const SizedBox(height: 12),
        LabelCard(kind: LabelKind.sideEffects, info: label.sideEffects),
        const SizedBox(height: 20),
        ElevatedButton.icon(
          onPressed: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => FullLabelPage(label: label))),
          icon: const Icon(Icons.article_outlined),
          label: const Text('Read full label'),
        ),
        const SizedBox(height: 12),
        if (saved == null)
          OutlinedButton.icon(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              final m = await store.add(typed: match.typed, usName: match.usName, label: label);
              messenger.showSnackBar(
                SnackBar(content: Text('${m.name} saved to My Medicine Cabinet.')),
              );
            },
            icon: const Icon(Icons.favorite_border),
            label: const Text('Save to My Medicine Cabinet'),
          )
        else
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => MedicineDetailPage(medicineId: saved.id)),
            ),
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Saved. Open in My Medicine Cabinet'),
          ),
        const SizedBox(height: 4),
        TextButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => MedicineCheckerPage(
                label: label,
                typed: match.typed,
                usName: match.usName,
                extraNames: match.kind == MatchKind.philippineBrand
                    ? [match.matchedTerm]
                    : const [],
              ),
            ),
          ),
          icon: const Icon(Icons.verified_outlined),
          label: const Text('Medicine checker (US and Philippines)'),
        ),
        const SizedBox(height: 12),
        const Text(
          'Source: openFDA drug label',
          style: TextStyle(fontSize: 13, color: AppColors.muted),
        ),
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Reading the label\u2026', style: TextStyle(fontSize: 16)),
        ],
      ),
    );
  }
}

class _MessageView extends StatelessWidget {
  const _MessageView({
    required this.icon,
    required this.title,
    required this.message,
    this.onRetry,
  });

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: AppColors.teal),
              const SizedBox(height: 12),
              Text(title, textAlign: TextAlign.center, style: kBold20),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, height: 1.4),
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 20),
                ElevatedButton(onPressed: onRetry, child: const Text('Try again')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class FullLabelPage extends StatelessWidget {
  const FullLabelPage({super.key, required this.label});

  final LabelResult label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Full label')),
      body: Column(
        children: [
          Expanded(
            child: CenteredList(
              children: [
                Text(label.genericName, style: kBold24),
                const SizedBox(height: 4),
                const Text(
                  'Source: openFDA drug label',
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
                const SizedBox(height: 12),
                Panel(
                  color: AppColors.fill,
                  radius: 10,
                  child: const Text(
                    'The dosage section is at the end of this page, closed until you '
                    'open it. It is label text, not advice from RxEasy. Ask a '
                    'pharmacist or doctor how much to take.',
                    style: TextStyle(fontSize: 14),
                  ),
                ),
                const SizedBox(height: 16),
                if (label.fullLabel.isEmpty)
                  const Text(
                    'This label has no sections we can show.',
                    style: TextStyle(fontSize: 16),
                  ),
                for (final s in label.fullLabel) ...[
                  Heading(s.title),
                  const SizedBox(height: 6),
                  SelectableText(s.text, style: const TextStyle(fontSize: 16, height: 1.45)),
                  const SizedBox(height: 18),
                ],
                _DosageSection(sections: label.dosage),
              ],
            ),
          ),
          const PinnedDisclaimer(),
        ],
      ),
    );
  }
}

/// The US label (from openFDA) beside the Philippine FDA registration, which the user
/// checks on the official portal and records, since RxEasy cannot read it.
class MedicineCheckerPage extends StatelessWidget {
  const MedicineCheckerPage({
    super.key,
    required this.label,
    required this.typed,
    required this.usName,
    this.extraNames = const [],
  });

  final LabelResult label;
  final String typed;
  final String usName;
  final List<String> extraNames; // for example the Philippine generic name

  static final Uri portal = Uri.parse('https://verification.fda.gov.ph');

  List<String> get _names {
    final seen = <String>{};
    final out = <String>[];
    for (final n in [typed, ...extraNames, usName, ...label.brandNames]) {
      final t = n.trim();
      if (t.isNotEmpty && seen.add(t.toLowerCase())) out.add(t);
    }
    return out;
  }

  static String _date(DateTime d) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final ok = await launchUrl(portal, mode: LaunchMode.externalApplication);
      if (!ok) throw Exception('not opened');
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open the browser. Visit verification.fda.gov.ph.')),
      );
    }
  }

  Future<void> _copy(BuildContext context, String name) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: name));
    messenger.showSnackBar(SnackBar(content: Text('Copied \u201C$name\u201D')));
  }

  @override
  Widget build(BuildContext context) {
    final store = CabinetScope.of(context);
    final saved = store.findByName(label.genericName);
    final status = saved?.phStatus ?? PhStatus.unchecked;

    return Scaffold(
      appBar: AppBar(title: const Text('Medicine checker')),
      body: Column(
        children: [
          Expanded(
            child: CenteredList(
              children: [
                Heading(label.genericName, style: kBold24),
                const SizedBox(height: 12),
                _Summary(label: label, status: status),
                const SizedBox(height: 20),

                // ---- 1. US label
                const _Heading('1. US label (openFDA)'),
                _Box(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Fact('Type', label.productType),
                      _Fact('Maker', label.manufacturer),
                      _Fact('Label date', label.labelDate),
                      const SizedBox(height: 6),
                      const Text(
                        'This is the US version of the label. The product sold '
                        'in the Philippines may differ, so read the leaflet in '
                        'the box too.',
                        style: TextStyle(fontSize: 13, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // ---- 2. Philippine FDA
                const _Heading('2. Philippine FDA registration'),
                const Text(
                  'Search one of these names on the official portal:',
                  style: TextStyle(fontSize: 14, color: AppColors.muted),
                ),
                const SizedBox(height: 8),
                for (final n in _names)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.only(left: 14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: Row(
                      children: [
                        Expanded(child: Text(n, style: const TextStyle(fontSize: 16))),
                        IconButton(
                          tooltip: 'Copy name',
                          icon: const Icon(Icons.copy),
                          onPressed: () => _copy(context, n),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 4),
                ElevatedButton.icon(
                  onPressed: () => _open(context),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Open FDA Philippines portal'),
                ),
                const SizedBox(height: 16),
                const _Step(1, 'Search one of the names above.'),
                const _Step(
                  2,
                  'If the product appears, check that its registration has not expired.',
                ),
                const _Step(
                  3,
                  'Look for a registration number starting with \u201CDR-\u201D on the box.',
                ),
                const SizedBox(height: 12),
                const Text(
                  'What did you find on the portal?',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Registered'),
                      selected: status == PhStatus.registered,
                      onSelected: saved == null
                          ? null
                          : (on) => store.setPhStatus(
                              saved.id,
                              on ? PhStatus.registered : PhStatus.unchecked,
                            ),
                    ),
                    ChoiceChip(
                      label: const Text('Not found'),
                      selected: status == PhStatus.notFound,
                      onSelected: saved == null
                          ? null
                          : (on) => store.setPhStatus(
                              saved.id,
                              on ? PhStatus.notFound : PhStatus.unchecked,
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  saved == null
                      ? 'Save this medicine to My Medicine Cabinet to record what you found.'
                      : (saved.phCheckedAt == null
                            ? 'Your answer is saved on this phone.'
                            : 'Recorded on ${_date(saved.phCheckedAt!)}.'),
                  style: kMuted13,
                ),
                const SizedBox(height: 16),
                _Guidance(status: status),
              ],
            ),
          ),
          const PinnedDisclaimer(),
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.label, required this.status});

  final LabelResult label;
  final PhStatus status;

  @override
  Widget build(BuildContext context) {
    final String phTitle;
    final IconData phIcon;
    final Color phColor;
    switch (status) {
      case PhStatus.registered:
        phTitle = 'Registered, as you found on the portal';
        phIcon = Icons.check_circle;
        phColor = AppColors.teal;
        break;
      case PhStatus.notFound:
        phTitle = 'Not found on the portal, as you reported';
        phIcon = Icons.error_outline;
        phColor = AppColors.amber;
        break;
      case PhStatus.unchecked:
        phTitle = 'Not checked yet';
        phIcon = Icons.help_outline;
        phColor = AppColors.muted;
        break;
    }

    return _Box(
      child: Column(
        children: [
          _SummaryRow(
            icon: Icons.check_circle,
            color: AppColors.teal,
            heading: 'US label',
            text: label.productType.isEmpty ? 'Found' : 'Found \u00B7 ${label.productType}',
          ),
          const SizedBox(height: 10),
          _SummaryRow(icon: phIcon, color: phColor, heading: 'Philippine FDA', text: phTitle),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.icon,
    required this.color,
    required this.heading,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String heading;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(heading, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
              Text(text, style: const TextStyle(fontSize: 15)),
            ],
          ),
        ),
      ],
    );
  }
}

class _Guidance extends StatelessWidget {
  const _Guidance({required this.status});

  final PhStatus status;

  @override
  Widget build(BuildContext context) {
    final String text;
    switch (status) {
      case PhStatus.registered:
        text =
            'Registered does not mean in stock. Ask a pharmacist where to buy '
            'it, and read the leaflet in the box, because it may differ from '
            'the US label.';
        break;
      case PhStatus.notFound:
        text =
            'The product may be sold under another name, may not be '
            'registered, or may be a different product. Try another name, or '
            'ask a pharmacist before using it.';
        break;
      case PhStatus.unchecked:
        text =
            'Check the portal to see whether this medicine is registered in '
            'the Philippines. RxEasy only opens the official site and does not '
            'copy its data.';
        break;
    }
    return Panel(
      color: AppColors.sideTint,
      border: AppColors.amber,
      child: Text(text, style: const TextStyle(fontSize: 14, height: 1.4)),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(bottom: 8), child: Heading(text));
}

class _Box extends StatelessWidget {
  const _Box({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Panel(width: double.infinity, padding: const EdgeInsets.all(14), radius: 14, child: child);
}

class _Fact extends StatelessWidget {
  const _Fact(this.name, this.value);
  final String name;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 90, child: Text(name, style: kMuted14)),
        Expanded(
          child: Text(value.isEmpty ? 'Not listed' : value, style: const TextStyle(fontSize: 15)),
        ),
      ],
    ),
  );
}

class _Step extends StatelessWidget {
  const _Step(this.number, this.text);

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: AppColors.teal, shape: BoxShape.circle),
            child: Text(
              '$number',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 16))),
        ],
      ),
    );
  }
}

/// Shown when no label is found. It offers US names found by the RxNorm name conversion.
class _NotFoundView extends StatefulWidget {
  const _NotFoundView({required this.typed, required this.service, required this.onResolved});

  final String typed;
  final OpenFdaService service;
  final ValueChanged<LookupResult> onResolved;

  @override
  State<_NotFoundView> createState() => _NotFoundViewState();
}

class _NotFoundViewState extends State<_NotFoundView> {
  // The RxNorm name conversion runs by itself. The user never types a name here.
  late final Future<List<LookupResult>> _candidates = widget.service.conversionCandidates(
    widget.typed,
  );

  Future<void> _openPortal() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final ok = await launchUrl(MedicineCheckerPage.portal, mode: LaunchMode.externalApplication);
      if (!ok) throw Exception('not opened');
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open the browser. Visit verification.fda.gov.ph.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return CenteredList(
      children: [
        const Center(child: Illustration(Pic.notFound, size: 90)),
        const SizedBox(height: 8),
        const Text(
          'No label found',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          'We could not find \u201C${widget.typed}\u201D in the US label database.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, height: 1.4),
        ),
        const SizedBox(height: 16),
        FutureBuilder<List<LookupResult>>(
          future: _candidates,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Panel(
                padding: EdgeInsets.all(16),
                radius: 16,
                child: Row(
                  children: [
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                    SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        'Checking what this name is called in the US\u2026',
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                  ],
                ),
              );
            }
            final found = snapshot.data ?? const <LookupResult>[];
            if (found.isEmpty) {
              return const Panel(
                padding: EdgeInsets.all(16),
                radius: 16,
                child: Text(
                  'We could not match this name to a US medicine. Check the '
                  'spelling, or search the generic name printed on the box.',
                  style: TextStyle(fontSize: 15, height: 1.4),
                ),
              );
            }
            return Panel(
              padding: const EdgeInsets.all(16),
              radius: 16,
              raised: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Heading('Did you mean\u2026'),
                  const SizedBox(height: 4),
                  const Text(
                    'RxEasy converted this name to the US name. Tap the one that matches your medicine.',
                    style: kMuted14,
                  ),
                  const SizedBox(height: 8),
                  for (final r in found)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.swap_horiz, color: AppColors.teal),
                      title: Text(TextUtils.titleCase(r.match.usName), style: kBold16),
                      subtitle: const Text('US name'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => widget.onResolved(r),
                    ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        TextButton.icon(
          onPressed: _openPortal,
          icon: const Icon(Icons.open_in_new),
          label: const Text('Check the FDA Philippines portal'),
        ),
        const SizedBox(height: 4),
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Search another name'),
        ),
        const SizedBox(height: 10),
        const Text(
          'If you are not sure which name is right, ask a pharmacist.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: AppColors.muted),
        ),
      ],
    );
  }
}

/// Philippine brand names saved by earlier versions, with a way to
/// remove a wrong one.
class BrandNamesPage extends StatelessWidget {
  const BrandNamesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final book = BrandBook.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('Saved brand names')),
      body: Column(
        children: [
          Expanded(
            child: ListenableBuilder(
              listenable: book,
              builder: (context, _) {
                final items = book.entries;
                if (items.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No brand names saved. RxEasy now converts names to the US '
                        'name automatically, so you do not need to add any.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 16, height: 1.4),
                      ),
                    ),
                  );
                }
                return CenteredList(
                  children: [
                    const Text(
                      'These names were saved earlier. Remove any that are wrong.',
                      style: TextStyle(fontSize: 14, color: AppColors.muted),
                    ),
                    const SizedBox(height: 8),
                    for (final e in items)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.line),
                        ),
                        child: ListTile(
                          title: Text(e.brand),
                          subtitle: Text('Generic name: ${e.generic}'),
                          trailing: IconButton(
                            tooltip: 'Remove ${e.brand}',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => book.remove(e.brand),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          const PinnedDisclaimer(),
        ],
      ),
    );
  }
}

/// The label's dosage text. It starts closed, and it is label text for the US
/// product, not advice from RxEasy.
class _DosageSection extends StatelessWidget {
  const _DosageSection({required this.sections});

  final List<LabelSection> sections;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.sideTint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.amber, width: 1.5),
      ),
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        title: const Text(
          'Dosage on the US label (not advice)',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'This is what the US label says for the US product. RxEasy does '
            'not give dosing advice. Ask a pharmacist or doctor how much to '
            'take.',
            style: TextStyle(fontSize: 14, height: 1.4),
          ),
          const SizedBox(height: 12),
          if (sections.isEmpty)
            const Text(
              'No dosage section was found on this label, or it was saved '
              'before dosage sections were included.',
              style: TextStyle(fontSize: 14, color: AppColors.muted),
            ),
          for (final s in sections) ...[
            Text(s.title, style: kBold16),
            const SizedBox(height: 6),
            SelectableText(s.text, style: const TextStyle(fontSize: 15, height: 1.45)),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

final _pill = OutlineInputBorder(
  borderRadius: BorderRadius.circular(30),
  borderSide: BorderSide.none,
);

/// The teal greeting above the white search sheet.
class _WelcomeHeader extends StatelessWidget {
  const _WelcomeHeader({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final first = name.trim().split(' ').first;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 22),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Heading(
              first.isEmpty ? 'Welcome!' : 'Welcome, $first!',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Which medicine do you want to check?',
              style: TextStyle(color: Colors.white, fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }
}
