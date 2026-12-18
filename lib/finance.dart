import 'dart:math';

import 'catalog.dart';

import 'model.dart';

typedef Due = ({DateTime date, int amount, int index, Entry? paid});
typedef Payment = ({Loan loan, Due due});

// A new Book is published after each write. Its indexes live only as long as it does.
final _indexes = Expando<_Index>();
int _month(DateTime d) => d.year * 12 + d.month;

class _Index {
  final paid = <int, Map<int, Entry>>{};
  final periods = <Loan, List<Due>>{};
  final months = <int, List<Entry>>{};
  final sorted = <int>{};
  final totals = <(int, bool), int>{};
  final amounts = <int, int>{};
  Map<DateTime, List<Payment>>? calendar;
  List<Entry>? recent;
  int balance, outstanding = 0;
  _Index(Book book) : balance = book.opening {
    for (final l in book.loans) {
      outstanding += l.total;
    }
    for (final e in book.entries) {
      final month = _month(e.when);
      (months[month] ??= []).add(e);
      final key = (month, e.amount > 0);
      totals[key] = (totals[key] ?? 0) + e.amount.abs();
      balance += e.amount;
      if (e.loan != null) {
        (paid[e.loan!] ??= {})[e.period!] = e;
        outstanding += e.amount;
      }
    }
  }
}

extension Finance on Book {
  _Index get _idx => _indexes[this] ??= _Index(this);
  Map<DateTime, List<Payment>> byDate() {
    final idx = _idx;
    if (idx.calendar != null) return idx.calendar!;
    final days = <DateTime, List<Payment>>{};
    for (final loan in loans) {
      for (final due in schedule(loan)) {
        if (due.paid == null) {
          final m = _month(due.date);
          idx.amounts[m] = (idx.amounts[m] ?? 0) + due.amount;
          (days[due.date] ??= []).add((loan: loan, due: due));
        }
      }
    }
    return idx.calendar = days;
  }

  Map<String, int> reminders(DateTime now) {
    final result = <String, int>{};
    final today = day(now);
    for (final p in pending) {
      final d = p.date;
      if (!d.isAfter(today)) continue;
      final key = stamp(DateTime(d.year, d.month, d.day - 1));
      result[key] = (result[key] ?? 0) + p.amount;
    }
    return result;
  }

  List<Entry> get recent {
    if (_idx.recent != null) return _idx.recent!;
    final dates = _idx.months.keys.toList()..sort((a, b) => b.compareTo(a));
    final list = <Entry>[];
    for (final m in dates) {
      list.addAll(history(_idx.months[m]!.first.when).take(5 - list.length));
      if (list.length == 5) break;
    }
    return _idx.recent = list;
  }

  int get balance => _idx.balance;
  List<Entry> history(DateTime m) {
    final key = _month(m);
    final list = _idx.months[key];
    if (list == null) return const [];
    if (_idx.sorted.add(key)) {
      list.sort(
        (a, b) => b.when.compareTo(a.when) != 0
            ? b.when.compareTo(a.when)
            : b.id.compareTo(a.id),
      );
    }
    return list;
  }

  int sum(DateTime m, bool incoming) => _idx.totals[(_month(m), incoming)] ?? 0;
  List<Due> schedule(Loan l) => _idx.periods.putIfAbsent(l, () => _schedule(l));
  List<Due> _schedule(Loan l) {
    final paid = _idx.paid[l.id] ?? const <int, Entry>{};
    final rest = l.total + paid.values.fold<int>(0, (s, e) => s + e.amount);
    final n = l.count - paid.length;
    if (rest < n || n < 0 || (n == 0 && rest != 0)) {
      throw const FormatException('Tổng nợ không phù hợp với các kỳ đã trả.');
    }
    var left = n;
    return List.generate(l.count, (i) {
      final p = paid[i];
      final d = l.first;
      final end = DateTime(d.year, d.month + i + 1, 0);
      final amount =
          p?.amount.abs() ?? (rest ~/ n + (left-- <= rest % n ? 1 : 0));
      return (
        date: DateTime(end.year, end.month, min(d.day, end.day)),
        amount: amount,
        index: i,
        paid: p,
      );
    });
  }

  Iterable<Due> get pending =>
      loans.expand(schedule).where((d) => d.paid == null);
  int get outstanding => _idx.outstanding;
  int get afterPayoff => balance - outstanding;
  int due(DateTime m, {bool overdue = true}) {
    byDate();
    final key = _month(m);
    final amounts = _idx.amounts;
    if (!overdue) return amounts[key] ?? 0;
    var sum = 0;
    amounts.forEach((k, v) {
      if (k <= key) sum += v;
    });
    return sum;
  }

  void validate() {
    void check(bool valid) {
      if (!valid) throw const FormatException('Dữ liệu không hợp lệ');
    }

    bool money(int v) => v >= 0 && v <= limit;
    bool label(String s) => s.trim().isNotEmpty && s.length <= 240;
    check(
      opening >= -limit && opening <= limit && money(income) && money(cost),
    );
    check(theme >= 0 && theme <= 2);
    final types = <int, bool>{};
    final names = <(bool, String)>{};
    for (final c in categories) {
      check(
        c.id > 0 &&
            !types.containsKey(c.id) &&
            c.name.trim().isNotEmpty &&
            c.name.length <= 80 &&
            names.add((c.income, c.name.trim().toLowerCase())) &&
            iconKeys.contains(c.icon) &&
            c.color >= 0xff000000 &&
            c.color <= 0xffffffff &&
            c.position >= 0,
      );
      types[c.id] = c.income;
    }
    check(types[debtCategory] != true);
    final ids = <int>{};
    final byId = <int, Loan>{};
    var volume = BigInt.from(opening.abs());
    for (final l in loans) {
      check(
        l.id > 0 &&
            !byId.containsKey(l.id) &&
            label(l.name) &&
            l.name.length <= 200 &&
            l.principal > 0 &&
            [l.principal, l.interest, l.fee].every(money) &&
            l.count >= 1 &&
            l.count <= 600 &&
            l.total >= l.count,
      );
      byId[l.id] = l;
      volume += BigInt.from(l.total);
    }
    final keys = <(int, int)>{};
    final today = day(DateTime.now());
    for (final e in entries) {
      check(
        types[e.category] == (e.amount > 0) &&
            (e.loan == null || e.category == debtCategory) &&
            ids.add(e.id) &&
            e.id > 0 &&
            label(e.name) &&
            e.amount != 0 &&
            e.amount >= -3 * limit &&
            e.amount <= limit &&
            !e.when.isAfter(today),
      );
      volume += BigInt.from(e.amount.abs());
      if (e.loan != null) {
        final l = byId[e.loan];
        check(
          l != null &&
              e.amount < 0 &&
              e.period != null &&
              e.period! >= 0 &&
              e.period! < l.count &&
              keys.add((l.id, e.period!)),
        );
      } else {
        check(e.period == null);
      }
    }
    check(volume < BigInt.from(9000000000000000000));
    for (final l in loans) {
      schedule(l);
    }
  }
}
