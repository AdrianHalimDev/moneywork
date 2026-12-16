// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'MoneyWork';

  @override
  String get navHome => '首页';

  @override
  String get navBills => '账单';

  @override
  String get navAccounts => '账户';

  @override
  String get navInvestments => '投资';

  @override
  String get scanButton => '扫描';

  @override
  String get featureComingSoon => '功能即将推出！';

  @override
  String get settingsLanguage => '语言';

  @override
  String get tooltipWishlist => '愿望清单';

  @override
  String get tooltipReport => '报告';

  @override
  String get tooltipProfile => '个人资料和设置';

  @override
  String get tooltipForecast => '未来30天现金流预测';

  @override
  String get tooltipImportStatementPdf => '导入银行流水 PDF';

  @override
  String get statementVerified => '已匹配 PDF 流水';

  @override
  String get statementSaveFailed => '未能保存流水审核结果，请重试。';

  @override
  String importMatched(int count) {
    return '$count 笔记录已匹配现有交易。';
  }

  @override
  String importSuccess(int count) {
    return '已添加 $count 笔交易。请检查保存状态。';
  }

  @override
  String importSkipped(int count) {
    return '已跳过 $count 笔已导入的交易。';
  }

  @override
  String get syncStatusLoading => '正在加载数据';

  @override
  String get syncStatusSynced => '数据已保存';

  @override
  String get syncStatusPending => '正在保存更改';

  @override
  String get syncCache => '正在显示缓存数据，等待服务器确认';

  @override
  String get syncStatusError => '保存更改失败';

  @override
  String get syncRetry => '重试';

  @override
  String get syncLoadCloud => '加载云端版本';

  @override
  String get syncDiscardTitle => '加载云端版本？';

  @override
  String get syncDiscardBody => '待同步的更改将保存为此设备上的加密恢复副本。加载云端版本后可查看最新副本。';

  @override
  String get syncOfflineCopy => '正在显示设备上的副本';

  @override
  String syncLastConfirmed(String time) {
    return '上次同步 $time';
  }

  @override
  String get syncRecoveryAction => '查看恢复副本';

  @override
  String get syncRecoveryTitle => '恢复副本';

  @override
  String get syncRecoveryUnavailable => '没有可用的恢复副本，或副本无法打开。';

  @override
  String get syncRecoveryEmpty => '此副本没有待同步的更改。';

  @override
  String get syncRecoveryManual => '重新记录与账单、资产或其他交易关联的更改前，请查看这些详情。';

  @override
  String get syncRestoreEntry => '重新记录交易';

  @override
  String get syncRestoreConfirm => 'MoneyWork 将检查账户和当前余额，再重新记录这笔交易。';

  @override
  String get syncRestoreDone => '已重新记录交易。';

  @override
  String get syncDeviceVersion => '设备';

  @override
  String get syncCloudVersion => '云端';

  @override
  String get syncMissingRecord => '没有记录';

  @override
  String get syncChangedRecord => '记录';

  @override
  String get syncCancel => '取消';

  @override
  String get syncContinue => '加载云端';

  @override
  String get errorLoadData => '加载数据失败';

  @override
  String get savingTargetTitle => '储蓄目标';

  @override
  String get netWorthTitle => '净资产';

  @override
  String get totalAssetsTitle => '总资产';

  @override
  String get totalDebtTitle => '总债务';

  @override
  String get cashTitle => '现金';

  @override
  String get investmentTitle => '投资';

  @override
  String get receivableTitle => '应收账款';

  @override
  String get debtTitle => '债务';

  @override
  String get recentTransactionsTitle => '最近交易';

  @override
  String get noTransactionsMessage => '还没有交易记录。';

  @override
  String get titleAccounts => '账户和交易';

  @override
  String get tooltipMonthlyExpenses => '每月支出';

  @override
  String get fabAddAccount => '添加账户';

  @override
  String get fabRecordTransaction => '记录交易';

  @override
  String get errorLoadFailed => '加载失败';

  @override
  String get emptyAccountTitle => '先添加一个账户';

  @override
  String get emptyAccountSubtitle => '月度交易需要一个账户作为来源/目的地。';

  @override
  String get transactionHistory => '交易记录';

  @override
  String get noTransactionsFilter => '没有符合过滤条件的交易。';

  @override
  String get searchHint => '搜索备注 / 类别';

  @override
  String get tooltipClearFilter => '清除过滤条件';

  @override
  String get filterAll => '全部';

  @override
  String get filterAllAccounts => '所有账户';

  @override
  String get accountLabel => '账户';

  @override
  String get myAccounts => '我的账户';

  @override
  String get titleBills => '账单';

  @override
  String get tooltipSplitBill => '拆分账单';

  @override
  String get tooltipAddDebt => '添加债务';

  @override
  String get tooltipAddReceivable => '添加应收账款';

  @override
  String get tabDebts => '债务和分期';

  @override
  String get tabReceivables => '应收账款';

  @override
  String get fabDebt => '债务';

  @override
  String get emptyDebtTitle => '没有债务';

  @override
  String get emptyDebtSubtitle => '太棒了！如果你有贷款、信用卡或分期付款，\n请在这里记录以便追踪你的净资产。';

  @override
  String get totalDebtLabel => '总债务';

  @override
  String get monthlyInstallment => '每月分期';

  @override
  String get paidOff => '已付清';

  @override
  String get duePrefix => '到期';

  @override
  String get perMonthSuffix => '/月';

  @override
  String get payButton => '支付';

  @override
  String get fabReceivable => '应收账款';

  @override
  String get emptyReceivableTitle => '还没有应收账款';

  @override
  String get emptyReceivableSubtitle => '记录您的朋友/其他人欠您的钱。\n也可以从分摊账单计算器添加。';

  @override
  String get totalReceivableLabel => '总应收账款';

  @override
  String get peopleCountSuffix => '人';

  @override
  String get loansCountSuffix => '笔借款';

  @override
  String get settled => '已结清';

  @override
  String get remaining => '剩余';

  @override
  String get receiveFrom => '收到来自';

  @override
  String get profileTitle => '个人资料和设置';

  @override
  String get sectionAppearance => '外观';

  @override
  String get themeSystem => '跟随系统';

  @override
  String get themeLight => '浅色';

  @override
  String get themeDark => '深色';

  @override
  String get sectionLanguage => '语言 / Language';

  @override
  String get languageSystem => '跟随系统 (System Default)';

  @override
  String get languageId => 'Indonesia';

  @override
  String get languageEn => 'English';

  @override
  String get languageZh => '中文 (Mandarin)';

  @override
  String get sectionReminders => '提醒';

  @override
  String get reminderTitle => '设备通知';

  @override
  String get reminderSubtitle => '交易记录、储蓄和定期存款到期提醒';

  @override
  String get reminderTimeTitle => '每日提醒时间';

  @override
  String get reminderTimeSubtitle => '每天';

  @override
  String get sectionApp => '应用程序';

  @override
  String get updateTitle => '检查更新';

  @override
  String get updateSubtitle => '检查并安装最新版本';

  @override
  String get sectionAccount => '账户';

  @override
  String get accountName => '姓名';

  @override
  String get changePassword => '更改密码';

  @override
  String get recoveryKey => '恢复密钥';

  @override
  String get recoveryKeySubtitle => '查看/重新生成安全密钥';

  @override
  String get logout => '登出';

  @override
  String get deleteAccount => '删除账户';

  @override
  String get deleteAccountSubtitle => '永久删除账户及所有数据';

  @override
  String get languageDialogTitle => '选择语言';

  @override
  String get tabInvestments => '投资';

  @override
  String get tooltipUpdatePrices => '更新所有价格';

  @override
  String get tooltipStockTrade => '股票交易 (RDN)';

  @override
  String get fabInvestment => '投资';

  @override
  String get snackUpdatingPrices => '正在更新价格...';

  @override
  String get snackNoAutoPrices => '没有自动定价的资产。';

  @override
  String get snackPricesUpdated => '个价格已更新。';

  @override
  String get snackPricesUpdateFailed1 => '个已更新,';

  @override
  String get snackPricesUpdateFailed2 => '个失败, 共';

  @override
  String get emptyInvestmentTitle => '还没有投资';

  @override
  String get emptyInvestmentSubtitle => '添加股票、共同基金、加密货币或黄金\n来跟踪您的投资组合价值。';

  @override
  String get totalPortfolioValue => '投资组合总价值';

  @override
  String get qtyLot => '手';

  @override
  String get qtyUnit => '单位';

  @override
  String get updatedAtLabel => '更新于';

  @override
  String get addInvestment => '添加投资';

  @override
  String get editInvestment => '编辑投资';

  @override
  String get nameLabel => '姓名';

  @override
  String get nameHint => '例如：AAPL，比特币，黄金';

  @override
  String get typeLabel => '类型';

  @override
  String get tickerCryptoLabel => 'CoinGecko ID';

  @override
  String get tickerStockLabel => '股票代码';

  @override
  String get tickerCryptoHint => '例如：bitcoin, ethereum, solana';

  @override
  String get tickerStockHint => '例如：AAPL, TSLA';

  @override
  String get tickerCryptoHelper => '用于自动更新价格（可选）';

  @override
  String get tickerStockHelper => '后端部署后股票自动定价将启用';

  @override
  String get qtyLotLabel => '手数';

  @override
  String get qtyUnitLabel => '单位数';

  @override
  String get qtyLotHint => '例如：5, 10';

  @override
  String get qtyUnitHint => '例如：100, 0.5';

  @override
  String qtyLotHelper(String shares) {
    return '1手 = $shares股';
  }

  @override
  String get buyLotLabel => '买入价 / 股';

  @override
  String get buyUnitLabel => '买入价 / 单位';

  @override
  String get nowLotLabel => '当前价 / 股';

  @override
  String get nowUnitLabel => '当前价 / 单位';

  @override
  String get tooltipFetchPrice => '获取当前价格';

  @override
  String get snackTickerEmpty => '请先填写代码/符号。';

  @override
  String get snackPriceUpdated => '价格已更新：';

  @override
  String get snackFailed => '失败。';

  @override
  String get deleteLabel => '删除';

  @override
  String get saveButton => '保存';

  @override
  String get addButton => '添加';

  @override
  String get invalidNumber => '无效数字';

  @override
  String get tradeStockTitle => '股票交易';

  @override
  String get buyLabel => '买入';

  @override
  String get sellLabel => '卖出';

  @override
  String get snackNoRdn => '请先在账户选项卡中创建“RDN（股票）”账户以进行股票交易。';

  @override
  String get noStockToSell => '还没有股票可卖出。';

  @override
  String get stockDropdownLabel => '股票';

  @override
  String get newStockOption => '+ 新股票';

  @override
  String get stockNameLabel => '股票名称';

  @override
  String get stockNameHint => '例如：AAPL';

  @override
  String get stockCodeLabel => '代码（可选）';

  @override
  String get rdnAccountLabel => 'RDN 账户';

  @override
  String lotQtyHelperSell(String lots) {
    return '拥有 $lots 手';
  }

  @override
  String maxLotError(String lots) {
    return '最大 $lots';
  }

  @override
  String get pricePerShareLabel => '价格/股';

  @override
  String get totalPayLabel => '总支付';

  @override
  String get totalReceiveLabel => '总收入';

  @override
  String get snackBuySuccess => '已记录股票买入。';

  @override
  String get snackSellSuccess => '已记录股票卖出。';

  @override
  String get tabWishlist => '心愿单';

  @override
  String get emptyWishlistTitle => '心愿单为空';

  @override
  String get emptyWishlistSubtitle => '记录您想购买的物品及其价格、\n链接和目标日期。';

  @override
  String get totalTargetBelanja => '总目标';

  @override
  String barangBelumDibeli(String count) {
    return '$count 件物品尚未购买';
  }

  @override
  String get sudahDibeli => '已购买';

  @override
  String get gagalMembukaLink => '无法打开链接。';

  @override
  String get targetDateLabel => '目标日期';

  @override
  String get savingPerMonthSuffix => '/月';

  @override
  String savingProgressLabel(String saved, String total) {
    return '已存 $saved / $total';
  }

  @override
  String savingMonthsRemaining(String months) {
    return ' · 约剩 $months 个月';
  }

  @override
  String get tooltipCatatNabung => '记录存款';

  @override
  String get tooltipBukaLink => '打开链接';

  @override
  String dialogNabungTitle(String name) {
    return '为 $name 存钱';
  }

  @override
  String dialogNabungSisa(String remaining) {
    return '剩余 $remaining';
  }

  @override
  String get dialogNabungJumlah => '存款金额';

  @override
  String get dialogNabungAmbilDari => '从账户扣除';

  @override
  String get dialogNabungTanpaPotong => '不扣除余额';

  @override
  String get cancelButton => '取消';

  @override
  String get recordButton => '记录';

  @override
  String get addWishlist => '添加心愿';

  @override
  String get editWishlist => '编辑心愿';

  @override
  String get itemNameLabel => '物品名称';

  @override
  String get itemNameHint => '例如：iPhone，自行车，笔记本电脑';

  @override
  String get estPriceLabel => '预计价格';

  @override
  String get linkOptionalLabel => '购买链接（可选）';

  @override
  String get priorityLabel => '优先级';

  @override
  String get targetDateOptionalLabel => '目标日期（可选）';

  @override
  String get selectDate => '选择日期';

  @override
  String get savingPlanOptional => '存款计划（可选）';

  @override
  String get savePerMonthLabel => '每月存';

  @override
  String get durationLabel => '期限';

  @override
  String get monthSuffix => '个月';

  @override
  String get calcHelperText => '填写其中一项，另一项将自动计算。';

  @override
  String nabungSelamaHelper(String monthly, String months) {
    return '每月存 $monthly，持续 $months 个月。';
  }

  @override
  String get saveFromAccountLabel => '从账户存钱';

  @override
  String get noneOption => '—';

  @override
  String get reminderDayLabel => '每月提醒日期';

  @override
  String get noReminder => '无';

  @override
  String dateSuffix(String date) {
    return '$date日';
  }

  @override
  String get exportReportTitle => '导出报告';

  @override
  String get exportPeriodLabel => '期间';

  @override
  String get exportTypeFormatLabel => '导出类型和格式';

  @override
  String get exportMonthlyPdf => '月度报告 (PDF)';

  @override
  String get exportMonthlyExcel => '月度报告 (Excel)';

  @override
  String get exportAllExcel => '备份所有数据 (Excel)';

  @override
  String get exportAllExcelSubtitle => '导出所有账户、交易、债务、应收账款、心愿单等。';

  @override
  String get exportNowBtn => '立即导出';

  @override
  String get snackPrepBackup => '正在准备所有数据备份...';

  @override
  String snackPrepMonth(String month) {
    return '正在准备 $month...';
  }

  @override
  String get tabReport => '报告';

  @override
  String get tooltipExport => '导出报告';

  @override
  String get cashFlow6Months => '6个月现金流';

  @override
  String get assetComposition => '资产组成';

  @override
  String get expenseByCategory => '按类别支出';

  @override
  String get reportCashFlowMode => '现金流';

  @override
  String get reportSpendingMode => '消费';

  @override
  String get reportCashFlowHint => '按交易日期统计账户资金进出，包括信用卡还款。';

  @override
  String get reportSpendingHint => '信用卡消费全额计入购买当月。';

  @override
  String get reportSpendingSixMonths => '近6个月消费';

  @override
  String get reportCardPaymentCategory => '信用卡还款';

  @override
  String get reportCardCategoryOptional => '类别（可选）';

  @override
  String get reportSourceLabel => '账户或信用卡';

  @override
  String get reportCardPurchasesSheet => '信用卡消费';

  @override
  String get reportInstallmentsSheet => '分期计划';

  @override
  String get reportPurchaseId => '消费编号';

  @override
  String get reportInstallmentPaidAmount => '已付金额';

  @override
  String get reportInstallmentCharged => '分期金额';

  @override
  String get reportDepositResult => '定期存款净收益';

  @override
  String get summaryIncome => '收入';

  @override
  String get summaryExpense => '支出';

  @override
  String get summaryNet => '净额';

  @override
  String get emptyCashFlow => '暂无现金流显示。';

  @override
  String get pieAssetCash => '现金';

  @override
  String get pieAssetInvestment => '投资';

  @override
  String get pieAssetReceivable => '应收';

  @override
  String get emptyAsset => '暂无资产显示。';

  @override
  String get emptyCategory => '本月无支出。';

  @override
  String get tabMonthlyTx => '月度交易';

  @override
  String get tooltipAddTemplate => '添加模板';

  @override
  String get emptyMonthlyTitle => '还没有月度交易';

  @override
  String get emptyMonthlySubtitle => '设置常规费用（订阅、账单、储蓄），然后\n每个月一次性运行它们。';

  @override
  String runBarIncome(String amount) {
    return '收入 $amount';
  }

  @override
  String runBarExpense(String amount) {
    return '支出 $amount';
  }

  @override
  String runAllBtn(String count) {
    return '全部运行 ($count)';
  }

  @override
  String get confirmRunTitle => '运行月度交易？';

  @override
  String confirmRunContent(String count) {
    return '将创建 $count 笔有效交易，日期为今天。账户余额将更新。';
  }

  @override
  String get confirmRunOk => '运行';

  @override
  String runSuccessWithSkip(String created, String skipped) {
    return '已创建 $created 笔交易，跳过 $skipped 笔（余额不足）。';
  }

  @override
  String runSuccessAll(String created) {
    return '$created 笔月度交易成功运行。';
  }

  @override
  String get addTemplate => '添加模板';

  @override
  String get editTemplate => '编辑模板';

  @override
  String get recurringRecordedThisMonth => '本月已记录';

  @override
  String get recurringPendingThisMonth => '本月待记录';

  @override
  String get recurringNeedsReview => '检查是否已有相符的交易';

  @override
  String get recurringRequiresActiveAccount => '请为此模板选择有效的账户';

  @override
  String get recurringRecordAdditional => '记录额外一笔';

  @override
  String get recurringMatchTransaction => '匹配交易';

  @override
  String get recurringRecordNew => '记录新交易';

  @override
  String get recurringMatched => '交易已关联到周期项目。';

  @override
  String get recurringRecordedSkipped => '已跳过本月已记录的项目。';

  @override
  String get templateNameHint => '例如：Netflix，电费，储蓄';

  @override
  String get templateCategoryHint => '例如：订阅，账单';

  @override
  String get segmentExpense => '支出';

  @override
  String get segmentIncome => '收入';

  @override
  String get segmentTransfer => '转账';

  @override
  String get amountLabel => '金额';

  @override
  String get fromAccountLabel => '资金来源账户';

  @override
  String get toAccountLabel => '到账户';

  @override
  String get errorSelectAccount => '选择目标账户';

  @override
  String get errorSameAccount => '选择不同的账户';

  @override
  String get categoryLabel => '类别';

  @override
  String get addBillItem => '添加项目';

  @override
  String get menuNameLabel => '项目名称';

  @override
  String get menuNameHint => '例如：炒饭';

  @override
  String get priceLabel => '价格';

  @override
  String get qtyLabel => '数量';

  @override
  String get noOtherBillsToSave => '没有其他人的账单需要保存。';

  @override
  String get saveSplitBillTitle => '保存分账';

  @override
  String get friendBillsLabel => '朋友的账单 (作为应收):';

  @override
  String get myShareLabel => '我的份额';

  @override
  String get fundFromAccountLabel => '我从账户垫付';

  @override
  String get expenseFundingSource => '付款来源';

  @override
  String get doNotDeductBalance => '— 不扣除余额';

  @override
  String personLabel(String number) {
    return '第 $number 人';
  }

  @override
  String get totalOutFromAccount => '从账户支出的总额';

  @override
  String get totalReceivableRecorded => '记录的应收总额';

  @override
  String get splitCardTotal => '信用卡消费总额';

  @override
  String get splitCardIncompleteShares => '请填写每位分摊费用的朋友姓名，并确认各人的分摊金额合计等于账单总额。';

  @override
  String splitCardSaved(String amount, String receivables) {
    return '已保存 $amount 的信用卡消费及 $receivables 的应收款项。';
  }

  @override
  String receivableSavedDeducted(String count, String amount) {
    return '已记录 $count 笔应收，余额已扣除 $amount。';
  }

  @override
  String get splitBillNotePrefix => '分账';

  @override
  String receivableSavedOnly(String count) {
    return '已保存 $count 笔应收。';
  }

  @override
  String get tabSplitBill => '分账';

  @override
  String get personLabelOnly => '人';

  @override
  String get splitBillEmptyState => '先添加人，然后输入他们各自的项目。';

  @override
  String get deletePersonTooltip => '移除人员';

  @override
  String get meNotBilledLabel => '我 (不计入应收)';

  @override
  String get itemLabel => '项目';

  @override
  String get sharedItemsLabel => '共享项目 (平分)';

  @override
  String get addSharedItemLabel => '共享项目';

  @override
  String get taxAndDiscountLabel => '税费、附加费和折扣';

  @override
  String get ppnLabel => '税';

  @override
  String get serviceChargeLabel => '服务费';

  @override
  String get discountLabel => '折扣';

  @override
  String get additionalFeesLabel => '附加费用';

  @override
  String get percentageLabel => '百分比';

  @override
  String get nominalLabel => '金额';

  @override
  String get splitDiscountEvenlyLabel => '平分折扣';

  @override
  String get discountEvenlyDesc => '每个人获得相同的折扣';

  @override
  String get discountProportionalDesc => '折扣按订单金额成比例';

  @override
  String get detailsLabel => '详情';

  @override
  String get subtotalLabel => '小计';

  @override
  String get totalLabel => '总计';

  @override
  String get billPerPersonLabel => '每人账单';

  @override
  String get unnamedLabel => '(未命名)';

  @override
  String get saveToReceivablesBtn => '保存为应收账款';

  @override
  String get splitBillShare => '分享';

  @override
  String get splitBillCopied => '分账详情已复制。';

  @override
  String get splitBillShareFailed => '无法分享分账详情。';

  @override
  String get createAccountSubtitle => '创建新账户';

  @override
  String get loginSubtitle => '登录您的账户';

  @override
  String get registerButton => '注册';

  @override
  String get loginButton => '登录';

  @override
  String get orDividerLabel => '或';

  @override
  String get loginWithGoogleBtn => '使用谷歌登录';

  @override
  String get alreadyHaveAccountBtn => '已经有账户了？登录';

  @override
  String get dontHaveAccountBtn => '还没有账户？注册';

  @override
  String get emailLabel => '电子邮件';

  @override
  String get emailRequired => '电子邮件必填';

  @override
  String get emailInvalid => '电子邮件格式无效';

  @override
  String get passwordLabel => '密码';

  @override
  String get passwordRequired => '密码必填';

  @override
  String get passwordMinLen => '至少 6 个字符';

  @override
  String get nameRequired => '姓名必填';

  @override
  String get passwordConfirmLabel => '确认密码';

  @override
  String get requiredField => '必填字段';

  @override
  String get passwordNotMatch => '密码不匹配';

  @override
  String get completeAccountTitle => '完善账户';

  @override
  String completeAccountDesc(String email) {
    return '您已使用 $email 登录。创建一个密码以完成注册。之后，您可以使用您的电子邮件和密码登录。';
  }

  @override
  String get saveAndContinueBtn => '保存并继续';

  @override
  String get logoutButton => '登出';

  @override
  String get wrongPassword => '密码错误。';

  @override
  String get invalidRecoveryKey => '恢复密钥无效。';

  @override
  String get unlockDataTitle => '解锁数据';

  @override
  String get unlockRecoveryDesc => '输入您的恢复密钥和新密码以解锁此设备上的数据。';

  @override
  String get unlockPasswordDesc => '输入您的密码以解锁此设备上的数据。每台设备仅需一次。';

  @override
  String get unlockBtn => '解锁';

  @override
  String get forgotPasswordBtn => '忘记密码？';

  @override
  String get recoveryKeyLabel => '恢复密钥';

  @override
  String get recoveryKeyHint => 'XXXX-XXXX-XXXX-...';

  @override
  String get newPasswordLabel => '新密码';

  @override
  String get confirmNewPasswordLabel => '确认新密码';

  @override
  String get unlockAndChangePassBtn => '解锁并更改密码';

  @override
  String get rememberPasswordBtn => '我记得我的密码';

  @override
  String get upgradeSecurityTitle => '升级数据安全';

  @override
  String get upgradeSecurityDesc =>
      '您的财务数据现在将在保存到云端之前被加密 — 甚至项目所有者也无法读取它。输入您的密码以开始。';

  @override
  String get currentPasswordLabel => '当前密码';

  @override
  String get startEncryptionBtn => '开始加密';

  @override
  String get saveRecoveryKeyTitle => '保存恢复密钥';

  @override
  String get saveRecoveryKeyDesc =>
      '这是您忘记密码时解锁数据的唯一方法。我们不存储它。请复制并保存在安全的地方（例如密码管理器）。如果没有它和您的密码，您的数据将无法恢复。';

  @override
  String get recoveryKeyCopied => '密钥已复制。';

  @override
  String get copyKeyBtn => '复制密钥';

  @override
  String get iHaveSavedItBtn => '我已保存';

  @override
  String get addAccountFirst => '请先在“账户”选项卡中添加一个账户。';

  @override
  String payDebtTitle(String name) {
    return '支付 $name';
  }

  @override
  String debtRemainingLabel(String amount) {
    return '剩余债务: $amount';
  }

  @override
  String get payAmountLabel => '支付金额';

  @override
  String balanceHelper(String name, String amount) {
    return '$name 余额: $amount';
  }

  @override
  String exceedsDebtRemaining(String amount) {
    return '超过剩余债务 ($amount)';
  }

  @override
  String exceedsBalance(String amount) {
    return '超过余额 ($amount)';
  }

  @override
  String get payFromLabel => '支付自';

  @override
  String get payNowBtn => '立即支付';

  @override
  String paymentRecorded(String amount) {
    return '已记录 $amount 的付款。';
  }

  @override
  String get editDebtTitle => '编辑债务';

  @override
  String get addDebtTitle => '添加债务';

  @override
  String get debtNameHint => '例如：抵押贷款，信用卡';

  @override
  String get debtRemainingInputLabel => '剩余债务';

  @override
  String get monthlyPaymentOptional => '月供（可选）';

  @override
  String get dueDateOptional => '到期日（可选）';

  @override
  String get selectDateBtn => '选择日期';

  @override
  String collectFromTitle(String name) {
    return '收到来自 $name';
  }

  @override
  String totalOutstanding(String amount) {
    return '剩余总额: $amount';
  }

  @override
  String loanCount(int count) {
    return '$count 笔贷款';
  }

  @override
  String get fifoPaymentNote => '付款将优先结清最早的贷款。';

  @override
  String get amountReceivedLabel => '收到金额';

  @override
  String exceedsTotalOutstanding(String amount) {
    return '超过剩余总额 ($amount)';
  }

  @override
  String get receiveIntoLabel => '存入';

  @override
  String get receiveNowBtn => '立即接收';

  @override
  String receivedAmount(String amount) {
    return '已收到 $amount。';
  }

  @override
  String get editReceivableTitle => '编辑应收账款';

  @override
  String get addReceivableTitle => '添加应收账款';

  @override
  String get personNameLabel => '人员姓名';

  @override
  String get personNameHint => '例如：张三';

  @override
  String get receivableAmountLabel => '应收金额';

  @override
  String get noteOptional => '备注（可选）';

  @override
  String get noteReceivableHint => '例如：在 X 餐厅的晚餐';

  @override
  String get fundNowTitle => '我现在资助';

  @override
  String get fundNowSubtitle => '资金将从我的账户中扣除';

  @override
  String get reminderActiveDesc => '提醒已激活。在下方设置时间。';

  @override
  String get reminderNoPermission => '通知权限被拒绝。请在手机设置中启用。';

  @override
  String get reminderDisabled => '提醒已关闭。';

  @override
  String get reminderSaveFailed => '无法保存提醒设置，请重试。';

  @override
  String get depositReminderTitle => '定期存款已到期';

  @override
  String depositReminderBody(String name) {
    return '$name 已到期。请在资产中查看兑付记录。';
  }

  @override
  String reminderDailySetTo(String time) {
    return '每日提醒设置为 $time。';
  }

  @override
  String get dailyReminderTime => '每日提醒时间';

  @override
  String dailyReminderDesc(String time) {
    return '每天 $time';
  }

  @override
  String get alreadyLatestVersion => '您已使用最新版本。';

  @override
  String get autoUpdateAndroidOnly => '自动更新仅在 Android 上可用。';

  @override
  String get updateCheckFailed => '检查更新失败。请检查网络连接。';

  @override
  String get updateCheck => '检查更新';

  @override
  String get updateCheckDesc => '检查并安装最新版本';

  @override
  String get updateInvalidApk => '此 APK 与 MoneyWork 发布版本不匹配。请重新下载。';

  @override
  String get updateDownloadFailed => '无法下载更新。请检查网络连接后重试。';

  @override
  String get installUpdateAgain => '重新安装';

  @override
  String get webUpdateCheckDesc => '检查是否有新版 MoneyWork 网页应用';

  @override
  String webUpdateCurrent(String version) {
    return '网页版 $version';
  }

  @override
  String get webUpdateWaitForSync => '请等待数据同步完成后再重新加载。';

  @override
  String get webUpdateReloadConfirm => '重新加载可使用最新版本。请先保存正在编辑的记录。';

  @override
  String get webUpdateReload => '重新加载';

  @override
  String get renameTitle => '更改名称';

  @override
  String get passwordChanged => '密码修改成功。';

  @override
  String get deleteAccountTitle => '删除账户？';

  @override
  String get deleteAccountPending => '账户删除尚未完成';

  @override
  String get deleteAccountPendingHint => '请输入 MoneyWork 密码以继续删除数据和账户。';

  @override
  String get deleteAccountRetryError => '删除尚未完成，请联网后重试。';

  @override
  String get resumeAccountDeletion => '继续删除';

  @override
  String get deletePermanently => '永久删除';

  @override
  String recoveryKeyCreateFailed(String error) {
    return '创建恢复密钥失败：$error';
  }

  @override
  String get recoveryKeyNew => '新恢复密钥';

  @override
  String get copy => '复制';

  @override
  String get done => '完成';

  @override
  String get recoveryKeyNewDesc => '出于安全原因，系统不会保存您的旧恢复密钥。我们将为您创建一个新的恢复密钥。';

  @override
  String get updateMandatory => '必须安装此更新。';

  @override
  String downloading(String pct) {
    return '下载中... $pct%';
  }

  @override
  String get skip => '跳过';

  @override
  String get editAccount => '编辑账户';

  @override
  String get accountNameHint => '例如：工商银行，支付宝，钱包';

  @override
  String get accountNumber => '账号';

  @override
  String get initialBalance => '初始余额';

  @override
  String get balance => '余额';

  @override
  String get editTx => '编辑交易';

  @override
  String get noteOptionalTx => '备注（可选）';

  @override
  String get date => '日期';

  @override
  String get adminFeeOptional => '转账费（可选）';

  @override
  String get invalidAmount => '请输入有效金额';

  @override
  String get invalidAdminFee => '请输入有效管理费';

  @override
  String get adminFeeDesc => '收款人收到全额；管理费从源账户扣除';

  @override
  String totalOut(String amount) {
    return '源账户总支出：$amount';
  }

  @override
  String get priorityLow => '低';

  @override
  String get priorityMedium => '中';

  @override
  String get priorityHigh => '高';

  @override
  String get noTxTodayTitle => '今天没有交易';

  @override
  String get noTxTodayDesc => '记录您的收入或支出，掌握财务状况。';

  @override
  String get salarySaveTitle => '发工资了？存点钱吧';

  @override
  String salarySaveDesc(String names) {
    return '别忘了为以下目标存钱：$names。';
  }

  @override
  String timeToSaveTitle(String name) {
    return '该存钱了：$name';
  }

  @override
  String timeToSaveDescAmount(String amount) {
    return '这个月存 $amount。';
  }

  @override
  String get timeToSaveDescGeneral => '为这个目标存点资金吧。';

  @override
  String reportTitle(String periodName) {
    return 'MoneyWork 交易报告 - $periodName';
  }

  @override
  String reportPrintedOn(String date) {
    return '打印日期：$date';
  }

  @override
  String get reportCashflowSummary => '现金流摘要';

  @override
  String reportIncome(String amount) {
    return '收入：$amount';
  }

  @override
  String reportExpense(String amount) {
    return '支出：$amount';
  }

  @override
  String reportNet(String amount) {
    return '净余额：$amount';
  }

  @override
  String get reportExpenseByCategory => '按类别支出';

  @override
  String get reportTxDetail => '交易明细';

  @override
  String get reportLegendOut => '支出';

  @override
  String get reportLegendIn => '收入';

  @override
  String get reportType => '类型';

  @override
  String get reportDate => '日期';

  @override
  String get reportAmount => '金额';

  @override
  String get notifSaveTime => '存钱时间 💰';

  @override
  String notifSaveAmount(String amount, String name) {
    return '为 $name 存入 $amount。';
  }

  @override
  String notifSaveGeneral(String name) {
    return '是时候为 $name 存钱了。';
  }

  @override
  String get accountTypeCash => '现金';

  @override
  String get accountTypeBank => '银行';

  @override
  String get accountTypeEwallet => '电子钱包';

  @override
  String get accountTypeRdn => 'RDN（股票）';

  @override
  String get debtTypeLoan => '贷款';

  @override
  String get debtTypeCreditCard => '信用卡';

  @override
  String get debtTypeInstallment => '分期付款';

  @override
  String get debtTypeOther => '其他';

  @override
  String get invTypeStock => '股票';

  @override
  String get invTypeMutualFund => '共同基金';

  @override
  String get invTypeCrypto => '加密货币';

  @override
  String get invTypeGold => '黄金';

  @override
  String get invTypeOther => '其他';

  @override
  String get salaryAllocateTitle => '是时候安排本月预算了';

  @override
  String get salaryAllocateDesc => '工资到了，快分配到各个账户和支出项目吧。';

  @override
  String get highExpenseTitle => '每日支出较高';

  @override
  String highExpenseDesc(String avg) {
    return '本月平均每天 $avg。试着控制一下吧。';
  }

  @override
  String get editAccountTitle => '编辑账户';

  @override
  String get deleteTransactionWarning => '账户余额将相应调整。此操作无法撤销。';

  @override
  String get deleteHistoryOnlyTransactionWarning => '此交易将从记录中删除，账户余额保持不变。';

  @override
  String get deleteWishContributionWarning => '账户余额和愿望清单进度将相应调整。';

  @override
  String get deleteLegacyWishContributionHint => '如果这笔历史交易是愿望清单储蓄，请选择要减少进度的项目。';

  @override
  String get deleteLegacyWishOnlyTransaction => '仅删除交易';

  @override
  String get deleteAccountWarning => '此空账户将被永久删除。';

  @override
  String get archiveAccount => '归档账户';

  @override
  String get archiveAccountRequiresZero => '账户余额必须为 Rp0 才能归档。';

  @override
  String get archiveAccountConfirm => '可在归档中查看账户历史记录。重新启用账户后可记录新交易。';

  @override
  String get archivedAccountRecurring => '以下定期交易将暂停。如有需要，可在定期交易页面重新启用。';

  @override
  String get archivedAccounts => '已归档账户';

  @override
  String get archivedAccountStatus => '账户已归档';

  @override
  String get reactivateAccount => '重新启用账户';

  @override
  String get reactivateAccountToEditTransaction => '请先重新启用相关账户，再修改其历史记录。';

  @override
  String get labelAccountName => '账户名称';

  @override
  String get hintAccountName => '例如 招商银行、支付宝、现金';

  @override
  String get validationRequired => '必填';

  @override
  String get labelAccountType => '类型';

  @override
  String get labelEwalletNumber => '手机号 / 电子钱包账号';

  @override
  String get labelBankNumber => '银行卡号';

  @override
  String get hintOptional => '可选';

  @override
  String get labelBalance => '余额';

  @override
  String get labelInitialBalance => '初始余额';

  @override
  String get validationInvalidNumber => '数字无效';

  @override
  String get recordTransactionTitle => '记录交易';

  @override
  String get labelAmount => '金额';

  @override
  String helperBalance(String name, String balance) {
    return '$name 余额：$balance';
  }

  @override
  String get validationInvalidAmount => '请输入有效金额';

  @override
  String validationExceedBalance(String balance) {
    return '超过余额 ($balance)';
  }

  @override
  String get labelFromAccount => '从账户';

  @override
  String get labelToAccount => '到账户';

  @override
  String get validationSelectDest => '请选择目标账户';

  @override
  String get validationDiffAccount => '请选择不同的账户';

  @override
  String get adminFeeSubtitle => '从源账户扣除，单独记录';

  @override
  String get labelAdminFee => '手续费';

  @override
  String get helperAdminFee => '目标账户收到全额；手续费从源账户扣除';

  @override
  String get validationAdminFee => '请输入有效的手续费';

  @override
  String get labelCategory => '类别';

  @override
  String get hintCategory => '例如 餐饮、工资、交通';

  @override
  String get labelNote => '备注（可选）';

  @override
  String get labelDate => '日期';

  @override
  String get updateAvailable => '有可用更新';

  @override
  String updateVersion(String version) {
    return '更新 $version';
  }

  @override
  String get updateDefaultNotes => '新版本已发布。';

  @override
  String get updateBtn => '更新';

  @override
  String get retryBtn => '重试';

  @override
  String get excelHeaderDate => '日期';

  @override
  String get excelHeaderType => '类型';

  @override
  String get excelHeaderCategory => '类别';

  @override
  String get excelHeaderAmount => '金额';

  @override
  String get excelHeaderAccount => '账户';

  @override
  String get excelHeaderNote => '备注';

  @override
  String reportPrintedAt(String date) {
    return '打印日期：$date';
  }

  @override
  String get legendIncome => '收入';

  @override
  String get legendExpense => '支出';

  @override
  String get noTransactionPeriod => '该时间段无交易记录。';

  @override
  String shareReportText(String period) {
    return 'MoneyWork 交易报告 $period';
  }

  @override
  String get excelHeaderBalance => '余额';

  @override
  String get excelHeaderBankNo => '账号';

  @override
  String get excelHeaderCreatedAt => '创建日期';

  @override
  String get excelHeaderLender => '债权人（名称）';

  @override
  String get excelHeaderDebtRemaining => '剩余债务';

  @override
  String get excelHeaderMonthlyPayment => '月供';

  @override
  String get excelHeaderDueDate => '到期日';

  @override
  String get excelHeaderBorrower => '借款人（名称）';

  @override
  String get excelHeaderRecNote => '标题/备注';

  @override
  String get excelHeaderRecRemaining => '剩余应收';

  @override
  String get excelHeaderAssetName => '资产名称';

  @override
  String get excelHeaderTicker => '代码';

  @override
  String get excelHeaderQuantity => '数量';

  @override
  String get excelHeaderBuyPrice => '买入价';

  @override
  String get excelHeaderCurrentPrice => '当前价';

  @override
  String get excelHeaderTotalCost => '总成本';

  @override
  String get excelHeaderTotalMarket => '总市值';

  @override
  String get excelHeaderReturn => '收益率 (%)';

  @override
  String get excelHeaderItemName => '物品名称';

  @override
  String get excelHeaderTargetPrice => '目标价格';

  @override
  String get excelHeaderSaved => '已存';

  @override
  String get excelHeaderPriority => '优先级';

  @override
  String get excelHeaderStatus => '状态';

  @override
  String get excelHeaderTargetDate => '目标日期';

  @override
  String get statusPurchased => '已购买';

  @override
  String get statusNotPurchased => '未购买';

  @override
  String get excelHeaderLabel => '标签';

  @override
  String get excelHeaderNominal => '金额';

  @override
  String get excelHeaderActiveStatus => '启用状态';

  @override
  String get statusActive => '启用';

  @override
  String get statusInactive => '停用';

  @override
  String shareBackupText(String date) {
    return 'MoneyWork 全部数据备份 ($date)';
  }

  @override
  String get excelSheetAccounts => '账户';

  @override
  String get excelSheetTransactions => '交易';

  @override
  String get excelSheetDebts => '债务';

  @override
  String get excelSheetReceivables => '应收';

  @override
  String get excelSheetInvestments => '投资';

  @override
  String get excelSheetRecurring => '定期';

  @override
  String get priceErrNoTicker => '请先填写代码/符号。';

  @override
  String get priceErrUnsupported => '此类型暂不支持自动定价。';

  @override
  String get priceErrFetch => '获取价格失败。请检查网络连接。';

  @override
  String priceErrServer(int code) {
    return 'CoinGecko 服务器错误 ($code)。';
  }

  @override
  String priceErrNotFound(String id) {
    return '在 CoinGecko 上未找到代码 \"$id\"。';
  }

  @override
  String get priceErrStockNotReady => '股票自动定价尚未启用（后端未部署）。';

  @override
  String priceErrStockServer(int code) {
    return '股票价格服务器错误 ($code)。';
  }

  @override
  String priceErrStockNotFound(String code) {
    return '未找到股票代码 \"$code\"。';
  }

  @override
  String get categoryOther => '其他';

  @override
  String errorLoadSession(String error) {
    return '加载会话失败：$error';
  }

  @override
  String errorLoadSecurity(String error) {
    return '加载安全状态失败：$error';
  }

  @override
  String get notifDailyTitle => '记录今天的交易';

  @override
  String get notifDailyBody => '别忘了在 MoneyWork 中记录你的收支。';

  @override
  String get notifSaveTitle => '该存钱啦 💰';

  @override
  String get receiptReview => '账单审核';

  @override
  String get receiptVerified => '✅ 总计匹配 — 数据已就绪';

  @override
  String get receiptMismatch => '⚠️ 总计不匹配 — 请检查下方数字';

  @override
  String get receiptItemName => '商品名称';

  @override
  String get receiptQty => '数量';

  @override
  String get receiptUnitPrice => '单价';

  @override
  String get receiptServiceCharge => '服务费';

  @override
  String get receiptTax => '税';

  @override
  String get receiptDiscount => '折扣';

  @override
  String get receiptGrandTotalPaper => '总计（纸面）';

  @override
  String get receiptGrandTotalCalc => '总计（计算）';

  @override
  String get receiptSaveAsTransaction => '保存为交易';

  @override
  String get receiptFundingTitle => '收据的付款来源';

  @override
  String get receiptNoFundingSources => '添加现金账户、银行账户、电子钱包或信用卡以保存这张收据。';

  @override
  String get receiptSplitBill => '分账';

  @override
  String get receiptScanning => '正在扫描账单...';

  @override
  String get receiptScanFailed => '扫描账单失败';

  @override
  String get scanFromCamera => '相机';

  @override
  String get scanFromGallery => '相册';

  @override
  String get scanChooseSource => '选择照片来源';

  @override
  String get assignItemsTitle => '分配商品';

  @override
  String get howManyPeople => '有多少人参与分账？';

  @override
  String get nextStep => '下一步';

  @override
  String get enterNames => '输入每个人的姓名';

  @override
  String personNumber(int number) {
    return '第 $number 个人';
  }

  @override
  String selectItemsFor(String name) {
    return '选择 $name 的商品';
  }

  @override
  String get calculateSplit => '计算分账';

  @override
  String get editTransactionTitle => '编辑交易';

  @override
  String get assetsTitle => '资产';

  @override
  String get myAssetsTitle => '我的资产';

  @override
  String get financeTools => '财务工具';

  @override
  String get welcomeBack => '欢迎回来';

  @override
  String greeting(String name) {
    return '你好，$name。';
  }

  @override
  String get personalFinance => '个人财务空间';

  @override
  String get reorderAssets => '调整顺序';

  @override
  String get assetOrderHint => '拖动手柄或使用上下箭头。';

  @override
  String get saveAssetOrder => '保存顺序';

  @override
  String get moveAssetUp => '上移资产';

  @override
  String get moveAssetDown => '下移资产';

  @override
  String get manualAssetOrder => '自定义顺序';

  @override
  String get assetOrderSaved => '资产顺序已更新。请查看同步状态。';

  @override
  String get assetOrderChanged => '其他设备已更改顺序。请关闭并重新打开排序界面。';

  @override
  String get viewAll => '查看全部';

  @override
  String get scanReceiptAction => '扫描收据';

  @override
  String get importStatementAction => '导入 PDF';

  @override
  String get portfolioCost => '投资成本';

  @override
  String get marketValue => '市值';

  @override
  String get profitLoss => '盈亏';

  @override
  String get assetName => '资产';

  @override
  String get orderLabel => '顺序';

  @override
  String get accountsBalance => '账户余额';

  @override
  String get forecastTitle => '现金流预测';

  @override
  String get forecastIntro => '根据定期交易和到期债务预测未来 30 天余额。';

  @override
  String get hideBalances => '隐藏金额';

  @override
  String get showBalances => '显示金额';

  @override
  String get assetDistribution => '投资构成';

  @override
  String get assetOrderSyncHint => '顺序保存到云端后会同步到其他设备。';

  @override
  String get reorderAccounts => '调整账户顺序';

  @override
  String get accountOrderHint => '拖动手柄或使用上下箭头。';

  @override
  String get saveAccountOrder => '保存顺序';

  @override
  String get moveAccountUp => '上移账户';

  @override
  String get moveAccountDown => '下移账户';

  @override
  String get accountOrderSaved => '账户顺序已更新。请查看同步状态。';

  @override
  String get accountOrderChanged => '其他设备已更改账户顺序。请关闭并重新打开排序界面。';

  @override
  String get accountOrderSyncHint => '此顺序用于账户列表和交易账户选项，保存到云端后同步。';

  @override
  String get transactionMoreDetails => '备注与日期';

  @override
  String get transactionSummary => '交易摘要';

  @override
  String get transactionEditHint => '为保持余额准确，金额、账户及日期已锁定。您可修改分类和备注。';

  @override
  String get transactionNoAccounts => '请先添加账户再记录交易。';

  @override
  String get transactionNeedDestination => '请添加另一个账户以记录转账。';

  @override
  String get transactionSaveFailed => '交易尚未保存，请重试。';

  @override
  String get focusAssetDetailsTitle => '资产详情';

  @override
  String get focusAssetMissing => '此资产已删除或不可用。';

  @override
  String get focusAssetValueHint => '市值按数量 × 当前价格计算。';

  @override
  String get focusAccountBalance => '账户余额';

  @override
  String get focusAccountBalanceHint => '银行、现金及电子钱包余额合计';

  @override
  String get focusThisMonth => '本月现金流';

  @override
  String get focusMonthNet => '本月净现金流';

  @override
  String get focusNetWorthHint => '余额 + 投资 + 应收款 − 债务';

  @override
  String get focusToolsShort => '工具';

  @override
  String get focusAccountDetails => '账户详情';

  @override
  String get focusAccountMissing => '此账户已删除或不可用。';

  @override
  String get focusRecordHere => '在此账户记录';

  @override
  String get focusAppearance => '外观';

  @override
  String get focusDeviceSaved => '已保存到此设备';

  @override
  String get focusDevicePending => '已保存到此设备 · 等待同步';

  @override
  String get focusCloudSaved => '已同步';

  @override
  String get focusSyncFailed => '同步尚未完成';

  @override
  String get focusSyncHint => '更改仍保存在此设备。联网后请重试同步。';

  @override
  String get focusLoadFailed => '无法加载数据，请联网后重试。';

  @override
  String get focusConflict => '其他设备更改了此数据。加载云端版本前请先检查。';

  @override
  String get focusLocalMode => '本地模式 · 已保存到此设备';

  @override
  String get focusReviewSource => '查看原始文件';

  @override
  String get focusReviewBeforeSave => '保存前请核对';

  @override
  String get focusScanRetryHint => '无法识别收据，照片仍可用于重试。';

  @override
  String get focusReviewDifference => '与原始文件的差额';

  @override
  String get focusAccountSaveFailed => '账户更改尚未保存，请重试。';

  @override
  String get focusAccountBalanceChanged => '表单打开期间账户余额已发生变化。修改余额前请重新打开表单。';

  @override
  String get quickActionExpense => '记录支出';

  @override
  String get quickActionIncome => '记录收入';

  @override
  String get institutionLogo => '银行或电子钱包标志';

  @override
  String get institutionAuto => '按名称自动识别';

  @override
  String get institutionGeneric => '默认图标';

  @override
  String get creditCards => '信用卡';

  @override
  String get creditAdd => '添加信用卡';

  @override
  String get creditEmpty => '添加信用卡以记录消费并估算账单。';

  @override
  String get creditSetup => '设置信用卡';

  @override
  String get creditSetupHint => '已有未偿债务将作为信用卡期初余额。';

  @override
  String get creditName => '信用卡名称';

  @override
  String get creditLimit => '信用额度';

  @override
  String get creditAvailable => '可用额度';

  @override
  String get creditOutstanding => '未偿总额';

  @override
  String get creditOverpayment => '溢缴款';

  @override
  String get creditClosingDay => '账单日（1–31）';

  @override
  String get creditDueDay => '还款日（1–31）';

  @override
  String get creditOpening => '期初欠款';

  @override
  String get creditSettingsHint => '还款日早于或等于账单日时，账单在次月到期。';

  @override
  String get creditEstimate => '预计应还金额';

  @override
  String get creditCycle => '账单明细';

  @override
  String get creditCarryover => '以前月份未付款';

  @override
  String get creditClosing => '出账';

  @override
  String get creditDue => '到期';

  @override
  String get creditNoLines => '本月暂无账单明细。';

  @override
  String get creditPurchase => '记录消费';

  @override
  String get creditPurchaseEdit => '编辑消费';

  @override
  String get creditPurchaseActions => '管理消费';

  @override
  String get creditMerchant => '商户或说明';

  @override
  String get creditPurchaseDate => '消费日期';

  @override
  String get creditHistory => '消费记录';

  @override
  String get creditNoPurchases => '此账单月暂无消费或分期。';

  @override
  String get creditInstallmentRemaining => '本期剩余';

  @override
  String get creditPayments => '还款记录';

  @override
  String get creditPaymentActions => '管理还款';

  @override
  String get creditPaymentEdit => '编辑还款';

  @override
  String get creditPaymentDelete => '删除此还款记录？';

  @override
  String get creditPaymentDeleteHint => '账户余额和未偿账单将重新计算。';

  @override
  String get creditRecordPayment => '记录还款';

  @override
  String get creditConvert => '转为分期';

  @override
  String get creditEditPlan => '编辑分期';

  @override
  String get creditPlanMonths => '分期期数（2–60）';

  @override
  String get creditPlanFee => '费用和利息总额';

  @override
  String get creditFirstBill => '首期账单月份';

  @override
  String get creditPlanHint => '输入银行批准的期数和总费用，MoneyWork 会记录还款计划。';

  @override
  String get creditPaidPlanHint =>
      '已记录的还款会保留。无法继续对应原分期的还款会转为信用卡普通还款，并重新计算账单和还款进度。';

  @override
  String get creditPlanTotal => '分期计划总额';

  @override
  String get creditInstallment => '分期';

  @override
  String get creditResetPlan => '取消分期计划';

  @override
  String get creditPartPaid => '已部分或全部还清';

  @override
  String get creditPaidEditHint => '还款后仍可修改消费说明和所用信用卡。';

  @override
  String get creditDeletePurchase => '删除此消费记录？';

  @override
  String get creditDeletePurchaseHint => '此消费及其分期计划（如有）将被删除，账单和可用额度将重新计算。';

  @override
  String get creditDeletePaidPurchaseHint =>
      '还款记录会保留在此信用卡组。超出剩余欠款的部分将用于抵扣后续账单。';

  @override
  String get creditDeleteSplitPurchaseHint => '撤销已记录的还款后，关联的分账应收款也会被删除。';

  @override
  String get creditGroupSplitReceivableHint => '此额度组的分账应收款仍保留在应收款中。';

  @override
  String get creditHistoryChanged => '交易已更改。请重新打开以查看最新信息。';

  @override
  String get creditDeleteCard => '删除此信用卡？';

  @override
  String get creditSaveError => '信用卡更改未保存，请重试。';

  @override
  String get creditPreviousMonth => '上个月';

  @override
  String get creditNextMonth => '下个月';

  @override
  String get creditThisMonth => '本月';

  @override
  String get creditNewGroup => '新建共享额度组';

  @override
  String get creditGroup => '共享额度组';

  @override
  String get creditGroupEdit => '编辑共享额度组';

  @override
  String get creditGroupName => '组名，例如 BCA';

  @override
  String get creditGroupHint => '共享额度和账单的信用卡请选择同一组。';

  @override
  String get creditSharedLimit => '共享额度';

  @override
  String get creditSharedAvailable => '共享可用额度';

  @override
  String get creditGroupDetails => '查看组账单';

  @override
  String get creditNoGroupCards => '添加实体卡以按卡分别查看消费记录。';

  @override
  String get creditEditPhysical => '编辑信用卡';

  @override
  String get creditCardDesign => '卡面样式';

  @override
  String get creditCardSlate => '深灰色';

  @override
  String get creditCardEmerald => '绿色';

  @override
  String get creditLastFour => '末四位数字（选填）';

  @override
  String get creditChoosePhysical => '使用的信用卡';

  @override
  String get creditAssignPhysical => '选择或更改信用卡';

  @override
  String get creditUnassigned => '尚未指定信用卡';

  @override
  String get creditCardOutstanding => '此卡未偿消费';

  @override
  String get creditDeleteGroup => '删除此额度组？';

  @override
  String get creditGroupDeleteAction => '删除额度组';

  @override
  String get creditGroupDeleteDescription => '此额度组中的所有卡片和已记录的期初余额也将被删除。';

  @override
  String get creditGroupDeleteHistoryHint =>
      '此额度组的消费记录和分期计划将被删除。已记录的还款仍会作为支出保留在原账户中。';

  @override
  String get creditGroupDeleteOutstandingHint => '此额度组的未偿账单也会从 MoneyWork 中移除。';

  @override
  String get creditCardSearch => '搜索银行或信用卡名称';

  @override
  String get creditCardNoResults => '未找到信用卡样式。';

  @override
  String get depositType => '定期存款';

  @override
  String get depositPrincipal => '存款本金';

  @override
  String get depositRate => '年利率';

  @override
  String get depositTaxRate => '利息税率';

  @override
  String get depositStart => '存入日期';

  @override
  String get depositMaturity => '到期日期';

  @override
  String get depositGross => '累计税前利息';

  @override
  String get depositTax => '累计利息税';

  @override
  String get depositNet => '累计税后利息';

  @override
  String get depositPayout => '预计到期兑付金额';

  @override
  String get depositValue => '今日估值';

  @override
  String get depositTaxHint => '可按银行实际代扣税率调整。';

  @override
  String get depositEstimateHint => '按实际日历天数 ÷ 365 估算税后单利，到期后停止计息。';

  @override
  String get depositRenewalMode => '续存方式';

  @override
  String get depositManualMode => '手动';

  @override
  String get depositNonAroHint => '到期后本金和税后利息到账。';

  @override
  String get depositAroHint => '本金自动续存，税后利息汇入收款账户。';

  @override
  String get depositAroPlusHint => '自动续存时税后利息计入下一期本金。';

  @override
  String get depositAutoRecordHint => 'MoneyWork 在应用运行时记录估算金额。请按银行规定设置利率和税率。';

  @override
  String get depositRenewalTenor => '续存期限（月）';

  @override
  String get depositInterestTiming => '付息方式';

  @override
  String get depositInterestMonthly => '每月付息（BCA）';

  @override
  String get depositInterestAtMaturity => '到期付息（blu）';

  @override
  String get depositPickPayoutAccount => '请选择一个有效的收款账户。';

  @override
  String get depositAutoAccountNeeded => '请选择有效的收款账户以继续自动记录。';

  @override
  String get depositAutoPending => '预定日期已到，仍待记录。请检查账户交易与同步状态。';

  @override
  String get depositChangePayoutAccount => '更改收款账户';

  @override
  String get depositNextInterestDate => '下次付息日期';

  @override
  String get depositNextPrincipal => '预计下期本金';

  @override
  String get depositNextInterest => '预计下次税后利息';

  @override
  String get depositHistory => '存款记录';

  @override
  String get depositRenewedEvent => '已续存';

  @override
  String get depositInterestEvent => '已付息';

  @override
  String get depositRecordedPayout => '已记录兑付（估算）';

  @override
  String get depositAutoEstimateTag => '按估算记录';

  @override
  String get depositCorrectReceipt => '更正到账金额';

  @override
  String get depositAutoUndoHint => '撤销后将改为手动记录，以免重复记账。';

  @override
  String get tradeBrokerFee => '券商费用';

  @override
  String get tradeGrossAmount => '成交总额';

  @override
  String get investmentRealizedResult => '已实现盈亏';

  @override
  String get redeemDeposit => '赎回定期存款';

  @override
  String get redeemedDeposits => '定期存款赎回记录';

  @override
  String get depositActualPayout => '实际到账金额';

  @override
  String get depositPayoutDate => '赎回日期';

  @override
  String get depositEarlyInterestLabel => '提前赎回利息';

  @override
  String get depositEarlyInterestPaid => '支付利息';

  @override
  String get depositEarlyInterestUnpaid => '不支付利息';

  @override
  String get depositLatestPlacementPrincipal => '最近一期存入的本金';

  @override
  String get depositPayoutAccount => '收款账户';

  @override
  String get depositCreatePayout => '记录新赎回';

  @override
  String get depositLinkPayout => '关联历史交易';

  @override
  String get depositNewPayoutHint => '款项计入收款账户。该存款将从活跃资产中移除。';

  @override
  String get depositLinkedPayoutHint => '赎回关联已有交易。账户余额保持不变。';

  @override
  String get depositUndoPayout => '撤销赎回';

  @override
  String get depositUndoPayoutHint =>
      '撤销后恢复存款，并撤回由 MoneyWork 新建的到账记录。已关联的原交易将保留。';

  @override
  String get investmentMovementDetails => '投资交易明细';

  @override
  String get creditPayInFull => '出账后全额支付';

  @override
  String get creditPostingDate => '入账日期';

  @override
  String get creditPaymentPostingDate => '还款入账日期';

  @override
  String get creditMonthlyAmount => '每期金额（选填）';

  @override
  String get creditPreviousStatement => '上期账单余额';

  @override
  String get creditCyclePayments => '本出账周期还款';

  @override
  String get creditCycleAdvancePayments => '其中用于未来分期的金额';

  @override
  String get creditCycleCharges => '本周期新增账款';

  @override
  String get creditPrintedEstimate => '预计出账时应还金额';

  @override
  String get creditFutureInstallments => '出账后剩余分期';

  @override
  String get creditAvailableAtClose => '预计出账时可用额度';

  @override
  String get creditOpeningMonth => '期初余额到期月份';

  @override
  String get creditPayInstallment => '支付分期';

  @override
  String get creditPreviouslyPaid => '记录前已付期数（选填）';

  @override
  String get creditRemainingPlanAmount => '剩余分期总额';

  @override
  String creditInstallmentNumber(int number, int total) {
    return '第 $number/$total 期';
  }

  @override
  String creditInstallmentsPaid(int paid, int total) {
    return '已付 $paid/$total 期';
  }
}
