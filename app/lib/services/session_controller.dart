import 'package:flutter/foundation.dart';
import 'app_auth.dart';

enum SessionState {
  unauthenticated,
  authenticated,
  offline,
  restoring,
}

class SessionController extends ChangeNotifier {
  SessionController() {
    AppAuth.changes.addListener(_onAuthChanged);
    syncWithAuth();
  }

  SessionState _state = SessionState.unauthenticated;
  SessionState get state => _state;

  bool get isAuthenticated =>
      _state == SessionState.authenticated || _state == SessionState.offline;
  bool get isOffline => _state == SessionState.offline;
  Map<String, dynamic>? get account => AppAuth.currentAccount;
  String? get token => AppAuth.currentToken;

  void _onAuthChanged() {
    syncWithAuth();
  }

  void syncWithAuth() {
    if (!AppAuth.isSignedIn) {
      _setState(SessionState.unauthenticated);
    } else if (AppAuth.isOffline) {
      _setState(SessionState.offline);
    } else {
      _setState(SessionState.authenticated);
    }
  }

  void _setState(SessionState newState) {
    if (_state != newState) {
      _state = newState;
      notifyListeners();
    }
  }

  Future<void> restore({bool rethrowOfflineErrors = false}) async {
    _setState(SessionState.restoring);
    try {
      await AppAuth.restore(rethrowOfflineErrors: rethrowOfflineErrors);
    } finally {
      syncWithAuth();
    }
  }

  Future<void> signIn({
    required String identifier,
    required String password,
  }) async {
    await AppAuth.signIn(identifier: identifier, password: password);
    syncWithAuth();
  }

  Future<void> signOut() async {
    await AppAuth.signOut();
    syncWithAuth();
  }

  Future<void> refresh() async {
    await AppAuth.refresh();
    syncWithAuth();
  }

  @override
  void dispose() {
    AppAuth.changes.removeListener(_onAuthChanged);
    super.dispose();
  }
}
