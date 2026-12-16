import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth.dart';
import 'firestore_storage.dart';
import 'key_session.dart';

final accountDeletionActionProvider = StateNotifierProvider.family<
    AccountDeletionAction, AsyncValue<String?>, String>((ref, uid) {
  final auth = ref.watch(authServiceProvider);
  final storage = FirestoreStorage(uid);
  final session = ref.read(keySessionProvider);
  return AccountDeletionAction(
    verifyPassword: (password) =>
        auth.reauthenticate(password, expectedUid: uid, refreshToken: true),
    markPending: storage.beginAccountDeletion,
    eraseData: () async {
      await storage.clear(eraseKeys: true);
      await session.lock(uid);
    },
    deleteLogin: () => auth.deleteCurrentUser(uid),
  );
});

class AccountDeletionAction extends StateNotifier<AsyncValue<String?>> {
  AccountDeletionAction({
    required this.verifyPassword,
    required this.markPending,
    required this.eraseData,
    required this.deleteLogin,
  }) : super(const AsyncData(null));

  final Future<String?> Function(String) verifyPassword;
  final Future<void> Function() markPending;
  final Future<void> Function() eraseData;
  final Future<String?> Function() deleteLogin;

  Future<bool> submit(
    String password, {
    Future<void> Function(Future<void> Function())? whilePaused,
  }) async {
    if (state.isLoading) return false;
    state = const AsyncLoading();
    try {
      final verificationError = await verifyPassword(password);
      if (verificationError != null) {
        state = AsyncData(verificationError);
        return false;
      }
      String? error;
      Future<void> finish() async {
        await markPending();
        await eraseData();
        error = await deleteLogin();
      }

      if (whilePaused == null) {
        await finish();
      } else {
        await whilePaused(finish);
      }
      state = AsyncData(error);
      return error == null;
    } catch (error, stack) {
      state = AsyncError(error, stack);
      return false;
    }
  }
}
