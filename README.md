# Between

A Flutter app for tracking what you spend, alone or shared with friends, and who owes whom. Records live in a SQLite database on the device and work offline. Google sign-in is optional and backs records up to Firestore. There are no bank connections.

Platforms: Android and iOS.

## How it works

- An **expense** is one payment, like ₹235 of snacks: who paid, who shared it and how it was split.
- A **category** is the kind of spending, like Food or Fuel. It only sorts your own spending and never changes what anyone owes.
- A **group** keeps the expenses of one occasion together, like a trip, with its own totals and balances. Most expenses aren't in one. In the code and saved data a group is a `Bill`, and expenses in no group are in the built-in General bill.

The app has three tabs, and a **What did you spend?** line that is always one tap away.

### Adding

Type one line. The app reads it as you type, shows what it understood, and updates the month above as if it were already saved. Tap any part to change it.

| Type | It becomes |
| --- | --- |
| `235 snacks` | Something you bought, just yours |
| `235 snacks with Rahul and Priya` | You paid, split equally between three |
| `Rahul paid 300 auto` | Rahul paid, and you share it |
| `Priya paid me 200`, `got 200 from Priya` | A payment received |
| `sent 380 to Rahul`, `paid Rahul 380` | A payment sent |
| `5000 from Mom for fees`, `salary 45000` | Money in, which nobody owes back |
| `1200 bus in Goa trip` | An expense in that group |
| `150 lunch yesterday`, `on Monday`, `12 dec` | The same, on that day |
| `1000-300 shoes`, `3x45 tea`, `5k rent` | Sums |
| `dinner` | Words without an amount search everything recorded |

- Whatever isn't understood stays in the name, so nothing is lost. What you pick by hand stays picked while you go on typing.
- Someone new after "with" or before "paid" is included straight away, marked as new, and saved only with the record. **Leave out** keeps the word in the name instead. Everyday things like cake are not taken for people.
- The category is the one you used last time for that name, or one that fits everyday things like biryani or an auto, whatever you call it. If none of yours fits, a new one is offered; with no categories at all, the first comes with the expense.
- With nothing typed, the line lists what you often buy at this time of day.
- **Split equally** opens the other ways to split: by quantity, percentage, amount or item. A payment's **Toward the balance** lets you pick the expenses it pays.
- Every save can be undone from the message at the bottom, or later with **Undo the last change** in the menu.

To split one bill where people had different things, choose **By item**. Add each item with what it cost and tick who shared it; each item is split equally between its people, and the items must add up to the total. A friend's page shows which items they owe for.

Money fields take sums too: `1000-300` is read as ₹700, shown as "= ₹700" while you type and replaced by 700 when you leave the field. `+`, `−`, `×`, `÷` and brackets work, with × and ÷ before + and −. The arithmetic is exact; only the result is rounded to the paisa.

### Month

The top says what is left for today and for each day after. Below it is a bar for every day: solid for what a day took, open for what a coming day can still take. A day far above the rest is cut off at the top, with a gap in its bar.

- Slide or tap to a past day to see it. Slide to a coming day to set money aside for it, like a birthday; the other days shrink to make room.
- **Moments** lists the month by day. Expenses shared with the same people on one day fold into one row, like "Saturday evening with Rahul and Priya", and so do a group's. **Category** and **People** group it those ways.
- When several busy days with the same people look like a trip, the app offers to keep them together as a group. It doesn't offer for people you share with all the time, and "Not a trip" stops it asking about those.
- The arrows go to earlier months, which show how they ended against their plan.

Spending is your share of each expense. Money you paid for friends is what they owe you, not spending, and payments between people never count. A category can be left out of your spending, for large costs someone else paid for, like college fees; its expenses are listed apart.

### Plan

A plan is the most you'd like to spend in each category in a month. The app suggests one from your last three months, or from this month once there is a week to go by. It carries on to the months after until you change it. Nothing is ever blocked.

What is left is shared evenly between the days left, today included, after taking out money set aside. Spending more today doesn't fail anything; it lowers the days after a little. When a category goes over and another has enough to spare, one tap moves the difference, for that month only. Categories without a limit count as **Everything else**.

### People

Each friend is a bar either side of a middle line: what you owe to the left, what you're owed to the right. A friend's page settles everything in one tap, words a reminder to copy, and lists what is still open, oldest first, then everything between you. Payments, and what you owe each other, settle the oldest expenses first.

### The menu

Undo, groups and trips, categories, backup, import and export.

## Sorting a bank statement

**Sort a bank statement** in the menu reads a statement as `.xls` (as HDFC gives it) or CSV, and matches it to your records:

- Lines are matched by the bank's reference, then by amount and day for what you typed in by hand. Payments that were reversed cancel out. The statement's running balance proves every line was read right.
- The rest are numbered cards, with a guess where there is something to go by: who it was before, a friend's name, what was written when paying, or what the shop sells. Money from a friend that exactly fits what is open for some expenses pays those.
- Tap a card to say what it was, or say it in your own words: `3 was petrol with Rahul, 1200 each, skip 5`. English, Hinglish and Tanglish work.
- Nothing is saved until **Save**, and one undo takes it all back. Payees and lines left out are remembered for the next statement.

Saying it needs the assistant, a small language model that runs on the phone (Android 9 or later, 64-bit). It only turns words into short instructions, and is never shown the statement. The app finds the lines and people and does the sums, and asks when something doesn't fit: "₹1,200 each for 2 is ₹2,400, but this was ₹4,800." It can only write names, amounts and words you typed. See [tool/assistant](tool/assistant/README.md) for how it is taught and how well it does.

## Importing

**Import a file** in the menu adds records from a file, such as a bank statement sorted into expenses. Choose the file and the app shows what it would add: how many expenses, payments and money in, their dates, and any new friends, categories and groups. Nothing is saved until you tap "Add to my records", and Undo takes it back.

The file is a ledger in the same JSON format the app saves (see [Data](#data)), at any supported version. Importing:

- only adds, unless the file lists records to update; nothing else you have is changed, and nothing is removed.
- matches friends, categories and groups to yours by name, ignoring case, so it never makes a second friend with the same name.
- skips expenses, payments and money in whose id you already have, so importing a file twice adds nothing. Plans and money set aside come in only for months and days you have none for.
- refuses a file whose records don't add up, such as exact parts that don't total the amount or a payment toward an expense not in the file, and says which record. Nothing is saved.

To correct records you already have, list their ids under `update` at the top level of the file, e.g. `"update": ["hdfc-0000621007371279"]`. Each listed expense, payment or money in replaces the one with the same id, keeping its place and the payments toward it, and the preview lists it under Updates. A listed record you don't have yet is added; one that is already the same is skipped. Undo takes the whole import back.

## Exporting

**Export** in the menu saves every record to a file you pick with the phone's save dialog (Android only for now). Nothing on the phone changes.

- **Spreadsheet (CSV)** has one row per expense, payment and money in, oldest first, for Excel or Google Sheets. Its columns are Date, Type, Description, Category, Group, Amount, Paid by, Your share, Shared with (everyone in an expense and their share) and In your spending. Amounts are plain rupees like `1200.50`, so spreadsheets read them as numbers.
- **Between file (JSON)** is the whole ledger in the format the app saves (see [Data](#data)), including friends, groups and categories. Importing brings it back, on this phone or another, so it also works as a backup you keep yourself.

Files are named by date, like `between-2026-11-08.csv`.

## Cloud backup

Android only for now. After tapping **Back up to Google** in the menu and signing in:

- Changes are saved on the phone first, then copied to Firestore in the background. Offline changes are sent when the phone reconnects.
- After a reinstall or on a new phone, **Restore from Google** on the welcome screen (or **Back up to Google** in the menu) brings records back.
- Changes from another phone arrive the next time the app opens. Merging is per record: a record changed on one side takes that side's version. A record changed on both sides keeps this phone's version, and an edit wins over a deletion.
- Signing out keeps records on the phone and stops backing up.

Records are stored under `users/{uid}`, one document per record; security rules limit each user to their own. Without a Firebase config the app still builds and runs, and the backup row is hidden. A failed backup shows a dot on the menu button.

## Getting started

Requires Flutter 3.44 (stable, Dart 3.12) and an Android emulator or device, or Xcode with an iOS simulator.

```sh
flutter pub get
flutter run
```

For Firebase backup and release signing, see [CONTRIBUTING.md](CONTRIBUTING.md).

## Project structure

```
lib/
  main.dart              App entry: storage, cloud backup when set up, load-error screen
  theme.dart             Colours (light and dark), type, category colours and icons
  data/
    money.dart           Paise formatting, parsing sums, and exact apportioning
    ledger.dart          Friend, Bill (a group), Category, Expense, Payment, Plan, Aside
    spending.dart        Your spending in a month, by category and by group
    month.dart           What each day has left, the headline, and suggesting a plan
    moments.dart         Folding what belongs together, spotting trips, your usuals
    settle.dart          Settling up in one payment, and wording a reminder
    search.dart          Finding records by any word
    store.dart           Persistence (SQLite), undo, and upgrading old data
    cloud.dart           Syncing with a cloud copy: diffs, three-way merge, SyncedStorage
    import.dart          Adding records from a file, matched to yours by name
    export.dart          Records as a CSV spreadsheet or a JSON file
  bank/
    xls.dart             Reading old Excel files and delimited text
    statement.dart       A statement's lines, checked against its balances
    reconcile.dart       Matching lines to records, and guessing at the rest
    decision.dart        What a line was, and the one way it becomes records
    told.dart            Reading the assistant's instructions, and checking them
    sorting.dart         Going through a statement until it is saved
    assistant.dart       The language model on the phone
  cloud/
    firestore_cloud.dart The ledger in Firestore, one document per record
    account.dart         Google sign-in, and keeping the ledger in step with Firestore
  flows/
    typed.dart           Reading one typed line
    category_guess.dart  Which category a name belongs in
    composer.dart        A record built from the line, and what is picked by hand
    ask.dart             The answers a record needs: text, amount, pick, split, settle
    flows.dart           Expense, payment, money in, group, friend and category
  screens/
    home_screen.dart     The three tabs and the line to add from
    compose_screen.dart  Typing a line, its chips, search, and changing a record
    month_tab.dart       A month: days, moments, categories, people, trips
    month_hero.dart      The headline and the bar for each day
    plan_tab.dart        Limits, covering one from another, money set aside
    plan_setup.dart      A suggested plan with sliders
    people_tab.dart      Who owes whom
    friend_screen.dart   One friend: settling up, a reminder, what is open
    more_sheet.dart      The menu
    statement_screen.dart  Sorting a bank statement
    groups_screen.dart, bill_screen.dart             Groups, and one group
    categories_screen.dart, category_screen.dart     Categories, and one category
    import_screen.dart, export_screen.dart, backup.dart
    ask_views.dart       The full page for one answer, such as a split
    sheets.dart          Saving with undo, short forms, and opening an answer
    rows.dart            Rows for records and lists
    money_field.dart     Money fields that take sums, and the + − × ÷ keys
    widgets.dart         Shared headings, labels, and the undo message
assets/fonts/            Figtree, by Erik Kennedy, under the SIL Open Font License
test/                    Unit tests for data, reading lines and flows, widget tests for the app
```

### How a line becomes a record

`readLine` turns text into a `Typed` value and never fails. `Composer` fills in a `CommandFlow` from it, skipping answers in `pick`. A flow is plain Dart: it holds its answers as `Ask` objects, each with a `problem` (null when valid) and a `phrase` for its chip; `save()` turns them into a new `Ledger`, and `review` lists what that means for everyone. All of it is tested without widgets, in `typed_test.dart`, `composer_test.dart` and `flows_test.dart`.

To teach it a new phrase, add a case to `test/typed_test.dart` first, then to `_Line` in `typed.dart`. To teach it an everyday thing, add the word to `_kinds` in `category_guess.dart`.

## Money rules

- Money is stored as integer paise and shown with Indian digit grouping, e.g. ₹12,34,567.50.
- Shares always sum to the total. Equal, quantity and percentage splits, and each item in a split by item, hand out leftover paise by largest remainder, ties broken by person id, so rounding is deterministic.
- Percentages are stored as basis points, so 33.33% is exact.
- If exactly one share is left blank, it gets the remainder.
- A positive balance means the friend owes you; negative means you owe them. Expenses only between other people don't affect your balances.
- Money received lowers what a friend owes you; money sent lowers what you owe them. Money in affects no balance.
- A payment can go toward several expenses. Ticked expenses are paid in the order ticked, each up to what is still open on it. For example, ₹31 toward ₹15 of lollipops then ₹17.50 of nachos pays the lollipops in full and ₹16 of the nachos, leaving ₹1.50 open. Any remainder goes to the overall balance. If the money runs out before a ticked expense, it can't be saved until that one is unticked or reordered. Nothing is counted twice.
- The part of a payment that goes to an expense counts in that expense's group; the rest counts in the payment's group, and a group's page lists every payment with money in it. Opening a payment doesn't change its allocation unless you change the amount or the ticks.
- Deleting an expense keeps its payments; what they put toward it moves to the overall balance. Deleting a group deletes its expenses and moves its payments to General.

## Data

The ledger is one JSON document in a single SQLite row (`shared_expenses.db`, table `tracker_state`), written in one statement per change. A failed save keeps the previous state; a failed load is reported without writing anything.

The document has a `version`, currently 8:

- 3 added categories.
- 4 lets a payment go toward several expenses (`settles`: expense id to paise, in order).
- 5 adds money in (`incomes`) and categories excluded from spending (`counted: false`).
- 6 adds splitting by item (`split: items`, with `items`: name, amount and people for each).
- 7 adds monthly plans (`plans`: limits by category id from a month on, and `moves` for that month alone), money set aside for a day (`asides`), and `loose` on expenses you said aren't part of a trip.
- 8 adds what bank statements teach: `known` payees and what they usually are, and `passed` lines that were left out or are a record you typed in.

Older data loads as is; a payment that named one expense puts its whole amount toward it. Version 1 data is upgraded on load with balances unchanged (see `decodeLedger` in `lib/data/store.dart`). Format changes must add an upgrade path, never reset data.

Undo keeps the last 50 changes, in memory only.

With backup on, `SyncedStorage` (`lib/data/cloud.dart`) wraps the SQLite storage. It writes locally first and sends each change to Firestore without waiting. It keeps the last known cloud state in `cloud_base.db` so it can tell what changed on each side. Merging is plain Dart, tested in `test/cloud_test.dart` against an in-memory cloud.

## Development

```sh
dart format lib test
flutter analyze
flutter test
```

`analysis_options.yaml` enables strict casts, inference and raw types, plus some extra lints.

### Manual device checks

Widget tests use a simulated keyboard. After changing the line or its sheets, check on a real device that:

- The line, its chips and the save button stay in view above the keyboard.
- Sliding across the month's bars picks days without scrolling the page.
- At the largest system text size, every button can be reached.
- Android's back gesture closes a sheet, then the line, then goes to Month, then leaves.

## Releasing

**Application ID.** The app still uses the template IDs `com.example.finance_tracker` (Android) and `com.example.financeTracker` (iOS). Pick permanent ones before publishing; they can't change after release.

**Android signing.** Always sign releases with the same key. Android won't install an update signed with a different key, and uninstalling erases the app's records. Release builds read `android/key.properties` (gitignored; CONTRIBUTING.md shows how to make a key):

```properties
storePassword=<keystore password>
keyPassword=<key password>
keyAlias=upload
storeFile=<keystore path, absolute or relative to android/app>
```

Without it, release builds use debug signing so `flutter run --release` works locally. See [Build and release an Android app](https://docs.flutter.dev/deployment/android).

**iOS signing.** Set the development team and bundle identifier in `ios/Runner.xcworkspace` in Xcode.

## Not yet implemented

Receipt scanning, PDF and .xlsx statements, notifications, live sync between phones, and cloud backup on iOS.
