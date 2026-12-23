import 'package:flutter/material.dart';

import '../cloud/account.dart';
import '../data/store.dart';
import 'backup.dart';
import 'categories_screen.dart';
import 'export_screen.dart';
import 'groups_screen.dart';
import 'import_screen.dart';
import 'statement_screen.dart';
import 'widgets.dart';

/// Everything needed now and then, out of the way of what's needed daily.
Future<void> showMore(
  BuildContext context,
  Store store,
  Account? account,
) async {
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final navigator = Navigator.of(context);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) {
      ListTile page(
        IconData icon,
        String title,
        String about,
        Widget Function() screen,
      ) => ListTile(
        leading: IconBadge(icon),
        title: Text(title),
        subtitle: Text(about),
        onTap: () {
          Navigator.pop(sheet);
          navigator.push(MaterialPageRoute<void>(builder: (_) => screen()));
        },
      );
      final undo = store.undoLabel;
      return SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const IconBadge(Icons.undo),
              title: const Text('Undo the last change'),
              subtitle: Text(undo ?? 'Nothing to undo yet'),
              enabled: undo != null,
              onTap: () async {
                Navigator.pop(sheet);
                final label = await store.undo();
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      label == null ? 'Nothing to undo' : 'Undid: $label',
                    ),
                  ),
                );
              },
            ),
            page(
              Icons.account_balance_outlined,
              'Sort a bank statement',
              'Match it to your records and say what the rest was',
              () => StatementScreen(store: store),
            ),
            page(
              Icons.luggage_outlined,
              'Groups and trips',
              'Open, rename or delete them',
              () => GroupsScreen(store: store),
            ),
            page(
              Icons.sell_outlined,
              'Categories',
              'Add, edit, or leave one out of your spending',
              () => CategoriesScreen(store: store),
            ),
            if (account != null) BackupTile(account: account),
            page(
              Icons.file_open_outlined,
              'Import a file',
              'Check what it adds before it’s saved',
              () => ImportScreen(store: store),
            ),
            page(
              Icons.ios_share,
              'Export',
              'A spreadsheet, or a file to import again',
              () => ExportScreen(store: store),
            ),
          ],
        ),
      );
    },
  );
}
