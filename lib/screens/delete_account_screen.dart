import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../data/app_controller.dart';
import '../firebase/account_deletion.dart';
import '../firebase/auth.dart';
import '../l10n/app_localizations.dart';
import '../widgets/common.dart';

Future<void> showDeleteAccount(BuildContext context, AppUser user) =>
    showDialog<void>(
      context: context,
      builder: (_) => _DeleteAccountForm(user: user, resume: false),
    );

class PendingAccountDeletionScreen extends StatelessWidget {
  const PendingAccountDeletionScreen({super.key, required this.user});
  final AppUser user;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(child: _DeleteAccountForm(user: user, resume: true)),
        ),
      );
}

class _DeleteAccountForm extends ConsumerStatefulWidget {
  const _DeleteAccountForm({required this.user, required this.resume});

  final AppUser user;
  final bool resume;

  @override
  ConsumerState<_DeleteAccountForm> createState() => _DeleteAccountFormState();
}

class _DeleteAccountFormState extends ConsumerState<_DeleteAccountForm> {
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final action =
        ref.read(accountDeletionActionProvider(widget.user.uid).notifier);
    final deleted = await action.submit(_password.text,
        whilePaused: widget.resume
            ? null
            : ref
                .read(appStateProvider.notifier)
                .whilePausingForAccountDeletion);
    if (mounted && deleted && !widget.resume) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final progress = ref.watch(accountDeletionActionProvider(widget.user.uid));
    final busy = progress.isLoading;
    final error =
        progress.hasError ? l10n.deleteAccountRetryError : progress.valueOrNull;
    return PopScope(
      canPop: !busy && !widget.resume,
      child: AlertDialog(
        scrollable: true,
        title: Text(widget.resume
            ? l10n.deleteAccountPending
            : l10n.deleteAccountTitle),
        content: Form(
          key: _form,
          child: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.resume
                    ? l10n.deleteAccountPendingHint
                    : l10n.deleteAccountSubtitle),
                const SizedBox(height: 16),
                if (busy)
                  const LinearProgressIndicator()
                else
                  PasswordField(
                    controller: _password,
                    labelText: l10n.currentPasswordLabel,
                    prefixIcon: null,
                    validator: (value) =>
                        (value ?? '').isEmpty ? l10n.requiredField : null,
                  ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(error,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy
                ? null
                : () {
                    if (widget.resume) {
                      ref.read(authServiceProvider).signOut();
                    } else {
                      Navigator.pop(context);
                    }
                  },
            child: Text(widget.resume ? l10n.logoutButton : l10n.cancelButton),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.expense),
            onPressed: busy ? null : _submit,
            child: Text(widget.resume
                ? l10n.resumeAccountDeletion
                : l10n.deletePermanently),
          ),
        ],
      ),
    );
  }
}
