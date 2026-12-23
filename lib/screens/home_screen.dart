import 'package:flutter/material.dart';

import '../cloud/account.dart';
import '../data/store.dart';
import '../theme.dart';
import 'compose_screen.dart';
import 'month_tab.dart';
import 'more_sheet.dart';
import 'people_tab.dart';
import 'plan_tab.dart';

/// Three places, one per question: what can I spend, what did I plan, and
/// who owes whom. Adding something is one tap away from all of them.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.store, this.account});
  final Store store;

  /// Google sign-in for cloud backup, when this build has Firebase.
  final Account? account;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  static const _tabs = [
    ('Month', Icons.calendar_today_outlined, Icons.calendar_today),
    ('Plan', Icons.pie_chart_outline, Icons.pie_chart),
    ('People', Icons.people_outline, Icons.people),
  ];
  int _tab = 0;

  Store get store => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// What is left for today is only right if it knows which day it is.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(() {});
  }

  Future<void> _add() async {
    final saved = await openComposer(context, store);
    // What was added shows on Month.
    if (saved && mounted) setState(() => _tab = 0);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _tab == 0,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) setState(() => _tab = 0);
    },
    child: ListenableBuilder(
      listenable: Listenable.merge([store, widget.account]),
      builder: (context, _) => Scaffold(
        // Each tab stays as it was left.
        body: IndexedStack(
          index: _tab,
          children: [
            MonthTab(
              store: store,
              account: widget.account,
              onMore: () => showMore(context, store, widget.account),
            ),
            PlanTab(store: store),
            PeopleTab(store: store),
          ],
        ),
        bottomNavigationBar: _bar(),
      ),
    ),
  );

  Widget _bar() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final look = Look.of(context);
    // The dark hero is too close to the bar's own colour to stand out.
    final here = scheme.brightness == Brightness.light
        ? look.hero
        : look.picked;
    return Material(
      color: scheme.surfaceContainerLow,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Divider(),
          SafeArea(
            top: false,
            // Always on screen, so it leaves room for what is above it.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: Column(
                  spacing: 6,
                  children: [
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: scheme.onSurfaceVariant,
                        backgroundColor: scheme.surface,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        minimumSize: const Size.fromHeight(48),
                        textStyle: theme.textTheme.bodyLarge,
                      ),
                      onPressed: _add,
                      child: Row(
                        spacing: 10,
                        children: [
                          Icon(Icons.add, size: 22, color: scheme.onSurface),
                          const Expanded(child: Text('What did you spend?')),
                        ],
                      ),
                    ),
                    Row(
                      children: [
                        for (final (i, tab) in _tabs.indexed)
                          Expanded(child: _tabButton(i, tab, here)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// An icon to find it by, with its name small underneath for the first
  /// few times and for icons that could mean several things.
  Widget _tabButton(int i, (String, IconData, IconData) tab, Color here) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final on = _tab == i;
    final (name, icon, filled) = tab;
    return Semantics(
      button: true,
      selected: on,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _tab = i),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            spacing: 2,
            children: [
              AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                width: 56,
                height: 30,
                decoration: BoxDecoration(
                  color: on ? here : here.withValues(alpha: 0),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(
                  on ? filled : icon,
                  size: 21,
                  color: on ? Look.of(context).onHero : scheme.onSurfaceVariant,
                ),
              ),
              Text(
                name,
                maxLines: 1,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: on ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
