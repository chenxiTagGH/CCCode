import 'package:flutter/foundation.dart';

import '../chat/composer/composer_draft.dart';
import '../l10n/l10n.dart';

/// Each media mode has its own editor, validation, and cancellable request.
abstract class MediaCreation extends ChangeNotifier {
  final ComposerDraft draft = ComposerDraft();
  String? error;
  int get referenceLimit;
  bool get busy;
  void cancel();

  void update(VoidCallback change) {
    change();
    updateError(null);
  }

  void updateError(String? message) {
    error = message;
    notifyListeners();
  }

  bool acceptsReferences(int total, AppLocalizations l10n) {
    final limit = referenceLimit;
    if (total <= limit) return true;
    updateError(limitMessage(l10n, limit));
    return false;
  }

  String limitMessage(AppLocalizations l10n, int limit) =>
      l10n.imageReferenceLimit(limit);

  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }
}
