import 'package:material_ui/material_ui.dart';

import 'account.dart';
import 'cabinet.dart';
import 'data_services.dart';
import 'search.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final auth = LocalAuthService();
  // These do not depend on each other, so run them together.
  await Future.wait([NotificationService.instance.init(), auth.load(), BrandBook.instance.load()]);

  final store = CabinetStore(scheduler: NotificationService.instance);
  final user = auth.currentUser;
  if (user != null) await store.load(userKey: user.email);

  runApp(
    CabinetScope(
      store: store,
      child: RxEasyApp(auth: auth),
    ),
  );
}

class RxEasyApp extends StatelessWidget {
  const RxEasyApp({super.key, required this.auth});

  final AuthService auth;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RxEasy',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: _AuthGate(auth: auth),
    );
  }
}

/// Shows the login page when nobody is signed in, and the app when someone is.
class _AuthGate extends StatefulWidget {
  const _AuthGate({required this.auth});

  final AuthService auth;

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  bool _started = false; // the welcome page is shown once per launch

  /// Opens this person's saved medicines, then shows the app.
  Future<void> _enter() async {
    final user = widget.auth.currentUser;
    if (user == null) return;
    await CabinetScope.read(context).load(userKey: user.email);
    if (mounted) setState(() {});
  }

  Future<void> _logOut() async {
    await CabinetScope.read(context).unload();
    await widget.auth.signOut();
    if (mounted) setState(() {});
  }

  void _openSignUp() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SignUpPage(
          authService: widget.auth,
          onSignedUp: () {
            Navigator.of(context).pop();
            _enter();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.auth.currentUser;
    if (user == null && !_started) {
      return WelcomePage(onStart: () => setState(() => _started = true));
    }
    if (user == null) {
      return LoginPage(authService: widget.auth, onLoggedIn: _enter, onCreateAccount: _openSignUp);
    }
    return HomeShell(userName: user.name, onLogOut: _logOut);
  }
}

/// Bottom navigation: Search and Cabinet, plus the account menu.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.userName, required this.onLogOut});

  final String userName;
  final VoidCallback onLogOut;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final store = CabinetScope.read(context);

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.medical_services_outlined, size: 22),
            SizedBox(width: 8),
            Text('RxEasy'),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Account',
            icon: const Icon(Icons.account_circle_outlined),
            onSelected: (value) {
              if (value == 'logout') widget.onLogOut();
              if (value == 'brands') {
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => const BrandNamesPage()));
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(enabled: false, child: Text('Signed in as ${widget.userName}')),
              const PopupMenuDivider(),
              const PopupMenuItem<String>(
                value: 'brands',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.bookmark_border),
                  title: Text('Saved brand names'),
                ),
              ),
              const PopupMenuItem<String>(
                value: 'logout',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.logout),
                  title: Text('Log out'),
                ),
              ),
            ],
          ),
        ],
      ),
      body: IndexedStack(
        index: _index,
        children: [
          SearchPage(userName: widget.userName),
          const CabinetPage(),
        ],
      ),
      // Only the bottom bar rebuilds when the cabinet changes.
      bottomNavigationBar: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final hasAlert = store.duplicates.hasAlerts;
          return NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              const NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
              NavigationDestination(
                icon: Badge(isLabelVisible: hasAlert, child: const Icon(Icons.medication_outlined)),
                selectedIcon: Badge(isLabelVisible: hasAlert, child: const Icon(Icons.medication)),
                label: 'Cabinet',
              ),
            ],
          );
        },
      ),
    );
  }
}
