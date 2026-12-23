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
  static const _tabs = ['Month', 'Plan', 'People'];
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
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: Column(
                  spacing: 6,
                  children: [
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: scheme.onSurfaceVariant,
                        alignment: Alignment.centerLeft,
                        minimumSize: const Size.fromHeight(54),
                        textStyle: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                        side: BorderSide(color: scheme.onSurface, width: 2),
                      ),
                      onPressed: _add,
                      child: const Text('What did you spend?'),
                    ),
                    Row(
                      spacing: 8,
                      children: [
                        for (final (i, name) in _tabs.indexed)
                          Expanded(
                            child: Semantics(
                              selected: _tab == i,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  backgroundColor: _tab == i ? here : null,
                                  foregroundColor: _tab == i
                                      ? look.onHero
                                      : scheme.onSurface,
                                  padding: EdgeInsets.zero,
                                ),
                                onPressed: () => setState(() => _tab = i),
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.fade,
                                  softWrap: false,
                                ),
                              ),
                            ),
                          ),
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
}
