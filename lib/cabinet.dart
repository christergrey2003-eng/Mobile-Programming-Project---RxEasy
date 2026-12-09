import 'package:material_ui/material_ui.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'data_services.dart';
import 'models.dart';
import 'search.dart';
import 'theme.dart';

/// Gives every screen access to the cabinet. Screens that call [of] rebuild
/// when the cabinet changes.
class CabinetScope extends InheritedNotifier<CabinetStore> {
  const CabinetScope({super.key, required CabinetStore store, required super.child})
    : super(notifier: store);

  static CabinetStore of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<CabinetScope>();
    assert(scope != null, 'No CabinetScope found above this widget.');
    return scope!.notifier!;
  }

  /// Use inside button handlers, where you do not need to rebuild.
  static CabinetStore read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<CabinetScope>();
    assert(scope != null, 'No CabinetScope found above this widget.');
    return scope!.notifier!;
  }
}

/// Daily phone reminders at times the user chooses.
/// The notification text is neutral: it never mentions doses.
class NotificationService implements ReminderScheduler {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();

  bool _ready = false;

  static const int _slots = CabinetStore.maxReminders; // ids: id * 100 + 0..5
  static const String _zone = 'Asia/Manila';

  int _idFor(SavedMedicine m, int index) => m.id * 100 + index;

  Future<void> init() async {
    try {
      tzdata.initializeTimeZones();
      // Times are Philippine time, so "now" must be too.
      tz.setLocalLocation(tz.getLocation(_zone));
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        ),
      );
      _ready = true;
    } catch (_) {
      _ready = false; // for example on a platform without notifications
    }
  }

  /// Asks for permission. Returns false if the user said no.
  Future<bool> requestPermission() async {
    if (!_ready) return false;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        final allowed = (await android.requestNotificationsPermission()) ?? true;
        // Android 12+ needs a separate OK to ring at the exact minute.
        if (allowed && !(await android.canScheduleExactNotifications() ?? true)) {
          await android.requestExactAlarmsPermission();
        }
        return allowed;
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) {
        return (await ios.requestPermissions(alert: true, badge: true, sound: true)) ?? false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> schedule(SavedMedicine medicine) async {
    await cancel(medicine);
    if (!_ready || !medicine.remindersOn) return;

    final location = tz.getLocation(_zone);
    // Exact alarms ring on the minute, even in Doze. If the phone does not
    // allow them, fall back to inexact so a reminder still arrives.
    var exact = true;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) exact = await android.canScheduleExactNotifications() ?? false;
    } catch (_) {
      exact = false;
    }
    for (var i = 0; i < medicine.reminders.length && i < _slots; i++) {
      final t = medicine.reminders[i];
      final now = tz.TZDateTime.now(location);
      var when = tz.TZDateTime(location, now.year, now.month, now.day, t.hour, t.minute);
      if (!when.isAfter(now)) when = when.add(const Duration(days: 1));

      await _plugin.zonedSchedule(
        id: _idFor(medicine, i),
        title: 'RxEasy reminder',
        body: 'Reminder: ${medicine.name}',
        scheduledDate: when,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'rxeasy_reminders',
            'Medicine reminders',
            channelDescription: 'Reminders at times you choose',
            importance: Importance.max,
            priority: Priority.max,
            playSound: true,
            enableVibration: true,
            category: AndroidNotificationCategory.reminder,
            visibility: NotificationVisibility.public,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time, // repeats every day
      );
    }
  }

  @override
  Future<void> cancel(SavedMedicine medicine) async {
    if (!_ready) return;
    for (var i = 0; i < _slots; i++) {
      await _plugin.cancel(id: _idFor(medicine, i));
    }
  }
}

class CabinetPage extends StatelessWidget {
  const CabinetPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = CabinetScope.of(context);
    final report = store.duplicates;

    return Column(
      children: [
        Expanded(
          child: store.isEmpty
              ? const _EmptyState()
              : Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Heading('My Medicine Cabinet', style: kBold24),
                        const SizedBox(height: 2),
                        Text(
                          store.items.length == 1
                              ? '1 medicine saved on this phone'
                              : '${store.items.length} medicines saved on this phone',
                          style: kMuted14,
                        ),
                        const SizedBox(height: 16),
                        if (report.hasAlerts) ...[
                          _AlertBanner(report: report),
                          const SizedBox(height: 12),
                        ],
                        for (final m in store.items) _MedicineTile(medicine: m),
                        if (report.unchecked.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              '${report.unchecked.length} medicine(s) could not be '
                              'checked for repeated ingredients.',
                              style: kMuted13,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
        ),
        const PinnedDisclaimer(),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Illustration(Pic.cabinet, size: 110),
            SizedBox(height: 12),
            Text('Nothing saved yet', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            SizedBox(height: 8),
            Text(
              'Search a medicine and tap Save to My Medicine Cabinet.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }
}

class _AlertBanner extends StatelessWidget {
  const _AlertBanner({required this.report});

  final DuplicateReport report;

  @override
  Widget build(BuildContext context) {
    final text = report.alerts.length == 1
        ? '${report.alerts.first.ingredient} is in '
              '${report.alerts.first.medicines.length} of your medicines. Tap to review.'
        : '${report.alerts.length} ingredients repeat across your medicines. Tap to review.';

    return Material(
      color: AppColors.warnTint,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () =>
            Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const DuplicateAlertPage())),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.coral, width: 1.5),
          ),
          child: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: AppColors.errorText),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Same ingredient',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(text, style: const TextStyle(fontSize: 14)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

class _MedicineTile extends StatelessWidget {
  const _MedicineTile({required this.medicine});

  final SavedMedicine medicine;

  @override
  Widget build(BuildContext context) {
    final times = medicine.reminders
        .map((r) => TimeOfDay(hour: r.hour, minute: r.minute).format(context))
        .join(', ');
    final reminderText = medicine.remindersOn && medicine.reminders.isNotEmpty
        ? 'Reminders on: $times'
        : 'No reminders';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => MedicineDetailPage(medicineId: medicine.id)),
          ),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.line),
              boxShadow: kSoftShadow,
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppColors.fill,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.medication_outlined, color: AppColors.teal, size: 26),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        medicine.name,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                      Text(medicine.note.isEmpty ? 'No note' : medicine.note, style: kMuted14),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            medicine.remindersOn && medicine.reminders.isNotEmpty
                                ? Icons.alarm_on
                                : Icons.alarm_off,
                            size: 15,
                            color: medicine.remindersOn && medicine.reminders.isNotEmpty
                                ? AppColors.teal
                                : AppColors.muted,
                          ),
                          const SizedBox(width: 4),
                          Expanded(child: Text(reminderText, style: kMuted13)),
                        ],
                      ),
                      if (medicine.phStatus != PhStatus.unchecked)
                        Text(
                          medicine.phStatus == PhStatus.registered
                              ? 'Philippine FDA: registered'
                              : 'Philippine FDA: not found',
                          style: kMuted13,
                        ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DuplicateAlertPage extends StatelessWidget {
  const DuplicateAlertPage({super.key});

  @override
  Widget build(BuildContext context) {
    final report = CabinetScope.of(context).duplicates;

    return Scaffold(
      appBar: AppBar(title: const Text('Same ingredient')),
      body: Column(
        children: [
          Expanded(
            child: CenteredList(
              children: [
                if (!report.hasAlerts)
                  const Text(
                    'No repeated ingredients found in your saved medicines.',
                    style: TextStyle(fontSize: 16),
                  ),
                for (final a in report.alerts) ...[
                  Panel(
                    padding: const EdgeInsets.all(14),
                    color: AppColors.warnTint,
                    radius: 14,
                    border: AppColors.coral,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.warning_amber_rounded, color: AppColors.errorText),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${a.ingredient} appears in ${a.medicines.length} medicines',
                                style: kBold18,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        for (final m in a.medicines)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '\u2022 ${m.name}${m.note.isEmpty ? '' : ' (${m.note})'}',
                              style: const TextStyle(fontSize: 16),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                const Text(
                  'Ask a pharmacist before using these together. RxEasy only '
                  'points out the match. It does not say whether a combination '
                  'is safe or unsafe.',
                  style: TextStyle(fontSize: 16, height: 1.4),
                ),
                const SizedBox(height: 12),
                const Text(
                  'This check compares ingredient names on the labels, so it '
                  'may miss some products.',
                  style: TextStyle(fontSize: 14, color: AppColors.muted),
                ),
                if (report.unchecked.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Not checked (no ingredient names on the label): '
                    '${report.unchecked.map((m) => m.name).join(', ')}.',
                    style: kMuted14,
                  ),
                ],
              ],
            ),
          ),
          const PinnedDisclaimer(),
        ],
      ),
    );
  }
}

class MedicineDetailPage extends StatefulWidget {
  const MedicineDetailPage({super.key, required this.medicineId});

  final int medicineId;

  @override
  State<MedicineDetailPage> createState() => _MedicineDetailPageState();
}

class _MedicineDetailPageState extends State<MedicineDetailPage> {
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    final med = CabinetScope.read(context).byId(widget.medicineId);
    _noteController = TextEditingController(text: med?.note ?? '');
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _saveNote(SavedMedicine med) async {
    final store = CabinetScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    FocusScope.of(context).unfocus();
    await store.updateNote(med.id, _noteController.text);
    messenger.showSnackBar(const SnackBar(content: Text('Note saved')));
  }

  Future<void> _confirmDelete(SavedMedicine med) async {
    final store = CabinetScope.read(context);
    final navigator = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove from your cabinet?'),
        content: Text('${med.name} and its reminders will be removed from this phone.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    navigator.pop();
    await store.remove(med.id);
  }

  @override
  Widget build(BuildContext context) {
    final med = CabinetScope.of(context).byId(widget.medicineId);
    if (med == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Medicine')),
        body: const Center(child: Text('This medicine was removed.')),
      );
    }
    final label = med.label;

    return Scaffold(
      appBar: AppBar(
        title: Text(med.name),
        actions: [
          IconButton(
            tooltip: 'Remove from cabinet',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _confirmDelete(med),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: CenteredList(
              children: [
                Text('Saved label from openFDA. It opens without internet.', style: kMuted13),
                const SizedBox(height: 12),
                LabelCard(kind: LabelKind.warnings, info: label.warnings),
                const SizedBox(height: 12),
                LabelCard(kind: LabelKind.uses, info: label.uses),
                const SizedBox(height: 12),
                LabelCard(kind: LabelKind.sideEffects, info: label.sideEffects),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => FullLabelPage(label: label))),
                  icon: const Icon(Icons.article_outlined),
                  label: const Text('Read full label'),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          MedicineCheckerPage(label: label, typed: med.typed, usName: med.usName),
                    ),
                  ),
                  icon: const Icon(Icons.verified_outlined),
                  label: const Text('Medicine checker (US and Philippines)'),
                ),
                const SizedBox(height: 16),
                const Text('My note', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                TextField(
                  controller: _noteController,
                  minLines: 2,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'For example: for Lola\u2019s headaches',
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(onPressed: () => _saveNote(med), child: const Text('Save note')),
                const SizedBox(height: 16),
                SchedulerSection(medicineId: med.id),
                const SizedBox(height: 16),
              ],
            ),
          ),
          const PinnedDisclaimer(),
        ],
      ),
    );
  }
}

/// Medicine Scheduler. The user picks every time. RxEasy never suggests
/// times or doses.
class SchedulerSection extends StatelessWidget {
  const SchedulerSection({super.key, required this.medicineId});

  final int medicineId;

  Future<void> _apply(
    BuildContext context,
    SavedMedicine med,
    List<ReminderTime> times,
    bool on,
  ) async {
    final store = CabinetScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (on && !await NotificationService.instance.requestPermission()) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Notifications are off for RxEasy. Turn them on in your phone settings to get reminders.',
            ),
          ),
        );
      }
      await store.setReminders(med.id, times, on: on);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not set the reminder on this device.')),
      );
    }
  }

  Future<void> _addTime(BuildContext context, SavedMedicine med) async {
    final messenger = ScaffoldMessenger.of(context);
    if (med.reminders.length >= CabinetStore.maxReminders) {
      messenger.showSnackBar(
        const SnackBar(content: Text('You can set up to 6 times for one medicine.')),
      );
      return;
    }
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(), // neutral start, not a suggestion
      helpText: 'Choose a reminder time',
    );
    if (picked == null || !context.mounted) return;
    final times = [...med.reminders, ReminderTime(picked.hour, picked.minute)];
    // Adding a time turns reminders on, because that is what the user wants.
    await _apply(context, med, times, true);
  }

  @override
  Widget build(BuildContext context) {
    final med = CabinetScope.of(context).byId(medicineId);
    if (med == null) return const SizedBox.shrink();

    return Panel(
      padding: const EdgeInsets.all(16),
      radius: 16,
      raised: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: const BoxDecoration(color: AppColors.fill, shape: BoxShape.circle),
                child: const Icon(Icons.alarm, size: 18, color: AppColors.teal),
              ),
              const SizedBox(width: 10),
              const Expanded(child: Heading('Medicine reminders')),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Add the times your doctor or pharmacist told you. RxEasy never '
            'suggests doses or times.',
            style: TextStyle(fontSize: 14, color: AppColors.muted),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Reminders',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            subtitle: Text(med.remindersOn ? 'On' : 'Off'),
            value: med.remindersOn,
            onChanged: (v) => _apply(context, med, med.reminders, v),
          ),
          if (med.reminders.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'No times added yet.',
                style: TextStyle(fontSize: 14, color: AppColors.muted),
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final t in med.reminders)
                  InputChip(
                    label: Text(TimeOfDay(hour: t.hour, minute: t.minute).format(context)),
                    deleteButtonTooltipMessage: 'Remove this time',
                    onDeleted: () => _apply(
                      context,
                      med,
                      med.reminders.where((r) => r != t).toList(),
                      med.remindersOn,
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _addTime(context, med),
            icon: const Icon(Icons.add_alarm),
            label: const Text('Add a time'),
          ),
          const SizedBox(height: 8),
          const Text(
            'Times use Philippine time. If a reminder is late, allow exact alarms '
            'and turn off battery saving for RxEasy in your phone settings.',
            style: TextStyle(fontSize: 13, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}
