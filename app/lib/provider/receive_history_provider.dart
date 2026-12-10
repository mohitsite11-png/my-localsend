import 'dart:async';

import 'package:localsend_app/model/persistence/receive_history_entry.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_isolates/model/file_type.dart';
import 'package:refena_flutter/refena_flutter.dart';

const _maxHistoryEntries = 200;

/// Stable identity of a file for "already sent" detection.
///
/// Android gallery picks are content URIs, so their [CrossFile.path] is often
/// null and cannot be used for matching. Name + size is available everywhere.
String sentFileKey({required String fileName, required int fileSize}) {
  return '${fileName.trim().toLowerCase()}|$fileSize';
}

/// This provider stores the history of sent and received files and messages.
/// It automatically saves the history to the device's storage.
final receiveHistoryProvider = ReduxProvider<ReceiveHistoryService, List<ReceiveHistoryEntry>>((ref) {
  return ReceiveHistoryService(ref.read(persistenceProvider));
});

class ReceiveHistoryService extends ReduxNotifier<List<ReceiveHistoryEntry>> {
  final PersistenceService _persistence;

  ReceiveHistoryService(this._persistence);

  @override
  List<ReceiveHistoryEntry> init() => _persistence.getReceiveHistory();

  /// Saves the history without blocking the state update.
  void _save(List<ReceiveHistoryEntry> entries) {
    unawaited(_persistence.setReceiveHistory(entries));
  }
}

/// Adds a history entry.
///
/// Deliberately a *synchronous* action: finishing one transfer records all of
/// its files in the same tick. Async actions commit their state after an
/// `await`, so parallel dispatches each built their list from the same old
/// state and the last one to land overwrote the others (6 files sent, only
/// 1 shown in the history).
class AddHistoryEntryAction extends ReduxAction<ReceiveHistoryService, List<ReceiveHistoryEntry>> {
  final String entryId;
  final String fileName;
  final FileType fileType;
  final String? path;
  final bool savedToGallery;
  final bool isMessage;
  final int fileSize;
  final String senderAlias;
  final DateTime timestamp;
  final bool isSent;

  AddHistoryEntryAction({
    required this.entryId,
    required this.fileName,
    required this.fileType,
    required this.path,
    required this.savedToGallery,
    required this.isMessage,
    required this.fileSize,
    required this.senderAlias,
    required this.timestamp,
    this.isSent = false,
  });

  @override
  List<ReceiveHistoryEntry> reduce() {
    if (!notifier._persistence.isSaveToHistory()) {
      return state;
    }

    // A sent session can be finished more than once (retries),
    // so never store the same entry twice.
    if (state.any((e) => e.id == entryId)) {
      return state;
    }

    final updated = [
      ReceiveHistoryEntry(
        id: entryId,
        fileName: fileName,
        fileType: fileType,
        path: path,
        savedToGallery: savedToGallery,
        isMessage: isMessage,
        fileSize: fileSize,
        senderAlias: senderAlias,
        timestamp: timestamp,
        isSent: isSent,
      ),
      ...state,
    ].take(_maxHistoryEntries).toList();
    notifier._save(updated);
    return updated;
  }
}

/// Removes a history entry.
class RemoveHistoryEntryAction extends AsyncReduxAction<ReceiveHistoryService, List<ReceiveHistoryEntry>> {
  final String entryId;

  RemoveHistoryEntryAction(this.entryId);

  @override
  Future<List<ReceiveHistoryEntry>> reduce() async {
    final index = state.indexWhere((e) => e.id == entryId);
    if (index == -1) {
      return state;
    }
    final updated = [...state]..removeAt(index);
    await notifier._persistence.setReceiveHistory(updated);
    return updated;
  }
}

/// Removes all history entries.
class RemoveAllHistoryEntriesAction extends AsyncReduxAction<ReceiveHistoryService, List<ReceiveHistoryEntry>> {
  @override
  Future<List<ReceiveHistoryEntry>> reduce() async {
    await notifier._persistence.setReceiveHistory([]);
    return [];
  }
}

/// Removes all received history entries but keeps sent ones.
/// Used by the receive-only history page so it does not wipe the sent history.
class RemoveAllReceivedHistoryEntriesAction extends AsyncReduxAction<ReceiveHistoryService, List<ReceiveHistoryEntry>> {
  @override
  Future<List<ReceiveHistoryEntry>> reduce() async {
    final updated = state.where((e) => e.isSent).toList();
    await notifier._persistence.setReceiveHistory(updated);
    return updated;
  }
}
