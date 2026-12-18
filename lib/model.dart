import 'catalog.dart';

typedef DataRowMap = Map<String, Object?>;
const limit = 999999999999999;
DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime month(DateTime d, [int shift = 0]) =>
    DateTime(d.year, d.month + shift);
String stamp(DateTime d) => d.toIso8601String().split('T').first;
DateTime date(Object? raw) {
  final d = DateTime.parse(raw as String);
  if (stamp(d) != raw || d.year < 1900 || d.year > 2200) {
    throw const FormatException();
  }
  return d;
}

class Entry {
  final int id, amount;
  final String name;
  final DateTime when;
  final int? loan, period;
  final int category;
  Entry(
    this.id,
    this.name,
    this.amount,
    this.when, [
    this.loan,
    this.period,
    int? category,
  ]) : category =
           category ??
           (loan != null
               ? debtCategory
               : amount > 0
               ? 11
               : 31);
  Entry.read(DataRowMap r)
    : this(
        r['id'] as int,
        r['name'] as String,
        r['amount'] as int,
        date(r['day']),
        r['loan'] as int?,
        r['period'] as int?,
        r['category'] as int?,
      );
  DataRowMap get row => {
    'id': id,
    'name': name,
    'amount': amount,
    'day': stamp(when),
    'loan': loan,
    'period': period,
    'category': category,
  };
}

class Loan {
  final int id, principal, interest, fee, count;
  final String name;
  final DateTime first;
  Loan(
    this.id,
    this.name,
    this.principal,
    this.interest,
    this.fee,
    this.count,
    this.first,
  );
  int get total => principal + interest + fee;
  Loan.read(DataRowMap r)
    : this(
        r['id'] as int,
        r['name'] as String,
        r['principal'] as int,
        r['interest'] as int,
        r['fee'] as int,
        r['count'] as int,
        date(r['first']),
      );
  DataRowMap get row => {
    'id': id,
    'name': name,
    'principal': principal,
    'interest': interest,
    'fee': fee,
    'count': count,
    'first': stamp(first),
  };
}

class Book {
  final int opening, income, cost, theme;
  final List<Category> categories;
  Category category(int id) => categories.firstWhere((c) => c.id == id);
  final List<Entry> entries;
  final List<Loan> loans;
  const Book({
    this.opening = 0,
    this.theme = 0,
    this.categories = defaults,
    this.income = 0,
    this.cost = 0,
    this.entries = const [],
    this.loans = const [],
  });
  DataRowMap get settings => {
    'opening': opening,
    'theme': theme,
    'income': income,
    'cost': cost,
  };
  DataRowMap get json => {
    'version': 2,
    'categories': categories.map((c) => c.row).toList(),
    ...settings,
    'entries': entries.map((e) => e.row).toList(),
    'loans': loans.map((e) => e.row).toList(),
  };
  factory Book.read(DataRowMap r) {
    final legacy = r['version'] == 1;
    if (!legacy && (r['version'] != 2 || r['categories'] is! List)) {
      throw const FormatException();
    }
    if (!legacy && (r['entries'] as List).any((e) => e['category'] is! int)) {
      throw const FormatException();
    }
    return Book(
      theme: legacy ? 0 : r['theme'] as int,
      categories: legacy
          ? defaults
          : [
              for (final c in r['categories'] as List)
                Category.read(c as DataRowMap),
            ],
      opening: r['opening'] as int,
      income: r['income'] as int,
      cost: r['cost'] as int,
      entries: [
        for (final e in r['entries'] as List)
          Entry.read(
            legacy ? {...e as DataRowMap, 'category': null} : e as DataRowMap,
          ),
      ],
      loans: [for (final e in r['loans'] as List) Loan.read(e as DataRowMap)],
    );
  }
}
