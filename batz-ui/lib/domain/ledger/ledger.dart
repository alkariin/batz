import '../calendar_date.dart';
import '../journal/journal_entry.dart';
import '../modules/module_records.dart';
import 'account.dart';
import 'balance.dart';
import 'category.dart';
import 'debt.dart';
import 'issues.dart';
import 'ledger_exception.dart';
import 'prior_year.dart';
import 'proposal.dart';
import 'redistribution.dart';
import 'rule.dart';
import 'share_classification.dart';
import 'statement.dart';
import 'transaction.dart';
import 'transfer_pairs.dart';

/// Everything the user has entered, as read from the derived tables at one
/// moment. Immutable; the rules below check an operation against it and
/// return the [Modification] to write to the journal.
class Ledger {
  /// [categories] that do not form a consistent tree are kept apart, as
  /// detached categories (see [CategoryForest.build]).
  /// [lines] are attached to their transaction, largest amount first; a
  /// line whose transaction is absent is left out.
  /// [deletedStatementIds] are the statements deleted from the journal: one
  /// imported again must bring its records back explicitly; so must an
  /// export that brings back lines of [deletedImportedTransactionIds].
  Ledger({
    Iterable<Account> accounts = const [],
    Iterable<Category> categories = const [],
    Iterable<LedgerTransaction> transactions = const [],
    Iterable<TransactionLine> lines = const [],
    Iterable<Statement> statements = const [],
    Iterable<String> deletedStatementIds = const [],
    Iterable<String> deletedImportedTransactionIds = const [],
    Iterable<MappingRule> rules = const [],
    Iterable<RedistributionRule> redistributions = const [],
    Iterable<ShareClassification> shareClassifications = const [],
    Iterable<DeclaredBalance> balances = const [],
    Iterable<Debt> debts = const [],
    Iterable<PriorYear> priorYears = const [],
    Iterable<PriorYearTotal> priorYearTotals = const [],
    ModuleRecords? modules,
  }) : this._(
         accounts,
         CategoryForest.build(categories),
         transactions,
         lines,
         statements,
         deletedStatementIds,
         deletedImportedTransactionIds,
         rules,
         redistributions,
         shareClassifications,
         balances,
         debts,
         priorYears,
         priorYearTotals,
         modules ?? ModuleRecords.empty,
       );

  Ledger._(
    Iterable<Account> accounts,
    this.forest,
    Iterable<LedgerTransaction> transactions,
    Iterable<TransactionLine> lines,
    Iterable<Statement> statements,
    Iterable<String> deletedStatementIds,
    Iterable<String> deletedImportedTransactionIds,
    Iterable<MappingRule> rules,
    Iterable<RedistributionRule> redistributions,
    Iterable<ShareClassification> shareClassifications,
    Iterable<DeclaredBalance> balances,
    Iterable<Debt> debts,
    Iterable<PriorYear> priorYears,
    Iterable<PriorYearTotal> priorYearTotals,
    this.modules,
  ) : accounts = {for (final a in accounts) a.id: a},
      trees = forest.trees,
      transactions = _attach(transactions, lines),
      statements = {for (final s in statements) s.id: s},
      deletedStatementIds = Set.unmodifiable(deletedStatementIds),
      deletedImportedTransactionIds = Set.unmodifiable(deletedImportedTransactionIds),
      rules = {for (final r in rules) r.id: r},
      redistributions = {for (final r in redistributions) r.id: r},
      shareClassifications = {for (final c in shareClassifications) (c.lineId, c.year): c},
      declaredBalances = {for (final b in balances) b.id: b},
      debts = {for (final d in debts) d.id: d},
      priorYears = {for (final y in priorYears) y.year: y},
      priorYearTotals = {for (final t in priorYearTotals) t.categoryId: t};

  static Map<String, LedgerTransaction> _attach(
    Iterable<LedgerTransaction> transactions,
    Iterable<TransactionLine> lines,
  ) {
    final byTransaction = <String, List<TransactionLine>>{};
    for (final line in lines) {
      (byTransaction[line.transactionId] ??= []).add(line);
    }
    return {
      for (final t in transactions) t.id: t.withLines([...t.lines, ...?byTransaction[t.id]]..sort(_largestFirst)),
    };
  }

  /// The main line of a split transaction comes first.
  static int _largestFirst(TransactionLine a, TransactionLine b) {
    final byAmount = b.amount.abs().compareTo(a.amount.abs());
    return byAmount != 0 ? byAmount : a.id.compareTo(b.id);
  }

  static final empty = Ledger();

  final Map<String, Account> accounts;

  /// The category tree of each year that has one.
  final Map<int, CategoryTree> trees;

  /// The trees and the detached categories, which belong to no tree.
  final CategoryForest forest;

  final Map<String, LedgerTransaction> transactions;

  final Map<String, Statement> statements;
  final Set<String> deletedStatementIds;

  /// The imported lines deleted with their statement.
  final Set<String> deletedImportedTransactionIds;

  /// The mapping rules of every year, by identifier.
  final Map<String, MappingRule> rules;

  /// The redistribution rules of every year, by identifier (see
  /// redistribution.dart for their operations).
  final Map<String, RedistributionRule> redistributions;

  /// The answers given for shares to classify, by line and year: their
  /// identifier is computed from both, one record per pair.
  final Map<(String, int), ShareClassification> shareClassifications;

  /// The balances declared on every account, by identifier (see
  /// balance.dart for their operations, views/balances.dart for what they
  /// give).
  final Map<String, DeclaredBalance> declaredBalances;

  /// The debts table, by identifier (see debt.dart for its operations).
  final Map<String, Debt> debts;

  /// The prior years, by year (see prior_year.dart for their operations).
  final Map<int, PriorYear> priorYears;

  /// The totals entered for the prior years, by category: they count while
  /// the year of their category is a prior year.
  final Map<String, PriorYearTotal> priorYearTotals;

  /// What the user entered in the modules (see `domain/modules/`).
  final ModuleRecords modules;

  /// Every category of every year, by identifier.
  late final Map<String, Category> categories = {for (final tree in trees.values) ...tree.byId};

  /// Active accounts, then archived ones, each in the order the user
  /// chose: the accounts placed by their position, then the others by type
  /// and name, the order they have until the user first moves one.
  List<Account> get sortedAccounts => [
    ...accounts.values.where((a) => !a.archived).toList()..sort(_accountOrder),
    ...accounts.values.where((a) => a.archived).toList()..sort(_accountOrder),
  ];

  static int _accountOrder(Account a, Account b) {
    final pa = a.position, pb = b.position;
    if (pa != pb) {
      if (pa == null) return 1;
      if (pb == null) return -1;
      return pa.compareTo(pb);
    }
    final byType = a.type.index.compareTo(b.type.index);
    if (byType != 0) return byType;
    final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return byName != 0 ? byName : a.id.compareTo(b.id);
  }

  /// Moves the account [id] one place up ([offset] -1) or down (+1) among
  /// the active accounts, or among the archived ones. Returns null if it is
  /// already first or last. Every account of the list gets its position, so
  /// that the order holds whatever comes next.
  Modification? reorderAccount(String id, int offset) {
    final account = accounts[id];
    if (account == null) throw const LedgerException(LedgerError.unknownAccount);
    final list = [
      for (final a in sortedAccounts)
        if (a.archived == account.archived) a,
    ];
    final from = list.indexWhere((a) => a.id == id);
    final to = from + offset;
    if (to < 0 || to >= list.length) return null;
    list.insert(to, list.removeAt(from));
    final changes = [
      for (final (index, a) in list.indexed)
        if (a.position != index) FieldChange(AccountFields.entity, a.id, AccountFields.position, index),
    ];
    return changes.isEmpty ? null : Modification(changes);
  }

  // ------------------------------------------------------------------ issues

  /// The inconsistencies a merge can leave, by year, then accounts: categories
  /// with the same name in one year, several detailed accounts, detached
  /// categories.
  late final List<LedgerIssue> issues = () {
    final result = <LedgerIssue>[];
    final years = {...trees.keys, ...forest.yearsWithDetached}.toList()..sort();
    for (final year in years) {
      final tree = trees[year];
      if (tree != null) {
        final byName = <String, List<Category>>{};
        for (final category in tree.ordered) {
          (byName[normalizeName(category.name)] ??= []).add(category);
        }
        for (final same in byName.values) {
          if (same.length > 1) result.add(DuplicateCategoryName(year, same));
        }
      }
      final heads = forest.detachedHeads(year);
      if (heads.isNotEmpty) result.add(DetachedCategories(year, heads));
    }
    return result;
  }();

  // ------------------------------------------------------------- prior years

  /// Whether [year] is known by its totals and its balance sheet rather
  /// than by its transactions.
  bool isPriorYear(int year) => priorYears.containsKey(year);

  /// Whether [transaction] moves the balances of its accounts: all do, but
  /// those typed by hand in a prior year. A line of a statement always does:
  /// the balances of the bank include it.
  bool movesBalances(LedgerTransaction transaction) => transaction.isImported || !isPriorYear(transaction.date.year);

  /// The day the first statement of [accountId] starts; null without one.
  CalendarDate? firstStatementStart(String accountId) => statementsOf(accountId).firstOrNull?.periodStart;

  /// Whether [account] accepts an expense or an income typed by hand on
  /// [date]. A debts account never does. A detailed one takes its
  /// transactions from its statements, except in a prior year, before the
  /// first of them.
  bool acceptsManualEntry(Account account, CalendarDate date) {
    if (account.type == AccountType.debts) return false;
    if (!account.isDetailed) return true;
    final first = firstStatementStart(account.id);
    return isPriorYear(date.year) && (first == null || date.isBefore(first));
  }

  // ---------------------------------------------------------------- accounts

  /// Creates the account [id]. Refused if the name is empty.
  Modification createAccount(String id, AccountDraft draft) {
    _checkAccount(id, draft);
    return Modification.set(AccountFields.entity, id, _accountFields(draft));
  }

  /// Modifies the account [id], under the same rules as [createAccount].
  Modification updateAccount(String id, AccountDraft draft) {
    if (!accounts.containsKey(id)) throw const LedgerException(LedgerError.unknownAccount);
    _checkAccount(id, draft);
    return Modification.set(AccountFields.entity, id, _accountFields(draft));
  }

  /// Removes the account [id]: deleted if no transaction and no
  /// declared balance use it, archived otherwise. An archived account
  /// stays in the wealth with its last balance.
  AccountRemoval removeAccount(String id) {
    final account = accounts[id];
    if (account == null) throw const LedgerException(LedgerError.unknownAccount);
    final used = transactionsUsingAccount(id);
    final balances = declaredBalances.values.where((b) => b.accountId == id).length;
    if (used == 0 && balances == 0) return AccountRemoval(Modification.delete(AccountFields.entity, id), 0);
    return AccountRemoval(
      Modification.set(AccountFields.entity, id, {AccountFields.archived: true}),
      used,
      balanceCount: balances,
    );
  }

  /// The number of transactions on [accountId] or with it as counterpart.
  int transactionsUsingAccount(String accountId) =>
      transactions.values.where((t) => t.accountId == accountId || t.counterpartAccountId == accountId).length;

  /// Several accounts can be detailed, each with its format.
  void _checkAccount(String id, AccountDraft draft) {
    if (draft.name.trim().isEmpty) throw const LedgerException(LedgerError.nameRequired);
  }

  // -------------------------------------------------------------- categories

  /// Years that have a tree, in increasing order.
  List<int> get yearsWithTree => trees.keys.toList()..sort();

  /// The year whose tree [year] copies: the closest earlier year that has
  /// one; for a year before every tree, the first tree, so that a payment
  /// made the year before for the first year finds the same names; null
  /// when there is no tree.
  int? sourceYearFor(int year) {
    int? earlier, later;
    for (final candidate in trees.keys) {
      if (candidate < year && (earlier == null || candidate > earlier)) earlier = candidate;
      if (candidate > year && (later == null || candidate < later)) later = candidate;
    }
    return earlier ?? later;
  }

  /// The tree of [year] if it exists, otherwise the tree it would get from
  /// [createTree]: the transaction form offers its categories, and the copy
  /// is written with the first transaction of the year.
  CategoryTree treeOrPreview(int year) {
    final existing = trees[year];
    if (existing != null) return existing;
    final fields = <String, Map<String, Object?>>{};
    for (final change in _treeChanges(year)) {
      if (change.entity != CategoryFields.entity) continue;
      (fields[change.recordId] ??= {})[change.field] = change.value;
    }
    return CategoryTree.of(year, [
      for (final entry in fields.entries)
        Category(
          id: entry.key,
          year: year,
          name: entry.value[CategoryFields.name]! as String,
          parentId: entry.value[CategoryFields.parentId] as String?,
          nature: _nature(entry.value[CategoryFields.nature]),
          position: entry.value[CategoryFields.position]! as int,
        ),
    ]);
  }

  /// The category of the tree of [year] that has the name of [categoryId], a
  /// category of the tree of [from] (either tree may be a preview): what an
  /// entry keeps when its date changes year. Null when there is none, or when
  /// it cannot hold transactions.
  String? sameCategoryIn(int year, String? categoryId, {required int from}) {
    final category = categories[categoryId] ?? treeOrPreview(from).byId[categoryId];
    if (category == null) return null;
    final tree = treeOrPreview(year);
    final match = year == from ? category : tree.named(category.name);
    return match != null && tree.canHoldTransactions(match.id) ? match.id : null;
  }

  /// Creates the tree of [year]: a copy of the tree of [sourceYearFor], of its mapping rules and of its
  /// redistribution rules, or, without any tree, the two empty groups « Revenus » and « Dépenses ». Copies
  /// get computed identifiers; a copied rule targets the copy of its category.
  Modification createTree(int year) {
    if (trees.containsKey(year)) throw const LedgerException(LedgerError.treeExists);
    return Modification(_treeChanges(year));
  }

  /// The changes that create the tree of [year], or none if it exists.
  List<FieldChange> treeChangesFor(int year) => trees.containsKey(year) ? const [] : _treeChanges(year);

  List<FieldChange> _treeChanges(int year) {
    final source = sourceYearFor(year);
    final changes = <FieldChange>[];
    void add(String id, Map<String, Object?> fields) {
      for (final field in fields.entries) {
        changes.add(FieldChange(CategoryFields.entity, id, field.key, field.value));
      }
    }

    if (source == null) {
      for (final (index, nature) in CategoryNature.values.indexed) {
        add(defaultGroupId(year, nature), {
          CategoryFields.year: year,
          CategoryFields.name: defaultGroupNames[nature],
          CategoryFields.parentId: null,
          CategoryFields.nature: nature.name,
          CategoryFields.position: index,
        });
      }
      return changes;
    }
    for (final category in trees[source]!.ordered) {
      add(copiedCategoryId(category.id, year), {
        CategoryFields.year: year,
        CategoryFields.name: category.name,
        CategoryFields.parentId: category.parentId == null ? null : copiedCategoryId(category.parentId!, year),
        CategoryFields.nature: category.isTopLevel ? category.nature!.name : null,
        CategoryFields.position: category.position,
      });
    }
    for (final rule in rulesOf(source)) {
      for (final field in {
        RuleFields.year: year,
        RuleFields.lines: encodeRuleLines(rule.lines),
        RuleFields.targetCategoryId: rule.targetCategoryId == null
            ? null
            : copiedCategoryId(rule.targetCategoryId!, year),
        RuleFields.targetAccountId: rule.targetAccountId,
      }.entries) {
        changes.add(FieldChange(RuleFields.entity, copiedRuleId(rule.id, year), field.key, field.value));
      }
    }
    // Redistribution rules follow the copy too, with their categories
    // transposed.
    for (final rule in redistributionsOf(year)) {
      for (final field in {
        RedistributionFields.year: rule.year,
        RedistributionFields.sourceCategoryId: rule.sourceId,
        RedistributionFields.targetCategoryId: rule.targetId,
        RedistributionFields.basisPoints: rule.basisPoints,
        RedistributionFields.amount: rule.amount,
      }.entries) {
        changes.add(FieldChange(RedistributionFields.entity, rule.id, field.key, field.value));
      }
    }
    return changes;
  }

  /// Adds the category [id] to the tree of [year], under [parentId], or as a
  /// top-level group of [nature] when [parentId] is null. Refused if the name
  /// is already used in the year or if the parent holds transactions.
  Modification addCategory(
    String id, {
    required int year,
    required String name,
    String? parentId,
    CategoryNature? nature,
  }) {
    final tree = trees[year];
    if (tree == null) throw const LedgerException(LedgerError.noTree);
    _checkName(tree, name, exceptId: null);
    if (parentId == null) {
      if (nature == null) throw const LedgerException(LedgerError.natureRequired);
    } else {
      _checkParent(tree, parentId);
    }
    final siblings = parentId == null ? tree.roots : tree.childrenOf(parentId);
    return Modification.set(CategoryFields.entity, id, {
      CategoryFields.year: year,
      CategoryFields.name: name.trim(),
      CategoryFields.parentId: parentId,
      CategoryFields.nature: parentId == null ? nature!.name : null,
      CategoryFields.position: _nextPosition(siblings),
    });
  }

  Modification renameCategory(String id, String name) {
    final category = _category(id);
    _checkName(trees[category.year]!, name, exceptId: id);
    return Modification.set(CategoryFields.entity, id, {CategoryFields.name: name.trim()});
  }

  /// Moves [id] under [parentId], or to the top level with [nature] when
  /// [parentId] is null. Refused if it would create a loop, or if the new
  /// parent holds transactions. The category goes last among its new
  /// siblings.
  ///
  /// A detached category is moved the same way, to the top level or under a
  /// category of its year's tree: this is how it is put back, with the
  /// categories below it.
  Modification moveCategory(String id, {String? parentId, CategoryNature? nature}) {
    final category = categories[id] ?? forest.detached[id]?.category;
    if (category == null) throw const LedgerException(LedgerError.unknownCategory);
    final tree = trees[category.year];
    if (parentId == null) {
      if (nature == null) throw const LedgerException(LedgerError.natureRequired);
    } else {
      if (tree == null) throw const LedgerException(LedgerError.unknownCategory);
      if (tree.byId.containsKey(id) && tree.subtreeOf(id).contains(parentId)) {
        throw const LedgerException(LedgerError.categoryLoop);
      }
      _checkParent(tree, parentId);
    }
    final siblings = (parentId == null ? tree?.roots ?? const <Category>[] : tree!.childrenOf(parentId)).where(
      (c) => c.id != id,
    );
    return Modification.set(CategoryFields.entity, id, {
      CategoryFields.parentId: parentId,
      CategoryFields.nature: parentId == null ? nature!.name : null,
      CategoryFields.position: _nextPosition(siblings),
    });
  }

  /// Moves [id] one place up ([offset] -1) or down (+1) among its siblings.
  /// Returns null if it is already first or last.
  Modification? reorderCategory(String id, int offset) {
    final category = _category(id);
    final tree = trees[category.year]!;
    final siblings = [...(category.parentId == null ? tree.roots : tree.childrenOf(category.parentId!))];
    final from = siblings.indexWhere((c) => c.id == id);
    final to = from + offset;
    if (to < 0 || to >= siblings.length) return null;
    siblings.insert(to, siblings.removeAt(from));
    // Positions are renumbered so that equal positions (after a merge) still
    // give a definite order.
    final changes = [
      for (final (index, sibling) in siblings.indexed)
        if (sibling.position != index) FieldChange(CategoryFields.entity, sibling.id, CategoryFields.position, index),
    ];
    return changes.isEmpty ? null : Modification(changes);
  }

  /// Deletes [id], with the mapping rules that classify in it and its total
  /// in a prior year: refused while it has children, or while transactions
  /// or redistribution rules use it, with their number.
  Modification removeCategory(String id) {
    final category = _category(id);
    if (trees[category.year]!.hasChildren(id)) throw const LedgerException(LedgerError.categoryHasChildren);
    final used = transactionsUsingCategory(id);
    if (used > 0) throw LedgerException(LedgerError.categoryInUse, count: used);
    final redistributing = redistributions.values.where((r) => r.sourceId == id || r.targetId == id).length;
    if (redistributing > 0) throw LedgerException(LedgerError.categoryUsedByRedistributions, count: redistributing);
    return Modification([
      FieldChange(CategoryFields.entity, id, deletedField, true),
      for (final rule in rules.values)
        if (rule.targetCategoryId == id) FieldChange(RuleFields.entity, rule.id, deletedField, true),
      if (priorYearTotals[id] case final total?) FieldChange(PriorYearTotalFields.entity, total.id, deletedField, true),
    ]);
  }

  /// The number of transactions classified in [categoryId].
  int transactionsUsingCategory(String categoryId) =>
      transactions.values.where((t) => t.lines.any((line) => line.categoryId == categoryId)).length;

  Category _category(String id) {
    final category = categories[id];
    if (category == null) throw const LedgerException(LedgerError.unknownCategory);
    return category;
  }

  void _checkName(CategoryTree tree, String name, {required String? exceptId}) {
    if (name.trim().isEmpty) throw const LedgerException(LedgerError.nameRequired);
    final existing = tree.named(name);
    if (existing != null && existing.id != exceptId) throw const LedgerException(LedgerError.categoryNameTaken);
  }

  void _checkParent(CategoryTree tree, String parentId) {
    if (!tree.byId.containsKey(parentId)) throw const LedgerException(LedgerError.unknownCategory);
    final used = transactionsUsingCategory(parentId);
    if (used > 0) throw LedgerException(LedgerError.parentHasTransactions, count: used);
    if (isPriorYear(tree.year) && priorYearTotals.containsKey(parentId)) {
      throw const LedgerException(LedgerError.parentHasPriorYearTotal);
    }
  }

  // ------------------------------------------------------------ transactions

  /// Transactions by payment date, most recent first, optionally only those
  /// of [accountId] (as account or counterpart) and of [year].
  List<LedgerTransaction> transactionList({String? accountId, int? year}) {
    final list = [
      for (final t in transactions.values)
        if ((accountId == null || t.accountId == accountId || t.counterpartAccountId == accountId) &&
            (year == null || t.date.year == year))
          t,
    ];
    return list..sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      return byDate != 0 ? byDate : b.id.compareTo(a.id);
    });
  }

  /// The transactions that answer [query], by payment date, most recent
  /// first (Transactions: search and filters).
  List<LedgerTransaction> search(TransactionQuery query) {
    final words = normalizeText(query.text).split(' ').where((w) => w.isNotEmpty).toList();
    final category = query.categoryName == null ? null : normalizeName(query.categoryName!);
    return [
      for (final t in transactionList(accountId: query.accountId, year: query.year))
        if ((query.month == null || t.date.month == query.month) &&
            (query.status == null || _hasStatus(t, query.status!)) &&
            (category == null || _inCategory(t, category)) &&
            (words.isEmpty || _matchesWords(t, words)))
          t,
    ];
  }

  bool _hasStatus(LedgerTransaction t, StatusFilter status) => switch (status) {
    StatusFilter.toValidate => !t.isValidated,
    StatusFilter.toComplete => validationStateOf(t) == ValidationState.toComplete,
    StatusFilter.proposed => validationStateOf(t) == ValidationState.proposed,
    StatusFilter.validated => t.isValidated,
  };

  /// [normalized] is a normalised category name, or the empty string for
  /// the unclassified lines (no category, transfers excluded). A split
  /// transaction is in each category of its lines.
  bool _inCategory(LedgerTransaction t, String normalized) {
    final categories = categoriesOf(t);
    if (normalized.isEmpty) return categories.isEmpty && kindOf(t) != TransactionKind.transfer;
    return categories.any((c) => normalizeName(c.name) == normalized);
  }

  bool _matchesWords(LedgerTransaction t, List<String> words) {
    final haystack = normalizeText(
      [
        t.description,
        t.note,
        t.rawText ?? '',
        for (final category in categoriesOf(t)) category.name,
        accounts[t.accountId]?.name ?? '',
        accounts[t.counterpartAccountId]?.name ?? '',
        amountSearchText(t.amount),
      ].join(' '),
    );
    return words.every(haystack.contains);
  }

  /// An amount as typed in a search: 1234.50, without sign or separators.
  static String amountSearchText(int cents) {
    final abs = cents.abs();
    return '${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  }

  /// The names of the categories that hold transactions, in any year, for
  /// the category filter: categories of the same name are the same between
  /// years.
  List<String> get categoryNamesForFilter {
    final byNormalized = <String, String>{};
    for (final tree in trees.values) {
      for (final c in tree.assignable) {
        byNormalized.putIfAbsent(normalizeName(c.name), () => c.name);
      }
    }
    return byNormalized.values.toList()..sort((a, b) => normalizeName(a).compareTo(normalizeName(b)));
  }

  /// Years that have transactions, in increasing order.
  List<int> get yearsWithTransactions => {for (final t in transactions.values) t.date.year}.toList()..sort();

  /// The type of [transaction], deduced from its counterpart, the nature of
  /// its category and its sign; null while it is not classified.
  TransactionKind? kindOf(LedgerTransaction transaction) {
    if (!transaction.isValidated) {
      final classification = proposalOf(transaction);
      if (classification?.isTransfer ?? false) return TransactionKind.transfer;
    } else if (transaction.isTransfer) {
      return TransactionKind.transfer;
    }
    final category = categoryOf(transaction);
    if (category == null) return null;
    return switch (trees[category.year]!.natureOf(category.id)) {
      CategoryNature.income => TransactionKind.income,
      CategoryNature.expense => transaction.amount > 0 ? TransactionKind.refund : TransactionKind.expense,
    };
  }

  /// The category of the main line of [transaction], if it is one of the
  /// tree of its payment year.
  ///
  /// For a line to validate, the category the rules propose. For a refund
  /// attached to an expense, while the link holds, the category of the
  /// expense, in the tree of the expense's year.
  Category? categoryOf(LedgerTransaction transaction) {
    if (transaction.isValidated && transaction.line != null) {
      if (refundedExpenseOf(transaction, transaction.line!) case final expense?) {
        return categories[expense.line.categoryId];
      }
    }
    final id = transaction.isValidated ? transaction.line?.categoryId : proposalOf(transaction)?.categoryId;
    final category = categories[id];
    return category != null && category.year == transaction.date.year ? category : null;
  }

  /// The categories of [transaction], each once, in the order of its lines:
  /// that of [categoryOf], or for a split transaction those of all its
  /// lines that are in the tree of its payment year.
  List<Category> categoriesOf(LedgerTransaction transaction) {
    if (!transaction.isValidated || !transaction.isSplit) return [?categoryOf(transaction)];
    final result = <Category>[];
    for (final line in transaction.lines) {
      final category = categories[line.categoryId];
      if (category != null && category.year == transaction.date.year && !result.contains(category)) {
        result.add(category);
      }
    }
    return result;
  }

  // ----------------------------------------------------------------- refunds

  /// Every line, by identifier, with its transaction.
  late final Map<String, LineOf> linesById = {
    for (final t in transactions.values)
      for (final line in t.lines) line.id: (line: line, transaction: t),
  };

  /// Whether [line] of [transaction] is a validated expense: money that left,
  /// in a category of expense of the tree of its payment year (what a refund
  /// can be attached to).
  bool isExpenseLine(LedgerTransaction transaction, TransactionLine line) {
    if (!transaction.isValidated || transaction.isTransfer || line.amount >= 0) return false;
    final tree = trees[transaction.date.year];
    final categoryId = line.categoryId;
    return tree != null &&
        categoryId != null &&
        tree.byId.containsKey(categoryId) &&
        tree.natureOf(categoryId) == CategoryNature.expense;
  }

  /// The expense line that [line] of [transaction] refunds, while the link
  /// holds: the refund is validated money that came in, not a transfer, and
  /// its link leads to a validated expense. Null otherwise: the line then
  /// counts with its own category and period. A link is followed one step
  /// only: a chain made by two devices leads to a refund, never an expense,
  /// and has no effect.
  LineOf? refundedExpenseOf(LedgerTransaction transaction, TransactionLine line) {
    final id = line.refundedLineId;
    if (id == null || !transaction.isValidated || transaction.isTransfer || line.amount <= 0) return null;
    final expense = linesById[id];
    if (expense == null || !isExpenseLine(expense.transaction, expense.line)) return null;
    return expense;
  }

  /// The refunds attached to each expense line whose link holds, by date.
  late final Map<String, List<LedgerTransaction>> refundsByExpenseLine = () {
    final result = <String, List<LedgerTransaction>>{};
    for (final t in transactions.values) {
      for (final line in t.lines) {
        if (refundedExpenseOf(t, line) case final expense?) (result[expense.line.id] ??= []).add(t);
      }
    }
    for (final list in result.values) {
      list.sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        return byDate != 0 ? byDate : a.id.compareTo(b.id);
      });
    }
    return result;
  }();

  /// The category a refund attached to an expense of category
  /// [expenseCategoryId] keeps as its own, in the tree of [year], its
  /// payment year: the category of the same name, else [current] when
  /// it can still hold it, else none.
  String? ownRefundCategory(int year, String? expenseCategoryId, String? current) {
    final tree = treeOrPreview(year);
    final expenseCategory = categories[expenseCategoryId];
    final named = expenseCategory == null ? null : tree.named(expenseCategory.name);
    if (named != null && tree.canHoldTransactions(named.id)) return named.id;
    return current != null && tree.canHoldTransactions(current) ? current : null;
  }

  /// Records a manual expense or income, [id] with its line [lineId]. It is
  /// validated at once. If the year of the payment has no tree yet, the tree
  /// is created by the same modification.
  Modification recordEntry(String id, String lineId, EntryDraft draft) =>
      recordEntries([(id: id, lineId: lineId, draft: draft)]);

  /// Records several manual expenses or incomes by one modification, each as
  /// [recordEntry] does: all of them, or none when one is refused. The tree
  /// of a year that has none is created once.
  Modification recordEntries(List<NewEntry> entries) {
    for (final entry in entries) {
      _checkManualAccount(entry.draft.accountId, entry.draft.date, transfer: false);
    }
    return Modification([
      for (final (:id, :lineId, :draft) in entries) ...[
        ..._entryChanges(id, lineId, draft),
        FieldChange(TransactionFields.entity, id, TransactionFields.status, TransactionStatus.validated.name),
        FieldChange(TransactionFields.entity, id, TransactionFields.counterpartAccountId, null),
      ],
      for (final year in {for (final entry in entries) entry.draft.date.year}) ...treeChangesFor(year),
    ]);
  }

  /// Modifies the manual expense or income [id].
  Modification updateEntry(String id, EntryDraft draft) {
    final existing = _manualTransaction(id);
    if (existing.isTransfer) throw const LedgerException(LedgerError.unknownTransaction);
    _checkManualAccount(
      draft.accountId,
      draft.date,
      transfer: false,
      allowArchived: draft.accountId == existing.accountId,
    );
    return Modification([
      ..._entryChanges(id, existing.line?.id ?? fallbackLineId(id), draft, existing: existing),
      ...treeChangesFor(draft.date.year),
    ]);
  }

  /// The identifier of the line of a transaction that has lost its line.
  static String fallbackLineId(String transactionId) => '$transactionId-line';

  /// The fields of the entry [id] and of its line [lineId], or of its
  /// [EntryDraft.lines] when it is split; the lines of [existing] left out
  /// are deleted.
  List<FieldChange> _entryChanges(String id, String lineId, EntryDraft draft, {LedgerTransaction? existing}) {
    if (draft.cents <= 0) throw const LedgerException(LedgerError.amountRequired);
    final tree = treeOrPreview(draft.date.year);
    final refunded = draft.refundedLineId;
    final amount = signedAmount(draft.cents, draft.direction);
    final transactionChanges = [
      for (final field in {
        TransactionFields.accountId: draft.accountId,
        TransactionFields.date: draft.date.encode(),
        TransactionFields.amount: amount,
        TransactionFields.description: draft.description.trim(),
        TransactionFields.note: draft.note.trim(),
      }.entries)
        FieldChange(TransactionFields.entity, id, field.key, field.value),
    ];
    if (draft.lines.isNotEmpty) {
      if (refunded != null) throw const LedgerException(LedgerError.splitRefund);
      return [...transactionChanges, ..._splitChanges(id, tree, draft.date, amount, draft.lines, existing: existing)];
    }
    final String? categoryId;
    final CalendarDate start, end;
    if (refunded == null) {
      categoryId = draft.categoryId;
      if (categoryId == null || !tree.canHoldTransactions(categoryId)) {
        throw const LedgerException(LedgerError.categoryNotAssignable);
      }
      start = draft.periodStart ?? draft.date;
      end = draft.periodEnd ?? (draft.periodStart == null ? draft.date : start);
      if (end.isBefore(start)) throw const LedgerException(LedgerError.periodInvalid);
    } else {
      // A refund attached to an expense: its own category and its date
      // serve only if the link breaks.
      if (draft.direction != Direction.inflow) throw const LedgerException(LedgerError.refundNotInflow);
      final expense = linesById[refunded];
      if (expense == null || expense.transaction.id == id || !isExpenseLine(expense.transaction, expense.line)) {
        throw const LedgerException(LedgerError.refundTargetNotExpense);
      }
      categoryId = ownRefundCategory(draft.date.year, expense.line.categoryId, draft.categoryId);
      start = end = draft.date;
    }
    return [
      ...transactionChanges,
      for (final field in {
        LineFields.transactionId: id,
        LineFields.categoryId: categoryId,
        LineFields.amount: amount,
        LineFields.periodStart: start.encode(),
        LineFields.periodEnd: end.encode(),
        if (refunded != null || existing?.line?.refundedLineId != null) LineFields.refundedLineId: refunded,
      }.entries)
        FieldChange(LineFields.entity, lineId, field.key, field.value),
      // A split transaction brought back to one line.
      ..._otherLinesDeleted(existing, lineId),
    ];
  }

  /// The lines of the transaction [id], of signed [amount], split as
  /// [lines]: each in a category of [tree] that can hold transactions, for
  /// an amount above zero, over a valid period (the payment [date] when it
  /// has none); together, the amount. The lines of [existing] left out are
  /// deleted; a line new to the transaction is brought back if it was
  /// deleted. No line keeps a link to an expense: a refund attached to one
  /// is not split.
  List<FieldChange> _splitChanges(
    String id,
    CategoryTree tree,
    CalendarDate date,
    int amount,
    List<LineDraft> lines, {
    required LedgerTransaction? existing,
  }) {
    if ({for (final line in lines) line.id}.length != lines.length) {
      throw ArgumentError('Two lines of the split have the same identifier');
    }
    final current = {for (final line in existing?.lines ?? const <TransactionLine>[]) line.id: line};
    final changes = <FieldChange>[];
    var total = 0;
    for (final line in lines) {
      if (line.cents <= 0) throw const LedgerException(LedgerError.splitLineAmountInvalid);
      if (!tree.canHoldTransactions(line.categoryId)) throw const LedgerException(LedgerError.categoryNotAssignable);
      final start = line.periodStart ?? date;
      final end = line.periodEnd ?? (line.periodStart == null ? date : start);
      if (end.isBefore(start)) throw const LedgerException(LedgerError.periodInvalid);
      total += line.cents;
      final previous = current[line.id];
      for (final field in {
        LineFields.transactionId: id,
        LineFields.categoryId: line.categoryId,
        LineFields.amount: amount < 0 ? -line.cents : line.cents,
        LineFields.periodStart: start.encode(),
        LineFields.periodEnd: end.encode(),
        if (previous == null) deletedField: false,
        if (previous == null || previous.refundedLineId != null) LineFields.refundedLineId: null,
      }.entries) {
        changes.add(FieldChange(LineFields.entity, line.id, field.key, field.value));
      }
    }
    if (total != amount.abs()) throw const LedgerException(LedgerError.splitSumMismatch);
    final kept = {for (final line in lines) line.id};
    return [
      ...changes,
      for (final line in current.values)
        if (!kept.contains(line.id)) FieldChange(LineFields.entity, line.id, deletedField, true),
    ];
  }

  /// Deletes the lines of [transaction] other than [lineId].
  static List<FieldChange> _otherLinesDeleted(LedgerTransaction? transaction, String lineId) => [
    for (final line in transaction?.lines ?? const <TransactionLine>[])
      if (line.id != lineId) FieldChange(LineFields.entity, line.id, deletedField, true),
  ];

  /// Records a transfer: one transaction on the account the money leaves,
  /// with the receiving account as counterpart, and no category. Like any
  /// first transaction of a year without a tree, it creates that tree in the
  /// same modification.
  Modification recordTransfer(String id, TransferDraft draft) {
    return Modification([
      ..._transferChanges(id, draft, previous: null),
      FieldChange(TransactionFields.entity, id, TransactionFields.status, TransactionStatus.validated.name),
      ...treeChangesFor(draft.date.year),
    ]);
  }

  Modification updateTransfer(String id, TransferDraft draft) {
    final existing = _manualTransaction(id);
    if (!existing.isTransfer) throw const LedgerException(LedgerError.unknownTransaction);
    return Modification([..._transferChanges(id, draft, previous: existing), ...treeChangesFor(draft.date.year)]);
  }

  List<FieldChange> _transferChanges(String id, TransferDraft draft, {required LedgerTransaction? previous}) {
    if (draft.cents <= 0) throw const LedgerException(LedgerError.amountRequired);
    if (draft.fromAccountId == draft.toAccountId) throw const LedgerException(LedgerError.sameAccount);
    _checkManualAccount(
      draft.fromAccountId,
      draft.date,
      transfer: true,
      allowArchived: draft.fromAccountId == previous?.accountId,
    );
    _checkManualAccount(
      draft.toAccountId,
      draft.date,
      transfer: true,
      allowArchived: draft.toAccountId == previous?.counterpartAccountId,
    );
    return [
      for (final field in {
        TransactionFields.accountId: draft.fromAccountId,
        TransactionFields.counterpartAccountId: draft.toAccountId,
        TransactionFields.date: draft.date.encode(),
        TransactionFields.amount: -draft.cents,
        TransactionFields.description: draft.description.trim(),
        TransactionFields.note: draft.note.trim(),
      }.entries)
        FieldChange(TransactionFields.entity, id, field.key, field.value),
      // A transfer has no category: a line left by an earlier version of the
      // transaction is deleted.
      for (final line in previous?.lines ?? const <TransactionLine>[])
        FieldChange(LineFields.entity, line.id, deletedField, true),
    ];
  }

  /// Deletes the manual transaction [id] and its lines.
  Modification deleteTransaction(String id) {
    final transaction = _manualTransaction(id);
    return Modification([
      FieldChange(TransactionFields.entity, id, deletedField, true),
      for (final line in transaction.lines) FieldChange(LineFields.entity, line.id, deletedField, true),
    ]);
  }

  /// Whether the user may modify or delete [transaction]: not a line of a
  /// statement, nor on a detailed account, whose transactions come only from
  /// statements (4.3), except what was typed there in a prior year.
  bool isManual(LedgerTransaction transaction) =>
      !transaction.isImported &&
      (!(accounts[transaction.accountId]?.isDetailed ?? false) || isPriorYear(transaction.date.year));

  /// The transaction [id], when [isManual].
  LedgerTransaction _manualTransaction(String id) {
    final transaction = transactions[id];
    if (transaction == null) throw const LedgerException(LedgerError.unknownTransaction);
    if (isManual(transaction)) return transaction;
    if (accounts[transaction.accountId]?.isDetailed ?? false) {
      throw const LedgerException(LedgerError.detailedAccountManual);
    }
    // Its amount, date, account and text come from the bank, even if import
    // was disabled on the account since.
    throw const LedgerException(LedgerError.importedTransaction);
  }

  /// Manual entries are refused on the detailed account (its transactions
  /// come only from statements, but for the expenses and incomes of a prior
  /// year: [acceptsManualEntry]) and, for expenses and incomes, on a debts
  /// account (changed only through the debts table). See docs/decisions.md.
  void _checkManualAccount(String accountId, CalendarDate date, {required bool transfer, bool allowArchived = false}) {
    final account = accounts[accountId];
    if (account == null) throw const LedgerException(LedgerError.unknownAccount);
    if (account.archived && !allowArchived) throw const LedgerException(LedgerError.archivedAccount);
    if (account.isDetailed && (transfer || !acceptsManualEntry(account, date))) {
      throw const LedgerException(LedgerError.detailedAccountManual);
    }
    if (!transfer && account.type == AccountType.debts) throw const LedgerException(LedgerError.debtsAccountManual);
  }

  // -------------------------------------------------------------- statements

  /// The statements of [accountId], by period.
  List<Statement> statementsOf(String accountId) => [
    for (final s in statements.values)
      if (s.accountId == accountId) s,
  ]..sort(_byPeriod);

  static int _byPeriod(Statement a, Statement b) {
    final byEnd = a.periodEnd.compareTo(b.periodEnd);
    return byEnd != 0 ? byEnd : a.id.compareTo(b.id);
  }

  /// The latest statement of [accountId], the only one that can be deleted.
  Statement? lastStatementOf(String accountId) {
    final list = statementsOf(accountId);
    return list.isEmpty ? null : list.last;
  }

  /// The lines of the statement [id], in their order.
  List<LedgerTransaction> linesOf(String id) => [
    for (final t in transactions.values)
      if (t.statementId == id) t,
  ]..sort((a, b) => (a.statementRank ?? 0).compareTo(b.statementRank ?? 0));

  /// Imports [extracted], read by the server from the file of [fingerprint],
  /// into the detailed account [accountId]: the statement and all its lines,
  /// to validate, in one modification, with the copy of the category tree of
  /// each year a line opens. Identifiers are computed from the account, the
  /// fingerprint and the rank of each line: two devices importing the same
  /// file write the same records.
  ///
  /// Refused as a whole, nothing written, with a [StatementRefusedException]:
  /// the account is not detailed or reads another format; the statement was
  /// already imported; its IBAN differs from the account's earlier
  /// statements; it does not follow the latest one (the day after it and its
  /// closing balance are expected); its lines do not add up to the difference
  /// of its balances; it is too large for one modification.
  ///
  /// An export without balances (Neon) is imported by [_importExport]: the
  /// user typed [closingBalance], and [today] ends its period.
  StatementImport importStatement(
    String accountId,
    ExtractedStatement extracted, {
    required String fingerprint,
    int? closingBalance,
    CalendarDate? today,
  }) {
    final account = _checkImport(accountId, extracted, fingerprint);
    if (!account.importFormat!.printsBalances) {
      if (closingBalance == null || today == null) {
        throw const StatementRefusedException(LedgerError.statementBalanceRequired);
      }
      return _importExport(accountId, extracted, fingerprint, closingBalance, today);
    }
    final id = statementId(accountId, fingerprint);
    final last = lastStatementOf(accountId);
    final opening = extracted.openingBalance, closing = extracted.closingBalance;
    if (opening == null || closing == null) throw const StatementRefusedException(LedgerError.statementSumMismatch);
    if (last != null) {
      final expectedStart = last.periodEnd.addDays(1);
      if (extracted.periodStart != expectedStart || opening != last.closingBalance) {
        throw StatementRefusedException(
          LedgerError.statementNotContiguous,
          expectedStart: expectedStart,
          foundStart: extracted.periodStart,
          expectedOpening: last.closingBalance,
          foundOpening: opening,
        );
      }
    }
    final sum = extracted.lines.fold(0, (total, line) => total + line.amount);
    if (sum != closing - opening) {
      throw const StatementRefusedException(LedgerError.statementSumMismatch);
    }
    // Imported again after a deletion: its records come back, reset.
    final again = deletedStatementIds.contains(id);
    return _statementImport(
      accountId,
      id,
      extracted,
      fingerprint,
      periodStart: extracted.periodStart,
      periodEnd: extracted.periodEnd,
      opening: opening,
      closing: closing,
      lines: [for (final (rank, line) in extracted.lines.indexed) (importedTransactionId(id, rank), line)],
      again: again,
      first: last == null,
    );
  }

  /// The checks of every import: a detailed account of the file's format,
  /// a file not imported yet, the IBAN of the account's statements.
  Account _checkImport(String accountId, ExtractedStatement extracted, String fingerprint) {
    final account = accounts[accountId];
    if (account == null) throw const LedgerException(LedgerError.unknownAccount);
    if (!account.isDetailed) throw const StatementRefusedException(LedgerError.accountNotDetailed);
    if (account.importFormat!.name != extracted.format) {
      throw const StatementRefusedException(LedgerError.statementOtherFormat);
    }
    if (statements.containsKey(statementId(accountId, fingerprint))) {
      throw const StatementRefusedException(LedgerError.statementAlreadyImported);
    }
    final last = lastStatementOf(accountId);
    if (last != null && last.iban != extracted.iban) {
      throw StatementRefusedException(
        LedgerError.statementOtherAccount,
        expectedIban: last.iban,
        foundIban: extracted.iban,
      );
    }
    return account;
  }

  /// What the export [extracted] would bring to [accountId], before the user
  /// types its balance. Refused, besides the checks of every import, when
  /// it brings no new line, when a new line is dated before the account's
  /// first import (the balances before it are unknown), or when the
  /// account's latest import is of [today] (the next one starts tomorrow:
  /// delete that one to replace it).
  ImportPreview previewImport(
    String accountId,
    ExtractedStatement extracted, {
    required String fingerprint,
    required CalendarDate today,
  }) {
    _checkImport(accountId, extracted, fingerprint);
    final lines = _newExportLines(accountId, extracted, today);
    final last = lastStatementOf(accountId);
    return ImportPreview(newLines: lines.length, first: last == null, previousClosing: last?.closingBalance);
  }

  /// The lines of [extracted] that no import of [accountId] holds, with
  /// their identifiers: an identical line counts once per occurrence in the
  /// file, so that two identical payments of a day stay two.
  List<(String, ExtractedLine)> _newExportLines(String accountId, ExtractedStatement extracted, CalendarDate today) {
    final occurrences = <String, int>{};
    final lines = <(String, ExtractedLine)>[];
    for (final line in extracted.lines) {
      final key = '${line.date.encode()}/${line.amount}/${line.rawText}';
      final occurrence = occurrences[key] = (occurrences[key] ?? -1) + 1;
      final id = exportedTransactionId(accountId, line.date, line.amount, line.rawText, occurrence);
      if (!transactions.containsKey(id)) lines.add((id, line));
    }
    if (lines.isEmpty) throw const StatementRefusedException(LedgerError.statementNoNewLines);
    final first = statementsOf(accountId).firstOrNull;
    if (first != null) {
      final earliest = lines.map((l) => l.$2.date).reduce((a, b) => a.isBefore(b) ? a : b);
      if (earliest.isBefore(first.periodStart)) {
        throw StatementRefusedException(
          LedgerError.statementLinesBeforeFirst,
          expectedStart: first.periodStart,
          foundStart: earliest,
        );
      }
    }
    final last = lastStatementOf(accountId);
    if (last != null && !last.periodEnd.isBefore(today)) {
      throw const StatementRefusedException(LedgerError.statementImportedToday);
    }
    return lines;
  }

  /// Imports the new lines of an export without balances: the balance of
  /// the previous import plus the new lines must give [closingBalance], the
  /// balance the user typed; the first import takes it as given, its
  /// opening balance being [closingBalance] less the lines. Its period runs
  /// from the day after the previous import (from its earliest line for the
  /// first one) to [today].
  StatementImport _importExport(
    String accountId,
    ExtractedStatement extracted,
    String fingerprint,
    int closingBalance,
    CalendarDate today,
  ) {
    final lines = _newExportLines(accountId, extracted, today);
    final last = lastStatementOf(accountId);
    final sum = lines.fold(0, (total, line) => total + line.$2.amount);
    if (last != null && last.closingBalance + sum != closingBalance) {
      throw StatementRefusedException(
        LedgerError.statementBalanceMismatch,
        expectedBalance: last.closingBalance + sum,
        foundBalance: closingBalance,
        count: lines.length,
      );
    }
    final start = last?.periodEnd.addDays(1) ?? lines.map((l) => l.$2.date).reduce((a, b) => a.isBefore(b) ? a : b);
    final id = statementId(accountId, fingerprint);
    return _statementImport(
      accountId,
      id,
      extracted,
      fingerprint,
      periodStart: start,
      periodEnd: today.isBefore(start) ? start : today,
      opening: last?.closingBalance ?? closingBalance - sum,
      closing: closingBalance,
      lines: lines,
      again: deletedStatementIds.contains(id),
      first: last == null,
    );
  }

  /// The statement [id] and its [lines], each with its identifier, to
  /// validate; brought back and reset if they were deleted.
  StatementImport _statementImport(
    String accountId,
    String id,
    ExtractedStatement extracted,
    String fingerprint, {
    required CalendarDate periodStart,
    required CalendarDate periodEnd,
    required int opening,
    required int closing,
    required List<(String, ExtractedLine)> lines,
    required bool again,
    required bool first,
  }) {
    final changes = <FieldChange>[
      for (final field in {
        StatementFields.accountId: accountId,
        StatementFields.format: extracted.format,
        StatementFields.iban: extracted.iban,
        StatementFields.periodStart: periodStart.encode(),
        StatementFields.periodEnd: periodEnd.encode(),
        StatementFields.openingBalance: opening,
        StatementFields.closingBalance: closing,
        StatementFields.fingerprint: fingerprint,
        if (again) deletedField: false,
      }.entries)
        FieldChange(StatementFields.entity, id, field.key, field.value),
    ];
    for (final (rank, (transactionId, line)) in lines.indexed) {
      final reset = again || deletedImportedTransactionIds.contains(transactionId);
      for (final field in {
        TransactionFields.accountId: accountId,
        TransactionFields.date: line.date.encode(),
        TransactionFields.amount: line.amount,
        TransactionFields.rawText: line.rawText,
        TransactionFields.description: line.label,
        TransactionFields.status: TransactionStatus.toValidate.name,
        TransactionFields.statementId: id,
        TransactionFields.statementRank: rank,
        if (reset) ...{deletedField: false, TransactionFields.counterpartAccountId: null, TransactionFields.note: ''},
      }.entries) {
        changes.add(FieldChange(TransactionFields.entity, transactionId, field.key, field.value));
      }
    }
    for (final year in {for (final (_, line) in lines) line.date.year}.toList()..sort()) {
      changes.addAll(treeChangesFor(year));
    }
    if (changes.length > maxModificationChanges) throw const StatementRefusedException(LedgerError.statementTooLarge);
    return StatementImport(modification: Modification(changes), statementId: id, first: first);
  }

  /// Deletes the statement [id] and all its lines: only the latest statement
  /// of its account, so that the others stay contiguous. It can then be
  /// imported again.
  Modification deleteLastStatement(String id) {
    final statement = statements[id];
    if (statement == null) throw const LedgerException(LedgerError.unknownStatement);
    if (lastStatementOf(statement.accountId)?.id != id) throw const LedgerException(LedgerError.statementNotLast);
    return Modification([
      FieldChange(StatementFields.entity, id, deletedField, true),
      for (final t in linesOf(id)) ...[
        FieldChange(TransactionFields.entity, t.id, deletedField, true),
        for (final line in t.lines) FieldChange(LineFields.entity, line.id, deletedField, true),
      ],
    ]);
  }

  /// Changes the description and the note of the imported line [id]: its
  /// amount, date, account and text stay those of the bank (4.3).
  Modification updateImportedDetails(String id, {required String description, required String note}) {
    final transaction = transactions[id];
    if (transaction == null || !transaction.isImported) throw const LedgerException(LedgerError.unknownTransaction);
    return Modification.set(TransactionFields.entity, id, {
      TransactionFields.description: description.trim(),
      TransactionFields.note: note.trim(),
    });
  }

  // ------------------------------------------------------------------- rules

  /// The mapping rules of [year], by their lines.
  List<MappingRule> rulesOf(int year) =>
      [
        for (final r in rules.values)
          if (r.year == year) r,
      ]..sort((a, b) {
        final byLines = normalizeText(a.lines.join(' ')).compareTo(normalizeText(b.lines.join(' ')));
        return byLines != 0 ? byLines : a.id.compareTo(b.id);
      });

  /// The mapping rules of [year] that classify in [categoryId], by their
  /// lines.
  List<MappingRule> rulesOfCategory(int year, String categoryId) => [
    for (final r in rulesOf(year))
      if (r.targetCategoryId == categoryId) r,
  ];

  /// What [rule] classifies a payment of [payment] as, for the payment
  /// date, or null when its target can no longer be used: a category that
  /// is deleted, detached, a group or not of its year's tree; an account
  /// that is gone or archived.
  Classification? ruleClassification(MappingRule rule, CalendarDate payment) {
    if (rule.targetAccountId case final accountId?) {
      final account = accounts[accountId];
      if (account == null || account.archived) return null;
      return Classification.transfer(accountId);
    }
    final categoryId = rule.targetCategoryId;
    final tree = trees[rule.year];
    if (categoryId == null || tree == null || !tree.canHoldTransactions(categoryId)) return null;
    return Classification.category(categoryId, periodStart: payment, periodEnd: payment);
  }

  /// Rules whose target can no longer be used: they propose nothing and are
  /// listed in the tasks.
  late final List<MappingRule> unusableRules = [
    for (final year in {for (final r in rules.values) r.year}.toList()..sort())
      for (final rule in rulesOf(year))
        if (ruleClassification(rule, CalendarDate(rule.year, 6, 15)) == null) rule,
  ];

  /// What the rules say of each line to validate, recomputed at each load
  /// from its raw text and the rules of its payment year. A rule that sends
  /// a line to its own account proposes nothing for it.
  late final Map<String, RuleOutcome> _ruleOutcomes = () {
    final byYear = <int, List<MappingRule>>{};
    for (final rule in rules.values) {
      (byYear[rule.year] ??= []).add(rule);
    }
    return {
      for (final t in transactions.values)
        if (!t.isValidated)
          t.id: outcomeOf(
            t.rawText ?? '',
            byYear[t.date.year] ?? const [],
            (r) => r.targetAccountId == t.accountId ? null : ruleClassification(r, t.date),
          ),
    };
  }();

  /// The two lines of each transfer between detailed accounts, each to the
  /// other (see transfer_pairs.dart).
  late final Map<String, String> transferPairs = pairTransfers(this, _ruleOutcomes);

  /// What is proposed for each line to validate: what its rules say, unless
  /// it is the other side of a transfer between detailed accounts.
  late final Map<String, RuleOutcome> proposals = {
    for (final MapEntry(key: id, value: outcome) in _ruleOutcomes.entries) id: _pairedOutcome(id) ?? outcome,
  };

  RuleOutcome? _pairedOutcome(String id) {
    final other = transactions[transferPairs[id]];
    if (other == null) return null;
    final transfer = Classification.transfer(other.accountId);
    if (_ruleOutcomes[id] case Proposed(:final classification) when classification == transfer) return null;
    return PairedTransfer(other.id, transfer);
  }

  /// The line of the other account paired with [transaction], when it is
  /// one side of a transfer between detailed accounts.
  LedgerTransaction? pairedLineOf(LedgerTransaction transaction) => transactions[transferPairs[transaction.id]];

  /// The validated transfers between two detailed accounts whose line on
  /// the other account is not found, by date: the other statement is not
  /// imported yet, or the two lines differ (amount, more than
  /// [pairWindowDays] days apart, classified otherwise).
  late final List<LedgerTransaction> unpairedTransfers = [
    for (final t in transactions.values)
      if (t.isValidated &&
          t.isImported &&
          t.isTransfer &&
          t.counterpartAccountId != t.accountId &&
          (accounts[t.accountId]?.isDetailed ?? false) &&
          (accounts[t.counterpartAccountId]?.isDetailed ?? false) &&
          !transferPairs.containsKey(t.id))
        t,
  ]..sort((a, b) => a.date.compareTo(b.date) != 0 ? a.date.compareTo(b.date) : a.id.compareTo(b.id));

  /// The classification proposed for [transaction], if any.
  Classification? proposalOf(LedgerTransaction transaction) => switch (proposals[transaction.id]) {
    Proposed(:final classification) || PairedTransfer(:final classification) => classification,
    _ => null,
  };

  /// Where [transaction] stands in the validation.
  ValidationState validationStateOf(LedgerTransaction transaction) {
    if (transaction.isValidated) return ValidationState.validated;
    return proposalOf(transaction) != null ? ValidationState.proposed : ValidationState.toComplete;
  }

  /// The lines to validate, by date then rank.
  List<LedgerTransaction> get linesToValidate => [
    for (final t in transactions.values)
      if (!t.isValidated) t,
  ]..sort(_byDateAndRank);

  static int _byDateAndRank(LedgerTransaction a, LedgerTransaction b) {
    final byDate = a.date.compareTo(b.date);
    if (byDate != 0) return byDate;
    final byStatement = (a.statementId ?? '').compareTo(b.statementId ?? '');
    if (byStatement != 0) return byStatement;
    return (a.statementRank ?? 0).compareTo(b.statementRank ?? 0);
  }

  /// Creates the rule [id] of [RuleDraft.year]. Refused without a tree for
  /// the year, without a line, with an invalid regular expression, or
  /// without a usable target.
  Modification createRule(String id, RuleDraft draft) => Modification.set(RuleFields.entity, id, _ruleFields(draft));

  /// Modifies the rule [id]: only the rule is written, the lines to validate
  /// follow at the next load and validated lines never change.
  Modification updateRule(String id, RuleDraft draft) {
    final rule = rules[id];
    if (rule == null) throw const LedgerException(LedgerError.unknownRule);
    if (draft.year != rule.year) throw const LedgerException(LedgerError.unknownRule);
    return Modification.set(RuleFields.entity, id, _ruleFields(draft, existing: rule));
  }

  Modification deleteRule(String id) {
    if (!rules.containsKey(id)) throw const LedgerException(LedgerError.unknownRule);
    return Modification.delete(RuleFields.entity, id);
  }

  Map<String, Object?> _ruleFields(RuleDraft draft, {MappingRule? existing}) {
    final tree = trees[draft.year];
    if (tree == null) throw const LedgerException(LedgerError.noTree);
    final lines = [
      for (final line in draft.lines)
        if (line.trim().isNotEmpty) line.trim(),
    ];
    if (lines.isEmpty) throw const LedgerException(LedgerError.ruleKeywordsRequired);
    for (final line in lines) {
      if (!isValidRuleLine(line)) throw const LedgerException(LedgerError.ruleKeywordInvalid);
    }
    final category = draft.targetCategoryId, accountId = draft.targetAccountId;
    if ((category == null) == (accountId == null)) throw const LedgerException(LedgerError.ruleTargetRequired);
    if (category != null && !tree.canHoldTransactions(category)) {
      throw const LedgerException(LedgerError.categoryNotAssignable);
    }
    if (accountId != null) {
      final account = accounts[accountId];
      final unchanged = accountId == existing?.targetAccountId;
      if (account == null) throw const LedgerException(LedgerError.unknownAccount);
      if (account.archived && !unchanged) throw const LedgerException(LedgerError.archivedAccount);
    }
    return {
      RuleFields.year: draft.year,
      RuleFields.lines: encodeRuleLines(lines),
      // A rule written before lines existed leaves its keywords behind.
      if (existing != null) RuleFields.keywords: null,
      RuleFields.targetCategoryId: category,
      RuleFields.targetAccountId: accountId,
    };
  }

  /// How many lines to validate of [RuleDraft.year] the rule would classify
  /// once created (or once [replacing] is modified so): those it would
  /// propose, alone or with rules of the same result.
  int linesClassifiedBy(RuleDraft draft, {String? replacing}) {
    final lines = [
      for (final line in draft.lines)
        if (isValidRuleLine(line)) line.trim(),
    ];
    if (lines.isEmpty) return 0;
    final candidate = MappingRule(
      id: replacing ?? '~draft',
      year: draft.year,
      lines: lines,
      targetCategoryId: draft.targetCategoryId,
      targetAccountId: draft.targetAccountId,
    );
    final others = [
      for (final r in rulesOf(draft.year))
        if (r.id != replacing) r,
      candidate,
    ];
    var count = 0;
    for (final t in transactions.values) {
      if (t.isValidated || t.date.year != draft.year) continue;
      final text = normalizeText(t.rawText ?? '');
      if (!candidate.matches(text)) continue;
      final outcome = outcomeOf(t.rawText ?? '', others, (r) => ruleClassification(r, t.date));
      if (outcome is Proposed && outcome.rule.result == candidate.result) count++;
    }
    return count;
  }

  // -------------------------------------------------------------- validation

  /// Classifies the imported line [id]: writes its category and period, or
  /// its counterpart account, and validates it. Correcting a proposal is
  /// classifying it; a validated line stays modifiable the same way.
  Modification classify(String id, Classification classification) {
    final transaction = transactions[id];
    if (transaction == null || !transaction.isImported) throw const LedgerException(LedgerError.unknownTransaction);
    return Modification(_classificationChanges(transaction, classification));
  }

  /// Classifies the imported line [id] and sets its description and note,
  /// in one modification: what the validation screen writes.
  Modification validateLine(
    String id,
    Classification classification, {
    required String description,
    required String note,
  }) {
    final transaction = transactions[id];
    if (transaction == null || !transaction.isImported) throw const LedgerException(LedgerError.unknownTransaction);
    return Modification([
      ..._classificationChanges(transaction, classification),
      FieldChange(TransactionFields.entity, id, TransactionFields.description, description.trim()),
      FieldChange(TransactionFields.entity, id, TransactionFields.note, note.trim()),
    ]);
  }

  /// The lines to validate whose rules compete.
  int get conflictingLines => proposals.values.whereType<Conflict>().length;

  /// Confirms the proposals of the lines [ids] that have one (the others are
  /// left out): one modification, unless the lines are too many for one, in
  /// which case each modification holds whole lines.
  List<Modification> confirmProposals(Iterable<String> ids) {
    final groups = <List<FieldChange>>[];
    // A line validated with the other side of its transfer is not validated
    // twice.
    final done = <String>{};
    for (final id in ids) {
      final transaction = transactions[id];
      final classification = transaction == null ? null : proposalOf(transaction);
      if (transaction == null || transaction.isValidated || classification == null || done.contains(id)) continue;
      final group = _classificationChanges(transaction, classification);
      done.addAll({
        for (final change in group)
          if (change.entity == TransactionFields.entity) change.recordId,
      });
      groups.add(group);
    }
    final modifications = <Modification>[];
    var current = <FieldChange>[];
    for (final group in groups) {
      if (current.length + group.length > maxModificationChanges) {
        modifications.add(Modification(current));
        current = [];
      }
      current.addAll(group);
    }
    if (current.isNotEmpty) modifications.add(Modification(current));
    return modifications;
  }

  List<FieldChange> _classificationChanges(LedgerTransaction t, Classification c) {
    final changes = [
      FieldChange(TransactionFields.entity, t.id, TransactionFields.status, TransactionStatus.validated.name),
    ];
    if (c.counterpartAccountId case final accountId?) {
      final account = accounts[accountId];
      if (account == null) throw const LedgerException(LedgerError.unknownAccount);
      if (accountId == t.accountId) throw const LedgerException(LedgerError.sameAccount);
      if (account.archived && accountId != t.counterpartAccountId) {
        throw const LedgerException(LedgerError.archivedAccount);
      }
      // A transfer to another detailed account validates with it the line
      // of that account that is its other side, if it is to validate.
      final partner = account.isDetailed ? _transferPartner(t, accountId) : null;
      return [
        ...changes,
        ..._transferSide(t, accountId),
        if (partner != null) ...[
          FieldChange(TransactionFields.entity, partner.id, TransactionFields.status, TransactionStatus.validated.name),
          ..._transferSide(partner, t.accountId),
        ],
      ];
    }
    final tree = trees[t.date.year];
    if (c.isSplit) {
      if (tree == null) throw const LedgerException(LedgerError.categoryNotAssignable);
      return [
        ...changes,
        if (t.counterpartAccountId != null)
          FieldChange(TransactionFields.entity, t.id, TransactionFields.counterpartAccountId, null),
        ..._splitChanges(t.id, tree, t.date, t.amount, c.lines, existing: t),
      ];
    }
    final categoryId = c.categoryId!;
    if (tree == null || !tree.canHoldTransactions(categoryId)) {
      throw const LedgerException(LedgerError.categoryNotAssignable);
    }
    final start = c.periodStart ?? t.date, end = c.periodEnd ?? t.date;
    if (end.isBefore(start)) throw const LedgerException(LedgerError.periodInvalid);
    if (t.counterpartAccountId != null) {
      changes.add(FieldChange(TransactionFields.entity, t.id, TransactionFields.counterpartAccountId, null));
    }
    final lineId = t.line?.id ?? fallbackLineId(t.id);
    for (final field in {
      LineFields.transactionId: t.id,
      LineFields.categoryId: categoryId,
      LineFields.amount: t.amount,
      LineFields.periodStart: start.encode(),
      LineFields.periodEnd: end.encode(),
      // A line deleted with its statement, or by a transfer, comes back; a
      // category chosen detaches a refund, and a line brought back must
      // not bring back an old link.
      if (t.line == null) deletedField: false,
      if (t.line == null || t.line!.refundedLineId != null) LineFields.refundedLineId: null,
    }.entries) {
      changes.add(FieldChange(LineFields.entity, lineId, field.key, field.value));
    }
    // A split line brought back to one category.
    return [...changes, ..._otherLinesDeleted(t, lineId)];
  }

  /// The amount keeps the statement's sign: negative, the money goes to the
  /// counterpart; positive, it comes from it. A transfer has no line.
  static List<FieldChange> _transferSide(LedgerTransaction t, String accountId) => [
    FieldChange(TransactionFields.entity, t.id, TransactionFields.counterpartAccountId, accountId),
    for (final line in t.lines) FieldChange(LineFields.entity, line.id, deletedField, true),
  ];

  /// The line to validate of the detailed account [accountId] that is the
  /// other side of [t] once [t] is a transfer to it: the one paired with it
  /// already, or the unpaired line of the opposite amount closest in date,
  /// at most [pairWindowDays] days apart, that no rule sends to another
  /// account.
  LedgerTransaction? _transferPartner(LedgerTransaction t, String accountId) {
    final paired = pairedLineOf(t);
    if (paired != null) return paired.accountId == accountId && !paired.isValidated ? paired : null;
    LedgerTransaction? best;
    var bestGap = 0;
    for (final b in transactions.values) {
      if (b.accountId != accountId || b.isValidated || b.amount != -t.amount || b.amount == 0) continue;
      if (transferPairs.containsKey(b.id)) continue;
      final proposed = proposalOf(b);
      if (proposed != null && proposed.isTransfer && proposed.counterpartAccountId != t.accountId) continue;
      final gap = daysBetween(t.date, b.date).abs();
      if (gap > pairWindowDays) continue;
      final byDate = best == null ? 0 : b.date.compareTo(best.date);
      if (best == null ||
          gap < bestGap ||
          (gap == bestGap && (byDate < 0 || (byDate == 0 && b.id.compareTo(best.id) < 0)))) {
        best = b;
        bestGap = gap;
      }
    }
    return best;
  }

  static int _nextPosition(Iterable<Category> siblings) =>
      siblings.fold(-1, (max, c) => c.position > max ? c.position : max) + 1;

  static CategoryNature? _nature(Object? name) => switch (name) {
    'income' => CategoryNature.income,
    'expense' => CategoryNature.expense,
    _ => null,
  };

  static Map<String, Object?> _accountFields(AccountDraft draft) => {
    AccountFields.name: draft.name.trim(),
    AccountFields.type: draft.type.name,
    AccountFields.importFormat: draft.importFormat?.name,
    AccountFields.archived: draft.archived,
    AccountFields.declared: draft.declared,
  };
}

/// The outcome of [Ledger.removeAccount].
class AccountRemoval {
  const AccountRemoval(this.modification, this.transactionCount, {this.balanceCount = 0});

  final Modification modification;

  /// Transactions and declared balances that use the account; when there
  /// are any, the account is archived instead of deleted.
  final int transactionCount;
  final int balanceCount;

  bool get archives => transactionCount > 0 || balanceCount > 0;
}

/// Where a line stands in the validation; only « validated » is stored, the
/// other two are deduced from the rules.
enum ValidationState { toComplete, proposed, validated }

/// The statuses the transactions list filters on.
enum StatusFilter { toValidate, toComplete, proposed, validated }

/// What the transactions list asks for: words to find (in the description,
/// the note, the bank's text, the category, the accounts or the amount, each
/// word required, without case or accents) and filters. A null filter keeps
/// everything; an empty [categoryName] keeps the unclassified lines.
class TransactionQuery {
  const TransactionQuery({this.text = '', this.accountId, this.year, this.month, this.categoryName, this.status});

  final String text;
  final String? accountId;
  final int? year;
  final int? month;
  final String? categoryName;
  final StatusFilter? status;
}

/// An expense or income to record, with the identifiers of the transaction
/// and of its line.
typedef NewEntry = ({String id, String lineId, EntryDraft draft});

/// A line and its transaction.
typedef LineOf = ({TransactionLine line, LedgerTransaction transaction});
