import 'package:flutter/material.dart';
import 'package:moneywork/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../widgets/dialogs/debt_dialogs.dart';
import '../widgets/dialogs/credit_card_dialogs.dart';
import '../widgets/display_controls.dart';
import '../widgets/dialogs/receivable_dialogs.dart';
import 'debts_screen.dart';
import 'receivables_screen.dart';
import 'bill_splitter_screen.dart';
import 'credit_cards_screen.dart';

/// Halaman Tagihan yang menggabungkan Utang dan Piutang menggunakan TabBar.
class TagihanScreen extends ConsumerStatefulWidget {
  const TagihanScreen({super.key});

  @override
  ConsumerState<TagihanScreen> createState() => _TagihanScreenState();
}

class _TagihanScreenState extends ConsumerState<TagihanScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _tabCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context)!.titleBills),
        actions: [
          const AmountVisibilityButton(),
          IconButton(
            icon: const Icon(Icons.calculate_outlined),
            tooltip: AppLocalizations.of(context)!.tooltipSplitBill,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const BillSplitterScreen()),
            ),
          ),
          // Tombol tambah yang menyesuaikan tab aktif
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: switch (_tabCtrl.index) {
              0 => l10n.tooltipAddDebt,
              1 => l10n.tooltipAddReceivable,
              _ => l10n.creditAdd,
            },
            onPressed: () {
              switch (_tabCtrl.index) {
                case 0:
                  showDebtDialog(context, ref);
                case 1:
                  showReceivableDialog(context, ref);
                case 2:
                  showPhysicalCardEditor(context);
              }
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: [
            Tab(text: l10n.tabDebts),
            Tab(text: l10n.tabReceivables),
            Tab(
                child: Text(l10n.creditCards,
                    maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: const [
          DebtsScreen(hideAppBar: true),
          ReceivablesScreen(hideAppBar: true),
          CreditCardsScreen(),
        ],
      ),
    );
  }
}
