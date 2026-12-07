import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'services/local_workspace_store.dart';

final localWorkspaceProvider =
    FutureProvider<LocalWorkspaceController>((ref) async {
  final store = await LocalWorkspaceStore.open();
  return LocalWorkspaceController(store);
});

class LocalWorkspaceController {
  const LocalWorkspaceController(this.store);

  final LocalWorkspaceStore store;
}
