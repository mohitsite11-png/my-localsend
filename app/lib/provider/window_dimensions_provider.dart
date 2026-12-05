import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_app/util/native/macos_channel.dart' as macos_channel;
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

class WindowDimensions {
  final Offset position;
  final Size size;

  WindowDimensions({
    required this.position,
    required this.size,
  });
}

final windowDimensionProvider = Provider<WindowDimensionsController>((ref) {
  return WindowDimensionsController(ref.read(persistenceProvider));
});

const Size _minimalSize = Size(400, 500);
const Size _defaultSize = Size(900, 600);

class WindowDimensionsController {
  final PersistenceService _service;

  WindowDimensionsController(this._service);

  /// Last known normal (un-maximized) bounds.
  /// While the window is maximized, [WindowManager.getSize] reports the
  /// maximized size, so these are kept separately for the next "restore down".
  Size? _lastNormalSize;
  Offset? _lastNormalPosition;

  bool get _usesNativeWindowFrameAutosave => defaultTargetPlatform == TargetPlatform.macOS && !_service.isPortableMode();

  /// The Windows build always opens maximized.
  /// Other platforms restore the maximized state that was saved on exit.
  bool get shouldMaximizeOnStartup {
    if (checkPlatform([TargetPlatform.windows])) return true;
    if (_usesNativeWindowFrameAutosave) return false;
    return _service.getWindowMaximized();
  }

  /// Sets window position & size according to saved settings.
  Future<void> initDimensionsConfiguration() async {
    await WindowManager.instance.setMinimumSize(_minimalSize);

    final useSavedPlacement = _service.getSaveWindowPlacement();
    if (_usesNativeWindowFrameAutosave) {
      await _restoreNativeDimensions(useSavedPlacement: useSavedPlacement);
    } else {
      await _restorePersistedDimensions(useSavedPlacement: useSavedPlacement);
    }
  }

  Future<void> _restorePersistedDimensions({required bool useSavedPlacement}) async {
    final persistedDimensions = _service.getWindowLastDimensions();
    if (useSavedPlacement && persistedDimensions != null && await isInScreenBounds(persistedDimensions.position, persistedDimensions.size)) {
      await _applyDimensions(persistedDimensions);
    } else {
      await _setDefaultDimensions();
    }
  }

  Future<void> _restoreNativeDimensions({required bool useSavedPlacement}) async {
    final restored = useSavedPlacement && await macos_channel.restoreWindowFrame();
    if (!restored) {
      // Migrate placement saved by earlier versions when AppKit has no saved frame.
      await _restorePersistedDimensions(useSavedPlacement: useSavedPlacement);
    }
    await configureWindowFrameAutosave(enabled: useSavedPlacement);
  }

  Future<void> configureWindowFrameAutosave({required bool enabled}) async {
    if (_usesNativeWindowFrameAutosave) {
      await macos_channel.configureWindowFrameAutosave(enabled: enabled);
    }
  }

  Future<void> _applyDimensions(WindowDimensions dimensions) async {
    _lastNormalSize = dimensions.size;
    _lastNormalPosition = dimensions.position;
    await WindowManager.instance.setSize(dimensions.size);
    await WindowManager.instance.setPosition(dimensions.position);
  }

  Future<void> _setDefaultDimensions() async {
    final primaryDisplay = await ScreenRetriever.instance.getPrimaryDisplay();
    final hasEnoughWidthForDefaultSize = primaryDisplay.digestedSize.width >= 1200;
    await WindowManager.instance.setSize(hasEnoughWidthForDefaultSize ? _defaultSize : _minimalSize);
    await WindowManager.instance.center();
  }

  Future<bool> isInScreenBounds(Offset windowPosition, [Size? windowSize]) async {
    final displays = await ScreenRetriever.instance.getAllDisplays();
    final sumWidth = displays.fold(0.0, (previousValue, element) => previousValue + element.digestedSize.width);
    final maxHeight = displays.fold(
      0.0,
      (previousValue, element) => previousValue > element.digestedSize.height ? previousValue : element.digestedSize.height,
    );
    final minX = displays.fold(0.0, (previousValue, element) {
      final currX = element.visiblePosition?.dx ?? 0;
      return currX < previousValue ? currX : previousValue;
    });
    final minY = displays.fold(0.0, (previousValue, element) {
      final currY = element.visiblePosition?.dy ?? 0;
      return currY < previousValue ? currY : previousValue;
    });
    final checkX = windowPosition.dx >= minX && windowPosition.dx + (windowSize?.width ?? 0) <= sumWidth;
    final checkY = windowPosition.dy >= minY && windowPosition.dy + (windowSize?.height ?? 0) <= maxHeight;

    return checkX && checkY;
  }

  Future<void> storeDimensions({
    required Offset windowOffset,
    required Size windowSize,
    bool? maximized,
  }) async {
    if (_usesNativeWindowFrameAutosave) return;

    final isMaximized = maximized ?? await WindowManager.instance.isMaximized();
    await _service.setWindowMaximized(isMaximized);

    if (isMaximized) {
      // Never overwrite the normal bounds with the maximized ones.
      final persisted = _lastNormalSize == null || _lastNormalPosition == null ? _service.getWindowLastDimensions() : null;
      final size = _lastNormalSize ?? persisted?.size;
      final position = _lastNormalPosition ?? persisted?.position;
      if (size != null && position != null) {
        await _persistDimensions(position, size);
      }
      return;
    }

    if (await isInScreenBounds(windowOffset)) {
      _lastNormalSize = windowSize;
      _lastNormalPosition = windowOffset;
      await _persistDimensions(windowOffset, windowSize);
    }
  }

  Future<void> _persistDimensions(Offset position, Size size) async {
    await _service.setWindowOffsetX(position.dx);
    await _service.setWindowOffsetY(position.dy);
    await _service.setWindowHeight(size.height);
    await _service.setWindowWidth(size.width);
  }

  Future<void> storePosition({required Offset windowOffset}) async {
    if (_usesNativeWindowFrameAutosave) return;
    if (await WindowManager.instance.isMaximized()) return;
    if (await isInScreenBounds(windowOffset)) {
      _lastNormalPosition = windowOffset;
      await _service.setWindowOffsetX(windowOffset.dx);
      await _service.setWindowOffsetY(windowOffset.dy);
    }
  }

  Future<void> storeSize({required Size windowSize}) async {
    if (_usesNativeWindowFrameAutosave) return;
    if (await WindowManager.instance.isMaximized()) return;
    _lastNormalSize = windowSize;
    await _service.setWindowHeight(windowSize.height);
    await _service.setWindowWidth(windowSize.width);
  }
}

extension on Display {
  Size get digestedSize => visibleSize ?? size;
}

/// Persists the current window placement and maximized state.
/// Used by close handlers and by quit actions (tray menu, keyboard shortcut).
Future<void> persistCurrentWindowState(PersistenceService service) async {
  if (!checkPlatformIsDesktop()) return;

  try {
    final maximized = await WindowManager.instance.isMaximized();
    final size = await WindowManager.instance.getSize();
    final position = await WindowManager.instance.getPosition();
    await WindowDimensionsController(service).storeDimensions(
      windowOffset: position,
      windowSize: size,
      maximized: maximized,
    );
  } catch (e) {
    // The window may already be gone while the app is shutting down.
    debugPrint('Saving window state failed: $e');
  }
}
