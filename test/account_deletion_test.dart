import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneywork/firebase/account_deletion.dart';

void main() {
  test('cannot mark or erase data before confirming the account password',
      () async {
    final action = AccountDeletionAction(
      verifyPassword: (_) async => 'Password incorrect',
      markPending: () async => fail('Unexpected deletion marker'),
      eraseData: () async => fail('Unexpected data deletion'),
      deleteLogin: () async => fail('Unexpected login deletion'),
    );
    addTearDown(action.dispose);
    String? message;
    action.addListener((progress) => message = progress.valueOrNull);

    expect(await action.submit('wrong'), isFalse);
    expect(message, 'Password incorrect');
  });

  test('retry finishes deletion and ignores a repeated submit in progress',
      () async {
    final erase = Completer<void>();
    final phases = <String>[];
    var firebaseAuthFails = true;
    final action = AccountDeletionAction(
      verifyPassword: (_) async {
        phases.add('verify');
        return null;
      },
      markPending: () async {
        phases.add('mark');
      },
      eraseData: () async {
        phases.add('erase');
        await erase.future;
      },
      deleteLogin: () async {
        phases.add('auth');
        return firebaseAuthFails ? 'Offline' : null;
      },
    );
    addTearDown(action.dispose);
    String? message;
    action.addListener((progress) => message = progress.valueOrNull);

    final first = action.submit('password');
    expect(await action.submit('password'), isFalse);
    erase.complete();
    expect(await first, isFalse);
    expect(message, 'Offline');
    expect(phases, ['verify', 'mark', 'erase', 'auth']);

    firebaseAuthFails = false;
    expect(await action.submit('password'), isTrue);
    expect(phases.skip(4), ['verify', 'mark', 'erase', 'auth']);
  });
}
