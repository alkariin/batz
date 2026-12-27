import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../domain/journal/journal_entry.dart';
import '../domain/ledger/account.dart';
import '../domain/ledger/category.dart';
import '../domain/ledger/ledger.dart';
import '../domain/ledger/ledger_exception.dart';
import '../helpers/formats.dart';
import '../l10n/app_localizations.dart';
import 'ledger_cubit.dart';

String ledgerErrorText(AppLocalizations l, LedgerException e) => switch (e.error) {
  LedgerError.nameRequired => l.errorNameRequired,
  LedgerError.unknownAccount => l.errorUnknownAccount,
  LedgerError.unknownCategory => l.errorUnknownCategory,
  LedgerError.categoryNameTaken => l.errorCategoryNameTaken,
  LedgerError.natureRequired => l.errorNatureRequired,
  LedgerError.treeExists => l.errorTreeExists,
  LedgerError.noTree => l.errorNoTree,
  LedgerError.categoryLoop => l.errorCategoryLoop,
  LedgerError.parentHasTransactions => l.errorParentHasTransactions(e.count),
  LedgerError.parentHasPriorYearTotal => l.errorParentHasPriorYearTotal,
  LedgerError.categoryHasChildren => l.errorCategoryHasChildren,
  LedgerError.categoryInUse => l.errorCategoryInUse(e.count),
  LedgerError.unknownTransaction => l.errorUnknownTransaction,
  LedgerError.amountRequired => l.errorAmountRequired,
  LedgerError.archivedAccount => l.errorArchivedAccount,
  LedgerError.detailedAccountManual => l.errorDetailedAccountManual,
  LedgerError.debtsAccountManual => l.errorDebtsAccountManual,
  LedgerError.categoryNotAssignable => l.errorCategoryNotAssignable,
  LedgerError.periodInvalid => l.errorPeriodInvalid,
  LedgerError.sameAccount => l.errorSameAccount,
  LedgerError.splitLineAmountInvalid => l.errorSplitLineAmountInvalid,
  LedgerError.splitSumMismatch => l.errorSplitSumMismatch,
  LedgerError.splitRefund => l.errorSplitRefund,
  LedgerError.accountNotDetailed => l.errorAccountNotDetailed,
  LedgerError.statementOtherFormat => l.errorStatementOtherFormat,
  LedgerError.statementAlreadyImported => l.errorStatementAlreadyImported,
  LedgerError.statementOtherAccount => switch (e) {
    StatementRefusedException(:final foundIban?, :final expectedIban?) => l.errorStatementOtherAccount(
      foundIban,
      expectedIban,
    ),
    _ => l.errorStatementOtherAccount('?', '?'),
  },
  LedgerError.statementNotContiguous => switch (e) {
    StatementRefusedException(
      :final foundStart?,
      :final foundOpening?,
      :final expectedStart?,
      :final expectedOpening?,
    ) =>
      l.errorStatementNotContiguous(
        formatDate(foundStart.toDateTime()),
        formatAmount(foundOpening),
        formatDate(expectedStart.toDateTime()),
        formatAmount(expectedOpening),
      ),
    _ => l.errorStatementNotContiguous('?', '?', '?', '?'),
  },
  LedgerError.statementSumMismatch => l.errorStatementSumMismatch,
  LedgerError.statementTooLarge => l.errorStatementTooLarge,
  LedgerError.statementNotLast => l.errorStatementNotLast,
  LedgerError.statementNoNewLines => l.errorStatementNoNewLines,
  LedgerError.unknownMonthlyTask => l.errorUnknownMonthlyTask,
  LedgerError.monthlyTaskAccountNotDetailed => l.errorMonthlyTaskAccountNotDetailed,
  LedgerError.unknownInsurance => l.errorUnknownInsurance,
  LedgerError.insuranceDocumentInvalid => l.errorInsuranceDocumentInvalid,
  LedgerError.insuranceLinkInvalid => l.errorInsuranceLinkInvalid,
  LedgerError.statementLinesBeforeFirst => switch (e) {
    StatementRefusedException(:final foundStart?, :final expectedStart?) => l.errorStatementLinesBeforeFirst(
      formatDate(foundStart.toDateTime()),
      formatDate(expectedStart.toDateTime()),
    ),
    _ => l.errorStatementLinesBeforeFirst('?', '?'),
  },
  LedgerError.statementImportedToday => l.errorStatementImportedToday,
  LedgerError.statementBalanceRequired => l.errorStatementBalanceRequired,
  LedgerError.statementBalanceMismatch => switch (e) {
    StatementRefusedException(:final foundBalance?, :final expectedBalance?, :final count) =>
      l.errorStatementBalanceMismatch(formatAmount(foundBalance), count, formatAmount(expectedBalance)),
    _ => l.errorStatementBalanceMismatch('?', 0, '?'),
  },
  LedgerError.unknownStatement => l.errorUnknownStatement,
  LedgerError.importedTransaction => l.errorImportedTransaction,
  LedgerError.unknownRule => l.errorUnknownRule,
  LedgerError.ruleKeywordsRequired => l.errorRuleKeywordsRequired,
  LedgerError.ruleKeywordInvalid => l.errorRuleKeywordInvalid,
  LedgerError.ruleTargetRequired => l.errorRuleTargetRequired,
  LedgerError.unknownRedistribution => l.errorUnknownRedistribution,
  LedgerError.redistributionSameCategory => l.errorRedistributionSameCategory,
  LedgerError.redistributionNotLeaf => l.errorRedistributionNotLeaf,
  LedgerError.redistributionNatureMismatch => l.errorRedistributionNatureMismatch,
  LedgerError.redistributionPercentInvalid => l.errorRedistributionPercentInvalid,
  LedgerError.redistributionAmountInvalid => l.errorRedistributionAmountInvalid,
  LedgerError.redistributionPercentOrAmount => l.errorRedistributionPercentOrAmount,
  LedgerError.redistributionDuplicate => l.errorRedistributionDuplicate,
  LedgerError.redistributionTargetIsSource => l.errorRedistributionTargetIsSource,
  LedgerError.redistributionSourceIsTarget => l.errorRedistributionSourceIsTarget,
  LedgerError.redistributionOverHundred => l.errorRedistributionOverHundred(formatPercent(e.count)),
  LedgerError.categoryUsedByRedistributions => l.errorCategoryUsedByRedistributions(e.count),
  LedgerError.refundNotInflow => l.errorRefundNotInflow,
  LedgerError.refundIsTransfer => l.errorRefundIsTransfer,
  LedgerError.refundTargetNotExpense => l.errorRefundTargetNotExpense,
  LedgerError.shareNatureMismatch => l.errorShareNatureMismatch,
  LedgerError.unknownBalance => l.errorUnknownBalance,
  LedgerError.balanceOnDetailedAccount => l.errorBalanceOnDetailedAccount,
  LedgerError.balanceOnDebtsAccount => l.errorBalanceOnDebtsAccount,
  LedgerError.balanceInFuture => l.errorBalanceInFuture,
  LedgerError.unknownPriorYear => l.errorUnknownPriorYear,
  LedgerError.priorYearNotPast => l.errorPriorYearNotPast,
  LedgerError.priorYearExists => l.errorPriorYearExists,
  LedgerError.priorYearHasEntries => l.errorPriorYearHasEntries(e.count),
  LedgerError.unknownDebt => l.errorUnknownDebt,
  LedgerError.debtPersonRequired => l.errorDebtPersonRequired,
  LedgerError.debtPercentInvalid => l.errorDebtPercentInvalid,
  LedgerError.debtAlreadyRepaid => l.errorDebtAlreadyRepaid,
  LedgerError.debtTransactionIsTransfer => l.errorDebtTransactionIsTransfer,
  LedgerError.debtRepaymentDirection => l.errorDebtRepaymentDirection,
  LedgerError.debtReceivedBeforeEvent => l.errorDebtReceivedBeforeEvent,
  LedgerError.debtSplitOutOfTotal => l.errorDebtSplitOutOfTotal,
  LedgerError.moduleCategoryRequired => l.errorModuleCategoryRequired,
  LedgerError.unknownSalarySheet => l.errorUnknownSalarySheet,
  LedgerError.salaryGrossRequired => l.errorSalaryGrossRequired,
  LedgerError.salaryNetNegative => l.errorSalaryNetNegative,
  LedgerError.salaryDeductionLabelRequired => l.errorSalaryDeductionLabelRequired,
  LedgerError.salaryDeductionNegative => l.errorSalaryDeductionNegative,
  LedgerError.unknownTaxYear => l.errorUnknownTaxYear,
  LedgerError.taxBaseNegative => l.errorTaxBaseNegative,
  LedgerError.taxRateInvalid => l.errorTaxRateInvalid,
  LedgerError.taxCoefficientNegative => l.errorTaxCoefficientNegative,
  LedgerError.taxMarginalRateInvalid => l.errorTaxMarginalRateInvalid,
  LedgerError.unknownTripSheet => l.errorUnknownTripSheet,
  LedgerError.tripDaysInvalid => l.errorTripDaysInvalid,
  LedgerError.tripDateRequired => l.errorTripDateRequired,
  LedgerError.tripAmountRequired => l.errorTripAmountRequired,
  LedgerError.unknownElectricityReading => l.errorUnknownElectricityReading,
  LedgerError.electricityNegative => l.errorElectricityNegative,
  LedgerError.unknownSubscription => l.errorUnknownSubscription,
  LedgerError.trancheEndBeforeStart => l.errorTrancheEndBeforeStart,
  LedgerError.trancheOverlap => l.errorTrancheOverlap,
};

String natureText(AppLocalizations l, CategoryNature nature) => switch (nature) {
  CategoryNature.income => l.natureIncome,
  CategoryNature.expense => l.natureExpense,
};

String detachReasonText(AppLocalizations l, DetachReason reason) => switch (reason) {
  DetachReason.loop => l.detachedLoop,
  DetachReason.missingParent => l.detachedMissingParent,
  DetachReason.parentInOtherYear => l.detachedParentInOtherYear,
  DetachReason.groupWithoutNature => l.detachedGroupWithoutNature,
  DetachReason.detachedAncestor => l.detachedAncestor,
};

String accountTypeText(AppLocalizations l, AccountType type) => switch (type) {
  AccountType.privateAccount => l.accountTypePrivateAccount,
  AccountType.savings => l.accountTypeSavings,
  AccountType.pillar3 => l.accountTypePillar3,
  AccountType.pillar2 => l.accountTypePillar2,
  AccountType.investments => l.accountTypeInvestments,
  AccountType.vehicle => l.accountTypeVehicle,
  AccountType.rentDeposit => l.accountTypeRentDeposit,
  AccountType.cash => l.accountTypeCash,
  AccountType.debts => l.accountTypeDebts,
  AccountType.other => l.accountTypeOther,
};

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Computes a modification from the current ledger and writes it. A refusal
/// of the domain is shown to the user and returns false; nothing is written.
Future<bool> applyToLedger(BuildContext context, Modification Function(Ledger ledger) build) async {
  final cubit = context.read<LedgerCubit>();
  final Modification modification;
  try {
    modification = build(cubit.state.ledger);
  } on LedgerException catch (e) {
    showMessage(context, ledgerErrorText(AppLocalizations.of(context), e));
    return false;
  }
  await cubit.write(modification);
  return true;
}

/// The style of the name of an account declared in the tax return: in
/// another colour, the text only; null for the others.
TextStyle? declaredStyle(BuildContext context, Account account) =>
    account.declared ? TextStyle(color: Theme.of(context).colorScheme.tertiary) : null;
