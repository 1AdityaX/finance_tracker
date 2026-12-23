import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/money.dart';
import '../data/month.dart';
import '../data/spending.dart';
import '../theme.dart';

const _weekdays = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', //
  'Friday', 'Saturday', 'Sunday',
];

/// "Wednesday 23".
String dayName(DateTime date) => '${_weekdays[date.weekday - 1]} ${date.day}';

/// The month in a sentence over a bar for each day: solid for what a day
/// took, open for what a coming day can take.
///
/// It redraws from whatever [money] it is given, so while something is being
/// typed the month answers before it is saved.
class MonthHero extends StatelessWidget {
  const MonthHero({
    super.key,
    required this.money,
    this.compact = false,
    this.showDays = true,
    this.selected,
    this.onSelect,
  });
  final MonthMoney money;

  /// Whether to draw the bars. There is nothing to see before the first
  /// record.
  final bool showDays;

  /// Smaller, above the line being typed.
  final bool compact;

  /// The day being looked at.
  final int? selected;

  /// Called with a day tapped or slid to. Null when days can't be picked.
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final look = Look.of(context);
    final headline = monthHeadline(money);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Large to begin with, so it needn't grow as much as the rest.
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.4,
          child: Semantics(
            header: true,
            headingLevel: 1,
            liveRegion: compact,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: headline.first),
                  if (headline.second.isNotEmpty)
                    TextSpan(
                      text: '\n${headline.second}',
                      // Without a plan this only compares; the total is what
                      // matters.
                      style: money.budget == null ? text.titleMedium : null,
                    ),
                ],
              ),
              style: (compact ? text.headlineSmall : text.displaySmall)
                  ?.copyWith(color: look.onHero, fontFeatures: tabular),
            ),
          ),
        ),
        if (showDays) ...[
          SizedBox(height: compact ? 8 : 14),
          DayBars(
            money: money,
            height: compact ? 52 : 112,
            selected: selected,
            onSelect: onSelect,
          ),
        ],
      ],
    );
  }
}

/// A bar for every day of the month. Slide or tap to look at one.
class DayBars extends StatefulWidget {
  const DayBars({
    super.key,
    required this.money,
    required this.height,
    this.selected,
    this.onSelect,
  });
  final MonthMoney money;
  final double height;
  final int? selected;
  final ValueChanged<int>? onSelect;

  @override
  State<DayBars> createState() => _DayBarsState();
}

class _DayBarsState extends State<DayBars> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );
  late _Bars _from = _Bars.of(widget.money);
  late _Bars _to = _from;

  MonthMoney get money => widget.money;

  @override
  void didUpdateWidget(DayBars old) {
    super.didUpdateWidget(old);
    final next = _Bars.of(money);
    if (next.sameAs(_to)) return;
    // Another month has other days, so it doesn't grow out of this one.
    final sameMonth = old.money.month == money.month;
    _from = sameMonth ? _Bars.lerp(_from, _to, _progress) : next;
    _to = next;
    if (!sameMonth || MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  double get _progress => Curves.easeOutCubic.transform(_controller.value);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _select(double x, double width) {
    final day = (x / width * money.days).floor().clamp(0, money.days - 1) + 1;
    _choose(day);
  }

  void _choose(int day) {
    if (day == widget.selected || day < 1 || day > money.days) return;
    HapticFeedback.selectionClick();
    widget.onSelect!(day);
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final canSelect = widget.onSelect != null;
    final day = widget.selected ?? money.today ?? money.days;
    String describe(int day) {
      final date = DateTime(money.month.year, money.month.month, day);
      final spent = money.spent[day];
      final ahead = money.ahead(day);
      return [
        '${dayName(date)} ${monthName(date)}',
        if (spent > 0 || ahead == 0) '${rupees(spent)} spent',
        if (ahead > 0) '${rupees(ahead)} to spend',
      ].join(', ');
    }

    final bars = LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onTapUp: canSelect
            ? (d) => _select(d.localPosition.dx, box.maxWidth)
            : null,
        onHorizontalDragStart: canSelect
            ? (d) => _select(d.localPosition.dx, box.maxWidth)
            : null,
        onHorizontalDragUpdate: canSelect
            ? (d) => _select(d.localPosition.dx, box.maxWidth)
            : null,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            size: Size(box.maxWidth, widget.height),
            painter: _BarsPainter(
              bars: _Bars.lerp(_from, _to, _progress),
              today: money.today,
              selected: widget.selected,
              look: look,
            ),
          ),
        ),
      ),
    );
    return Semantics(
      container: true,
      slider: canSelect,
      label: canSelect ? 'Look at a day' : 'The month day by day',
      value: canSelect ? describe(day) : null,
      increasedValue: canSelect && day < money.days ? describe(day + 1) : null,
      decreasedValue: canSelect && day > 1 ? describe(day - 1) : null,
      onIncrease: canSelect && day < money.days ? () => _choose(day + 1) : null,
      onDecrease: canSelect && day > 1 ? () => _choose(day - 1) : null,
      excludeSemantics: true,
      child: Column(
        children: [
          SizedBox(height: widget.height, child: bars),
          _DayLabels(money: money, selected: widget.selected),
        ],
      ),
    );
  }
}

/// The dates under the bars: the first, every week, today, the last, and the
/// day being looked at.
class _DayLabels extends StatelessWidget {
  const _DayLabels({required this.money, required this.selected});
  final MonthMoney money;
  final int? selected;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(color: Look.of(context).onHero);
    final today = money.today;
    final selected = this.selected;
    // Each keeps clear of the ones that matter more.
    final showToday =
        today != null &&
        (selected == null || selected == today || (selected - today).abs() > 3);
    final days = [
      for (final day in [1, 8, 15, 22, money.days])
        if ((!showToday || (day - today).abs() > 3) &&
            (selected == null || (day - selected).abs() > 1))
          day,
      if (showToday) today,
      if (selected != null && selected != today) selected,
    ];
    // Capped so labels never run into each other.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: SizedBox(
        height: 22,
        child: CustomMultiChildLayout(
          delegate: _LabelLayout(days, money.days),
          children: [
            for (final day in days)
              LayoutId(
                id: day,
                child: Text(
                  day == today ? 'Today' : '$day',
                  maxLines: 1,
                  style: day == today || day == selected
                      ? style?.copyWith(fontWeight: FontWeight.w700)
                      : style,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Centres each label under its day, kept inside the edges.
class _LabelLayout extends MultiChildLayoutDelegate {
  _LabelLayout(this.labels, this.days);
  final List<int> labels;
  final int days;

  @override
  void performLayout(Size size) {
    for (final day in labels) {
      final label = layoutChild(day, BoxConstraints.loose(size));
      final center = (day - 0.5) / days * size.width;
      final x = (center - label.width / 2).clamp(0.0, size.width - label.width);
      positionChild(day, Offset(x, size.height - label.height));
    }
  }

  @override
  bool shouldRelayout(_LabelLayout old) =>
      old.days != days || old.labels.join() != labels.join();
}

/// Heights for each day as fractions of the strip.
class _Bars {
  _Bars(this.spent, this.ahead, this.cut);

  /// Scaled so an ordinary day is easy to see. A day far above the rest,
  /// like rent, is cut off at the top rather than flattening every other day.
  factory _Bars.of(MonthMoney m) {
    final spent = [for (var d = 1; d <= m.days; d++) m.spent[d]];
    final ahead = [for (var d = 1; d <= m.days; d++) m.ahead(d)];
    final some = spent.where((s) => s > 0).toList()..sort();
    final usual = some.isEmpty ? 0 : some[some.length ~/ 2];
    final tallest = [
      for (var i = 0; i < spent.length; i++) spent[i] + ahead[i],
    ].fold(0, math.max);
    final cap = [usual * 5, ahead.fold(0, math.max), 10000].fold(0, math.max);
    final top = math.max(1, math.min(tallest, cap));
    return _Bars(
      [for (final s in spent) math.min(s / top, 1)],
      [for (final a in ahead) math.min(a / top, 1)],
      [for (final s in spent) s > top],
    );
  }

  static _Bars lerp(_Bars a, _Bars b, double t) {
    if (t >= 1 || a.spent.length != b.spent.length) return b;
    double mix(double x, double y) => x + (y - x) * t;
    return _Bars(
      [for (var i = 0; i < b.spent.length; i++) mix(a.spent[i], b.spent[i])],
      [for (var i = 0; i < b.ahead.length; i++) mix(a.ahead[i], b.ahead[i])],
      b.cut,
    );
  }

  final List<double> spent;
  final List<double> ahead;

  /// Days taller than the strip.
  final List<bool> cut;

  bool sameAs(_Bars other) {
    if (other.spent.length != spent.length) return false;
    for (var i = 0; i < spent.length; i++) {
      if (other.spent[i] != spent[i] || other.ahead[i] != ahead[i]) {
        return false;
      }
    }
    return true;
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.bars,
    required this.today,
    required this.selected,
    required this.look,
  });
  final _Bars bars;
  final int? today;
  final int? selected;
  final Look look;

  @override
  void paint(Canvas canvas, Size size) {
    final count = bars.spent.length;
    final slot = size.width / count;
    final width = math.min(9.0, slot * 0.7);
    // Room for the outline at the top.
    final tall = size.height - 2;
    final solid = Paint()..color = look.spent;
    final open = Paint()..color = look.ahead;
    final line = Paint()
      ..color = look.onHero
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final strong = Paint()
      ..color = look.onHero
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    const round = Radius.circular(3);

    for (var i = 0; i < count; i++) {
      final left = slot * i + (slot - width) / 2;
      if (selected == i + 1) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(slot * i, 0, slot, size.height),
            const Radius.circular(4),
          ),
          Paint()..color = look.picked,
        );
      }
      final spent = bars.spent[i] * tall;
      final ahead = math.min(bars.ahead[i] * tall, tall - spent);
      if (ahead > 1.5) {
        final rect = Rect.fromLTRB(
          left + 0.75,
          size.height - spent - ahead + 0.75,
          left + width - 0.75,
          size.height - spent - (spent > 0 ? 0 : 0.75),
        );
        final shape = RRect.fromRectAndCorners(
          rect,
          topLeft: round,
          topRight: round,
          bottomLeft: spent > 0 ? Radius.zero : round,
          bottomRight: spent > 0 ? Radius.zero : round,
        );
        canvas
          ..drawRRect(shape, open)
          ..drawRRect(shape, selected == i + 1 ? strong : line);
      }
      if (spent > 0) {
        final top = ahead > 1.5 ? Radius.zero : round;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(left, size.height - spent, width, spent),
            topLeft: top,
            topRight: top,
          ),
          solid,
        );
        if (bars.cut[i]) {
          // A gap near the top says the bar goes on past it.
          canvas.drawRect(
            Rect.fromLTWH(left - 1, size.height - spent + 8, width + 2, 3),
            Paint()..color = look.hero,
          );
        }
      } else if (ahead <= 1.5) {
        // Days with nothing still have a place.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, size.height - 2, width, 2),
            const Radius.circular(1),
          ),
          Paint()..color = look.onHero.withValues(alpha: 0.35),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.bars != bars ||
      old.selected != selected ||
      old.look != look ||
      old.today != today;
}
