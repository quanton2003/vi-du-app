import 'model.dart';

class Period {
  final DateTime start, end;
  const Period(this.start, this.end);
  static DateTime shift(DateTime d, int days) =>
      DateTime(d.year, d.month, d.day + days);
  static int length(DateTime a, DateTime b) => DateTime.utc(
    b.year,
    b.month,
    b.day,
  ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
  int get days => length(start, end);
  bool has(DateTime date) => !date.isBefore(start) && date.isBefore(end);
  Period get previous => Period(shift(start, -days), start);
  factory Period.preset(int i, DateTime date) {
    final now = day(date);
    final tomorrow = shift(now, 1);
    return switch (i) {
      0 => Period(now, tomorrow),
      1 => Period(shift(now, 1 - now.weekday), tomorrow),
      2 => Period(month(now), tomorrow),
      3 => Period(month(now, -1), month(now)),
      4 => Period(DateTime(now.year), tomorrow),
      _ => Period(month(now, i == 6 ? -5 : -11), tomorrow),
    };
  }
}

class Totals {
  int income = 0, expense = 0;
  void add(int amount) {
    if (amount > 0) {
      income += amount;
    } else {
      expense -= amount;
    }
  }

  int get net => income - expense;
}

class Report {
  final Period period;
  final total = Totals();
  final groups = <int, int>{};
  final items = <int, List<Entry>>{};
  final bars = <DateTime, Totals>{};
  int previous = 0;
  bool get monthly => period.days > 31;
  int get daily => total.expense ~/ period.days;
  Report(Book book, this.period, {Period? compare}) {
    final earlier = compare ?? period.previous;
    for (
      var d = monthly ? month(period.start) : period.start;
      d.isBefore(period.end);
      d = monthly ? month(d, 1) : Period.shift(d, 1)
    ) {
      bars[d] = Totals();
    }
    for (final e in book.entries) {
      if (earlier.has(e.when) && e.amount < 0) previous -= e.amount;
      if (!period.has(e.when)) continue;
      total.add(e.amount);
      bars[monthly ? month(e.when) : day(e.when)]!.add(e.amount);
      groups[e.category] = (groups[e.category] ?? 0) + e.amount.abs();
      (items[e.category] ??= []).add(e);
    }
  }
  List<int> ids(Book book, bool income) {
    final types = {for (final c in book.categories) c.id: c.income};
    return groups.keys.where((id) => types[id] == income).toList()
      ..sort((a, b) => groups[b]!.compareTo(groups[a]!));
  }
}

String percent(int amount, int total) {
  if (total == 0) return '0%';
  final v =
      (BigInt.from(amount) * BigInt.from(1000) + BigInt.from(total ~/ 2)) ~/
      BigInt.from(total);
  return '${v ~/ BigInt.from(10)},${v % BigInt.from(10)}%';
}
