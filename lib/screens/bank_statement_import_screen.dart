import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/formatters.dart';
import '../models/account.dart';
import '../models/transaction.dart';
import '../services/bank_statement_import_service.dart';
import '../widgets/responsive_layout.dart';

enum _StatementReviewFilter { all, needsReview, duplicates }

enum _StatementRowAction { match, importNew, skip, edit }

/// Memilih PDF mutasi, menampilkan hasil ekstraksi dan mengembalikan pilihan
/// transaksi. Tidak menyimpan transaksi; pemanggil melakukan satu bulk commit.
class BankStatementImportScreen extends StatefulWidget {
  const BankStatementImportScreen({
    super.key,
    required this.accounts,
    required this.existingTransactions,
    required this.statementScanEndpoint,
  });

  final List<Account> accounts;
  final List<Transaction> existingTransactions;
  final Uri statementScanEndpoint;

  @override
  State<BankStatementImportScreen> createState() =>
      _BankStatementImportScreenState();
}

class _BankStatementImportScreenState extends State<BankStatementImportScreen> {
  static final _money =
      NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 2);
  Uint8List? _pdfBytes;
  String? _fileName;
  String? _accountId;
  BankStatementDocument? _document;
  final Map<int, StatementTransactionDraft> _edited = {};
  final Set<int> _selected = {};
  final Map<int, Transaction> _matched = {};
  bool _consent = false;
  bool _busy = false;
  bool _applyToBalance = false;
  _StatementReviewFilter _filter = _StatementReviewFilter.all;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.accounts.isNotEmpty) {
      _accountId = widget.accounts
              .where((a) =>
                  a.type == AccountType.bank || a.type == AccountType.ewallet)
              .firstOrNull
              ?.id ??
          widget.accounts.first.id;
    }
  }

  List<ReviewedStatementRow> get _reviewedRows {
    final document = _document;
    final accountId = _accountId;
    if (document == null || accountId == null) return const [];
    return BankStatementImportService.reviewDuplicates(
      accountId: accountId,
      imported: [
        for (var i = 0; i < document.rows.length; i++)
          _edited[i] ?? document.rows[i],
      ],
      existing: widget.existingTransactions,
    );
  }

  double? get _reviewBalanceDifference {
    final document = _document;
    return BankStatementImportService.reconcileBalance(
      rows: [for (final reviewed in _reviewedRows) reviewed.draft],
      openingBalance: document?.openingBalance,
      closingBalance: document?.closingBalance,
    );
  }

  void _selectRecommended() {
    _selected.clear();
    final rows = _reviewedRows;
    for (var i = 0; i < rows.length; i++) {
      if (!rows[i].possibleDuplicate && !_matched.containsKey(i)) {
        _selected.add(i);
      }
    }
  }

  Future<void> _pickPdf() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
        withData: true,
      );
      if (result == null || !mounted) return;
      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null) {
        throw const BankStatementImportException(
            'File tidak bisa dibaca. Simpan PDF ke perangkat, lalu pilih lagi.');
      }
      BankStatementImportService.validatePdf(bytes);
      setState(() {
        _pdfBytes = bytes;
        _fileName = file.name;
        _document = null;
        _edited.clear();
        _selected.clear();
        _matched.clear();
        _filter = _StatementReviewFilter.all;
        _consent = false;
        _error = null;
      });
    } on BankStatementImportException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'PDF tidak bisa dipilih. Periksa izin file dan coba lagi.');
      }
    }
  }

  Future<void> _scanPdf() async {
    final bytes = _pdfBytes;
    if (bytes == null || !_consent) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final service =
        BankStatementImportService(endpoint: widget.statementScanEndpoint);
    try {
      final document = await service.scanPdf(bytes);
      if (!mounted) return;
      setState(() {
        _document = document;
        _pdfBytes = null;
        _edited.clear();
        _matched.clear();
        _filter = _StatementReviewFilter.all;
        _selectRecommended();
      });
    } on BankStatementImportException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() =>
            _error = 'Gagal membaca PDF mutasi. Coba lagi beberapa saat.');
      }
    } finally {
      service.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editRow(int index) async {
    final original = _edited[index] ?? _document!.rows[index];
    final dateController = TextEditingController(
        text: '${original.date.year.toString().padLeft(4, '0')}-'
            '${original.date.month.toString().padLeft(2, '0')}-'
            '${original.date.day.toString().padLeft(2, '0')}');
    final amountController = TextEditingController(
        text: original.amount == original.amount.roundToDouble()
            ? original.amount.toStringAsFixed(0)
            : original.amount.toStringAsFixed(2).replaceAll('.', ','));
    final noteController = TextEditingController(text: original.note);
    final categoryController = TextEditingController(text: original.category);
    var type = original.type;
    String? validationError;
    final changed = await showDialog<StatementTransactionDraft>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(_text.editTransaction),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: dateController,
                    decoration: InputDecoration(
                      labelText: _text.date,
                      hintText: 'YYYY-MM-DD',
                    ),
                    keyboardType: TextInputType.datetime,
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<TxType>(
                    initialValue: type,
                    decoration: InputDecoration(labelText: _text.direction),
                    items: [
                      DropdownMenuItem(
                          value: TxType.expense, child: Text(_text.debit)),
                      DropdownMenuItem(
                          value: TxType.income, child: Text(_text.credit)),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => type = value ?? type),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: amountController,
                    decoration: InputDecoration(
                        labelText: _text.amount, prefixText: 'Rp '),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: noteController,
                    decoration: InputDecoration(labelText: _text.description),
                    maxLength: 200,
                  ),
                  TextFormField(
                    controller: categoryController,
                    decoration: InputDecoration(labelText: _text.category),
                    maxLength: 80,
                  ),
                  if (validationError != null)
                    Text(validationError!,
                        style: TextStyle(
                            color: Theme.of(dialogContext).colorScheme.error)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(_text.cancel),
            ),
            FilledButton(
              onPressed: () {
                final date = BankStatementImportService.parseIsoDate(
                    dateController.text);
                final amount = BankStatementImportService.parseMoney(
                    amountController.text);
                if (date == null ||
                    amount == null ||
                    amount <= 0 ||
                    noteController.text.trim().isEmpty) {
                  setDialogState(() => validationError = _text.invalidEdit);
                  return;
                }
                Navigator.pop(
                    dialogContext,
                    original.copyWith(
                      date: date,
                      type: type,
                      amount: amount,
                      note: noteController.text.trim(),
                      category: categoryController.text.trim(),
                    ));
              },
              child: Text(_text.save),
            ),
          ],
        ),
      ),
    );
    dateController.dispose();
    amountController.dispose();
    noteController.dispose();
    categoryController.dispose();
    if (changed != null && mounted) {
      setState(() {
        _edited[index] = changed;
        _matched.remove(index);
        if (_reviewedRows[index].possibleDuplicate) _selected.remove(index);
      });
    }
  }

  List<Transaction> _availableMatches(
      int index, ReviewedStatementRow reviewed) {
    final used = {
      for (final choice in _matched.entries)
        if (choice.key != index) choice.value.id,
    };
    return reviewed.candidates.where((tx) => !used.contains(tx.id)).toList();
  }

  Future<void> _pickMatch(int index, List<Transaction> candidates) async {
    final text = _text;
    final selected = await showDialog<Transaction>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(text.matchTransaction),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(text.matchHint),
          ),
          for (final tx in candidates)
            SimpleDialogOption(
              key: ValueKey('statement-candidate-${tx.id}'),
              onPressed: () => Navigator.pop(dialogContext, tx),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tx.note.trim().isEmpty
                      ? _candidateType(tx, text)
                      : tx.note),
                  Text(
                      [
                        Fmt.date(tx.date),
                        _money.format(tx.amount),
                        _candidateType(tx, text),
                      ].join(' · '),
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
        ],
      ),
    );
    if (selected != null && mounted) {
      setState(() {
        _matched[index] = selected;
        _selected.remove(index);
      });
    }
  }

  String _candidateType(Transaction tx, _BankImportText text) {
    if (tx.type == TxType.transfer) return text.transfer;
    if (tx.category.isNotEmpty) return tx.category;
    return tx.type == TxType.income ? text.credit : text.debit;
  }

  Future<void> _approve() async {
    final accountId = _accountId;
    final document = _document;
    if (accountId == null || document == null) return;
    final reviewed = _reviewedRows;
    final picked = _selected.where((i) => !reviewed[i].alreadyImported).toList()
      ..sort();
    final selectedRows = [for (final i in picked) reviewed[i].draft];
    final matches = [
      for (final entry in _matched.entries)
        if (!reviewed[entry.key].alreadyImported)
          StatementImportMatch(
            draft: reviewed[entry.key].draft,
            transaction: entry.value,
          ),
    ];
    if (selectedRows.isEmpty && matches.isEmpty) return;
    final applyToBalance = _applyToBalance && selectedRows.isNotEmpty;
    final duplicateCount =
        picked.where((i) => reviewed[i].possibleDuplicate).length;
    final income = selectedRows
        .where((r) => r.type == TxType.income)
        .fold<double>(0, (sum, r) => sum + r.amount);
    final expense = selectedRows
        .where((r) => r.type == TxType.expense)
        .fold<double>(0, (sum, r) => sum + r.amount);
    final balanceDifference = _reviewBalanceDifference;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_text.confirmTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (selectedRows.isNotEmpty) ...[
                Text(_text.confirmSummary(selectedRows.length,
                    _money.format(income), _money.format(expense))),
                const SizedBox(height: 8),
                Text(applyToBalance
                    ? _text.balanceWillChange
                    : _text.historyOnly),
              ],
              if (matches.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_text.confirmMatches(matches.length)),
              ],
              if (duplicateCount > 0) ...[
                const SizedBox(height: 8),
                Text(_text.duplicatesSelected(duplicateCount)),
              ],
              if (document.issues.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_text.rowsUnreadable(document.issues.length)),
              ],
              if (balanceDifference != null && balanceDifference != 0) ...[
                const SizedBox(height: 8),
                Text(_text
                    .balanceMismatch(_money.format(balanceDifference.abs()))),
              ],
              const SizedBox(height: 8),
              Text(_text.reviewReminder),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_text.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_text.importButton),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      Navigator.pop(
          context,
          StatementImportApproval(
            accountId: accountId,
            rows: selectedRows,
            applyToBalance: applyToBalance,
            matches: matches,
          ));
    }
  }

  _BankImportText get _text =>
      _BankImportText(Localizations.localeOf(context).languageCode);

  @override
  Widget build(BuildContext context) {
    final text = _text;
    final document = _document;
    final reviewed = _reviewedRows;
    final selectedCount = _selected
        .where((index) =>
            index < reviewed.length && !reviewed[index].alreadyImported)
        .length;
    final matchCount = _matched.length;
    bool needsReview(ReviewedStatementRow row) =>
        row.possibleDuplicate && !row.alreadyImported;
    final reviewCount = reviewed.where(needsReview).length;
    final duplicateCount =
        reviewed.where((row) => row.possibleDuplicate).length;
    final visibleIndices = [
      for (var index = 0; index < reviewed.length; index++)
        if (switch (_filter) {
          _StatementReviewFilter.all => true,
          _StatementReviewFilter.needsReview => needsReview(reviewed[index]),
          _StatementReviewFilter.duplicates =>
            reviewed[index].possibleDuplicate,
        })
          index,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(text.title)),
      bottomNavigationBar: document == null
          ? null
          : SafeArea(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  border: Border(
                      top: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant)),
                ),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1180),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: LayoutBuilder(builder: (context, constraints) {
                        final count = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                  text.selectedCount(selectedCount, matchCount),
                                  key: const ValueKey(
                                      'statement-selected-count'),
                                  style:
                                      Theme.of(context).textTheme.titleSmall),
                              const SizedBox(height: 4),
                              Text(
                                  _applyToBalance && selectedCount > 0
                                      ? text.balanceWillChange
                                      : text.historyOnly,
                                  style: Theme.of(context).textTheme.bodySmall),
                            ]);
                        final approve = FilledButton.icon(
                          key: const ValueKey('statement-review-import'),
                          onPressed:
                              selectedCount + matchCount == 0 ? null : _approve,
                          icon: const Icon(Icons.fact_check_outlined),
                          label: Text(text.reviewSelection),
                        );
                        if (constraints.maxWidth < 600 ||
                            MediaQuery.textScalerOf(context).scale(14) > 18) {
                          return Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                count,
                                const SizedBox(height: 12),
                                approve
                              ]);
                        }
                        return Row(children: [
                          Expanded(child: count),
                          const SizedBox(width: 20),
                          approve,
                        ]);
                      }),
                    ),
                  ),
                ),
              ),
            ),
      body: ResponsiveCenter(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
          children: [
            Text(text.intro, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 16),
            if (widget.accounts.isEmpty)
              Text(text.noAccounts)
            else
              DropdownButtonFormField<String>(
                initialValue: _accountId,
                decoration: InputDecoration(labelText: text.destinationAccount),
                items: [
                  for (final account in widget.accounts)
                    DropdownMenuItem(
                        value: account.id, child: Text(account.name)),
                ],
                onChanged: _busy
                    ? null
                    : (value) => setState(() {
                          _accountId = value;
                          _matched.clear();
                          _selectRecommended();
                        }),
              ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickPdf,
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(text.choosePdf),
            ),
            if (_fileName != null) ...[
              const SizedBox(height: 8),
              Text(_fileName!, overflow: TextOverflow.ellipsis),
            ],
            if (_pdfBytes != null && document == null) ...[
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(text.privacyDisclosure),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _consent,
                        onChanged: _busy
                            ? null
                            : (value) =>
                                setState(() => _consent = value ?? false),
                        title: Text(text.consent),
                      ),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _busy || !_consent ? null : _scanPdf,
                          icon: _busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.document_scanner_outlined),
                          label: Text(_busy ? text.scanning : text.scanButton),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            if (document != null) ...[
              const SizedBox(height: 20),
              Text(text.reviewTitle(document.rows.length, document.pageCount),
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(text.reviewReminder),
              if (document.issues.isNotEmpty) ...[
                const SizedBox(height: 8),
                _WarningCard(text.rowsUnreadable(document.issues.length)),
                for (final issue in document.issues)
                  Text(text.rowIssue(issue.row, issue.reason),
                      style: Theme.of(context).textTheme.bodySmall),
              ],
              if (_reviewBalanceDifference case final difference?)
                if (difference != 0) ...[
                  const SizedBox(height: 8),
                  _WarningCard(
                      text.balanceMismatch(_money.format(difference.abs()))),
                ],
              if (_reviewBalanceDifference == null) ...[
                const SizedBox(height: 8),
                _WarningCard(text.balanceUnavailable),
              ],
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => setState(_selectRecommended),
                child: Text(text.selectRecommended),
              ),
              SwitchListTile(
                value: _applyToBalance,
                onChanged: (value) => setState(() => _applyToBalance = value),
                title: Text(text.applyBalanceTitle),
                subtitle: Text(text.applyBalanceSubtitle),
                contentPadding: EdgeInsets.zero,
              ),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ChoiceChip(
                    key: const ValueKey('statement-filter-all'),
                    selected: _filter == _StatementReviewFilter.all,
                    label: Text('${text.filterAll} (${reviewed.length})'),
                    onSelected: (_) =>
                        setState(() => _filter = _StatementReviewFilter.all)),
                ChoiceChip(
                    key: const ValueKey('statement-filter-review'),
                    selected: _filter == _StatementReviewFilter.needsReview,
                    label: Text('${text.filterNeedsReview} ($reviewCount)'),
                    onSelected: (_) => setState(
                        () => _filter = _StatementReviewFilter.needsReview)),
                ChoiceChip(
                    key: const ValueKey('statement-filter-duplicates'),
                    selected: _filter == _StatementReviewFilter.duplicates,
                    label: Text('${text.filterDuplicates} ($duplicateCount)'),
                    onSelected: (_) => setState(
                        () => _filter = _StatementReviewFilter.duplicates)),
              ]),
              const SizedBox(height: 12),
              if (_filter == _StatementReviewFilter.needsReview)
                Text(text.needsReviewHint,
                    style: Theme.of(context).textTheme.bodySmall),
              if (visibleIndices.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(text.noMatchingRows, textAlign: TextAlign.center),
                ),
              for (final i in visibleIndices)
                _transactionCard(i, reviewed[i], text),
            ],
          ],
        ),
      ),
    );
  }

  Widget _transactionCard(
      int index, ReviewedStatementRow reviewed, _BankImportText text) {
    final row = reviewed.draft;
    final match = _matched[index];
    final candidates = _availableMatches(index, reviewed);
    final color = row.type == TxType.income
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.error;
    return Card(
      key: ValueKey('statement-row-$index'),
      child: Column(
        children: [
          ListTile(
            title: Text(
                '${row.type == TxType.income ? '+' : '-'}'
                '${_money.format(row.amount)}',
                style: TextStyle(color: color, fontWeight: FontWeight.w600)),
            subtitle: Text([
              '${Fmt.date(row.date)} • ${row.note}'
                  '${row.page == null ? '' : ' • ${text.page} ${row.page}'}',
              if (!reviewed.alreadyImported)
                if (match != null)
                  '${text.matched} · ${match.note.isEmpty ? _candidateType(match, text) : match.note} · ${Fmt.date(match.date)}'
                else
                  _selected.contains(index) ? text.importNew : text.skip,
            ].join('\n')),
            trailing: reviewed.alreadyImported
                ? null
                : PopupMenuButton<_StatementRowAction>(
                    key: ValueKey('statement-action-$index'),
                    tooltip: text.rowAction,
                    onSelected: (action) async {
                      switch (action) {
                        case _StatementRowAction.match:
                          await _pickMatch(index, candidates);
                        case _StatementRowAction.importNew:
                          setState(() {
                            _matched.remove(index);
                            _selected.add(index);
                          });
                        case _StatementRowAction.skip:
                          setState(() {
                            _matched.remove(index);
                            _selected.remove(index);
                          });
                        case _StatementRowAction.edit:
                          await _editRow(index);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        enabled: candidates.isNotEmpty,
                        value: _StatementRowAction.match,
                        child: Text(text.matchTransaction),
                      ),
                      PopupMenuItem(
                          value: _StatementRowAction.importNew,
                          child: Text(text.importNew)),
                      PopupMenuItem(
                          value: _StatementRowAction.skip,
                          child: Text(text.skip)),
                      PopupMenuItem(
                          value: _StatementRowAction.edit,
                          child: Text(text.editTransaction)),
                    ],
                  ),
          ),
          if (reviewed.possibleDuplicate && match == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                    reviewed.alreadyImported
                        ? text.alreadyImported
                        : reviewed.duplicateInFile
                            ? text.duplicateInFile
                            : text.possibleDuplicate,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            ),
        ],
      ),
    );
  }
}

class _WarningCard extends StatelessWidget {
  const _WarningCard(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Card(
        color: Theme.of(context).colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(message,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer)),
        ),
      );
}

/// Salinan singkat untuk alur baru; mengikuti bahasa UI tanpa menambah
/// ketergantungan pada kelas l10n yang dihasilkan kode.
class _BankImportText {
  const _BankImportText(this.language);
  final String language;

  String _pick(String id, String en, String zh) =>
      switch (language) { 'en' => en, 'zh' => zh, _ => id };

  String get title =>
      _pick('Impor Mutasi PDF', 'Import PDF Statement', '导入 PDF 对账单');
  String get intro => _pick(
      'Impor transaksi dari PDF mutasi bulanan bank atau e-wallet. Periksa setiap baris sebelum menyimpan.',
      'Import transactions from a monthly bank or e-wallet PDF statement. Review every row before saving.',
      '从银行或电子钱包月度 PDF 对账单导入交易。保存前请检查每一行。');
  String get noAccounts => _pick(
      'Buat akun terlebih dahulu.', 'Create an account first.', '请先创建账户。');
  String get destinationAccount =>
      _pick('Akun tujuan', 'Destination account', '目标账户');
  String get choosePdf =>
      _pick('Pilih PDF mutasi', 'Choose statement PDF', '选择对账单 PDF');
  String get privacyDisclosure => _pick(
      'PDF mutasi lengkap, termasuk informasi rekening yang tercetak, akan dikirim ke Cloudflare Worker MoneyWork dan Gemini untuk ekstraksi. Data transaksi hanya disimpan setelah Anda meninjaunya.',
      'The full statement PDF, including any printed account details, will be sent to the MoneyWork Cloudflare Worker and Gemini for extraction. Transactions are saved only after your review.',
      '完整的对账单 PDF（包括其中的账户信息）将发送至 MoneyWork Cloudflare Worker 和 Gemini 进行提取。交易仅在您审核后保存。');
  String get consent => _pick('Saya setuju mengirim PDF ini untuk dianalisis.',
      'I agree to send this PDF for analysis.', '我同意发送此 PDF 进行分析。');
  String get scanButton => _pick('Baca PDF', 'Read PDF', '读取 PDF');
  String get scanning =>
      _pick('Membaca PDF...', 'Reading PDF...', '正在读取 PDF...');
  String reviewTitle(int rows, int pages) => _pick(
      'Tinjau $rows transaksi dari $pages halaman',
      'Review $rows transactions from $pages pages',
      '检查 $pages 页中的 $rows 笔交易');
  String get reviewReminder => _pick(
      'Hasil pembacaan PDF bisa keliru. Bandingkan tanggal, nominal, dan uraian dengan dokumen asli.',
      'PDF extraction can be wrong. Compare dates, amounts, and descriptions with the original document.',
      'PDF 识别结果可能有误。请与原文档核对日期、金额和说明。');
  String get selectRecommended => _pick('Pilih semua kecuali duplikat',
      'Select all except duplicates', '选择除重复项外的所有交易');
  String get page => _pick('hlm.', 'page', '页');
  String get filterAll => _pick('Semua', 'All', '全部');
  String get filterNeedsReview =>
      _pick('Perlu ditinjau', 'Need review', '需要检查');
  String get filterDuplicates => _pick('Duplikat', 'Duplicates', '重复项');
  String get needsReviewHint => _pick(
      'Baris yang mungkin duplikat dan masih bisa dikoreksi. Baris yang sudah diimpor tetap dilewati.',
      'Possible duplicates that can still be corrected. Previously imported rows remain excluded.',
      '可能重复且仍可修正的记录。已导入的记录仍会跳过。');
  String get noMatchingRows => _pick('Tidak ada transaksi pada filter ini.',
      'No transactions match this filter.', '此筛选条件下没有交易。');
  String selectedCount(int count, int matches) => _pick(
      '$count impor baru · $matches pencocokan',
      '$count new imports · $matches matches',
      '$count 笔新导入 · $matches 笔匹配');
  String get alreadyImported => _pick('Baris PDF ini sudah tersimpan',
      'This PDF row is already recorded', '此 PDF 记录已保存');
  String get possibleDuplicate => _pick(
      'Mungkin sudah tercatat — tidak dipilih otomatis',
      'Possibly already recorded — not selected automatically',
      '可能已记录 — 默认不选择');
  String get duplicateInFile => _pick(
      'Baris serupa ada di PDF ini — tidak dipilih otomatis',
      'Similar row in this PDF — not selected automatically',
      '此 PDF 中有相似记录 — 默认不选择');
  String get editTransaction =>
      _pick('Koreksi transaksi', 'Correct transaction', '修正交易');
  String get rowAction => _pick('Tindakan baris', 'Row action', '记录操作');
  String get matchTransaction =>
      _pick('Cocokkan transaksi', 'Match transaction', '匹配交易');
  String get importNew => _pick('Impor baru', 'Import as new', '作为新记录导入');
  String get skip => _pick('Lewati', 'Skip', '跳过');
  String get matched => _pick('Dicocokkan', 'Matched', '已匹配');
  String get transfer => _pick('Transfer', 'Transfer', '转账');
  String get matchHint => _pick(
      'Pilih transaksi yang sama dari daftar. Bandingkan tanggal dan uraian dengan PDF.',
      'Choose the corresponding transaction. Compare its date and description with the PDF.',
      '选择对应的交易，并与 PDF 核对日期和说明。');
  String get date => _pick('Tanggal', 'Date', '日期');
  String get direction => _pick('Arah mutasi', 'Direction', '交易方向');
  String get debit => _pick('Debit / keluar', 'Debit / out', '借记 / 支出');
  String get credit => _pick('Kredit / masuk', 'Credit / in', '贷记 / 收入');
  String get amount => _pick('Nominal', 'Amount', '金额');
  String get invalidEdit => _pick(
      'Isi tanggal YYYY-MM-DD, nominal positif, dan uraian.',
      'Enter a YYYY-MM-DD date, a positive amount, and a description.',
      '请输入 YYYY-MM-DD 日期、正数金额和说明。');
  String get description => _pick('Uraian', 'Description', '说明');
  String get category => _pick('Kategori', 'Category', '类别');
  String get cancel => _pick('Batal', 'Cancel', '取消');
  String get save => _pick('Simpan', 'Save', '保存');
  String get applyBalanceTitle =>
      _pick('Terapkan ke saldo saat ini', 'Apply to current balance', '计入当前余额');
  String get applyBalanceSubtitle => _pick(
      'Default mati: catat sebagai riwayat tanpa mengubah saldo. Hidupkan hanya bila saldo akun sekarang belum mencakup mutasi ini.',
      'Off by default: record history without changing the balance. Turn on only if the current account balance does not yet include these transactions.',
      '默认关闭：仅记录历史，不改变余额。仅当当前账户余额尚未包含这些交易时才打开。');
  String get reviewSelection =>
      _pick('Tinjau pilihan', 'Review selection', '检查所选记录');
  String confirmMatches(int count) => _pick(
      '$count baris dicocokkan ke transaksi yang sudah ada. Saldo dan progres tagihan tetap sama.',
      '$count rows match existing transactions. Their balances and billing progress stay the same.',
      '$count 笔记录匹配到现有交易。其余额与账单进度保持不变。');
  String get confirmTitle =>
      _pick('Konfirmasi impor', 'Confirm import', '确认导入');
  String confirmSummary(int count, String income, String expense) => _pick(
      '$count transaksi baru. Pemasukan $income, pengeluaran $expense.',
      '$count new transactions. Income $income, expenses $expense.',
      '$count 笔新交易。收入 $income，支出 $expense。');
  String get balanceWillChange => _pick(
      'Saldo saat ini akan berubah sesuai transaksi yang diimpor.',
      'Current balance will change according to the imported transactions.',
      '当前余额将随导入交易变化。');
  String get historyOnly => _pick('Saldo saat ini tidak akan berubah.',
      'Current balance will not change.', '当前余额不会改变。');
  String duplicatesSelected(int count) => _pick(
      '$count transaksi yang ditandai kemungkinan duplikat tetap dipilih.',
      '$count possible duplicates are still selected.',
      '仍选择了 $count 笔可能重复的交易。');
  String rowsUnreadable(int count) => _pick(
      '$count baris tidak valid tidak akan diimpor. Periksa PDF dan catat manual bila perlu.',
      '$count invalid rows will not be imported. Check the PDF and record them manually if needed.',
      '$count 行无效且不会导入。请检查 PDF，必要时手动记录。');
  String rowIssue(int row, String reason) =>
      _pick('Baris $row: $reason', 'Row $row: $reason', '第 $row 行：$reason');
  String balanceMismatch(String amount) => _pick(
      'Selisih saldo awal + mutasi - saldo akhir: $amount. Periksa baris yang hilang atau keliru.',
      'Opening balance + transactions differs from closing balance by $amount. Check for missing or incorrect rows.',
      '期初余额加交易与期末余额相差 $amount。请检查缺失或错误的记录。');
  String get balanceUnavailable => _pick(
      'Saldo awal atau akhir tidak terbaca. Kelengkapan mutasi belum bisa diperiksa dari saldo; cocokkan setiap baris dengan PDF asli.',
      'Opening or closing balance is unavailable. Completeness cannot be checked from balances; compare every row with the original PDF.',
      '期初或期末余额无法读取，无法通过余额核对交易完整性；请逐行核对原始 PDF。');
  String get importButton =>
      _pick('Simpan pilihan', 'Save selection', '保存所选记录');
}
