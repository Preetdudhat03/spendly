import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:spendly/core/providers/app_update_provider.dart';
import 'package:spendly/core/widgets/spendly/app_update_dialog.dart';
import 'package:spendly/core/widgets/spendly_toast.dart';
import 'package:spendly/features/navigation/views/widgets/floating_spendly_navigation_bar.dart';
import 'package:spendly/features/receipt_import/providers/receipt_import_provider.dart';
import 'package:spendly/features/receipt_import/views/review_imported_expense_sheet.dart';

class MainLayout extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;

  const MainLayout({super.key, required this.navigationShell});

  @override
  ConsumerState<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends ConsumerState<MainLayout> with WidgetsBindingObserver {
  bool _hasPerformedInitialCheck = false;
  bool _isShowingReceiptSheet = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!_hasPerformedInitialCheck) {
      _hasPerformedInitialCheck = true;
      _scheduleUpdateCheck(forceNetwork: true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _maybePresentActiveReceipt(ref.read(receiptImportProvider));
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleUpdateCheck(forceNetwork: false);
    }
  }

  void _scheduleUpdateCheck({bool forceNetwork = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Grace period ensuring startup/hive/auth rendering is fully settled
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;

      try {
        final updateNotifier = ref.read(appUpdateStateProvider.notifier);
        final info = await updateNotifier.checkForUpdate(
          isManual: false,
          forceNetwork: forceNetwork,
        );

        if (!mounted || info == null || !info.hasUpdate) return;

        if (updateNotifier.shouldShowAutomaticDialog(info)) {
          if (mounted) {
            await AppUpdateDialog.show(context, info, ref);
          }
        }
      } catch (e) {
        debugPrint('MainLayout: Silent update check error: $e');
      }
    });
  }


  void _maybePresentActiveReceipt(ReceiptImportState importState) {
    if (!mounted || _isShowingReceiptSheet) return;
    if (!importState.isReady ||
        importState.activeItem == null ||
        importState.isAnalyzing ||
        importState.activeResult == null) {
      return;
    }

    final item = importState.activeItem!;
    final result = importState.activeResult!;
    final remaining = importState.queue.length;
    _isShowingReceiptSheet = true;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _isShowingReceiptSheet = false;
        return;
      }
      try {
        await ReviewImportedExpenseSheet.show(
          context,
          item: item,
          result: result,
          remainingAfterCurrent: remaining,
          onCompleteOrDiscard: () async {
            if (ref.read(receiptImportProvider).activeItem?.id == item.id) {
              await ref
                  .read(receiptImportProvider.notifier)
                  .completeOrDiscardActiveItem();
            }
          },
        );
      } finally {
        _isShowingReceiptSheet = false;
        if (mounted) {
          _maybePresentActiveReceipt(ref.read(receiptImportProvider));
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ReceiptImportState>(receiptImportProvider, (previous, next) {
      if (next.lastError != null && next.lastError != previous?.lastError) {
        SpendlyToast.showWarning(context, next.lastError!);
        ref.read(receiptImportProvider.notifier).clearError();
      }
      if (next.isReady &&
          next.activeItem != null &&
          !next.isAnalyzing &&
          next.activeResult != null &&
          (next.activeResult != previous?.activeResult ||
              next.activeItem != previous?.activeItem ||
              next.isReady != previous?.isReady)) {
        _maybePresentActiveReceipt(next);
      }
    });

    final isAnalyzingReceipt = ref.watch(
      receiptImportProvider.select((s) => s.isAnalyzing),
    );

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          // 1. The main content screens provided by GoRouter's StatefulShellRoute
          widget.navigationShell,
          
          // 2. The Floating Navigation Bar (Now shows unconditionally on all screen sizes)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              bottom: true,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 24), // Added a bit more padding so it floats nicely
                child: FloatingSpendlyNavigationBar(
                  currentTab: widget.navigationShell.currentIndex,
                  onTabSelected: (index) {
                    // Navigate to the branch for the selected index
                    widget.navigationShell.goBranch(
                      index,
                      initialLocation: index == widget.navigationShell.currentIndex,
                    );
                  },
                  onAddTap: () {
                    // Navigate to the add expense branch (index 1)
                    widget.navigationShell.goBranch(
                      1,
                      initialLocation: 1 == widget.navigationShell.currentIndex,
                    );
                  },
                ),
              ),
            ),
          ),

          if (isAnalyzingReceipt)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: 0.35),
                child: Center(
                  child: Card(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 24, vertical: 18),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          ),
                          SizedBox(width: 14),
                          Text(
                            'Reading payment screenshot...',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class PersistentStack extends StatefulWidget {
  final int index;
  final List<Widget> children;

  const PersistentStack({
    super.key,
    required this.index,
    required this.children,
  });

  @override
  State<PersistentStack> createState() => _PersistentStackState();
}

class _PersistentStackState extends State<PersistentStack> {
  late final List<bool> _visited;

  @override
  void initState() {
    super.initState();
    _visited = List.generate(widget.children.length, (i) => i == widget.index);
  }

  @override
  void didUpdateWidget(PersistentStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_visited[widget.index]) {
      setState(() {
        _visited[widget.index] = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return IndexedStack(
      index: widget.index,
      children: List.generate(widget.children.length, (i) {
        if (_visited[i]) {
          return RepaintBoundary(
            key: ValueKey('persistent_branch_$i'),
            child: widget.children[i],
          );
        }
        return const SizedBox.shrink();
      }),
    );
  }
}


