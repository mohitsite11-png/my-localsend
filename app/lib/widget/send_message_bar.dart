import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/model/file_type.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:uri_content/uri_content.dart';
import 'package:uuid/uuid.dart';

/// Input bar on the Android Send tab.
/// Sends typed text or an image pasted from the keyboard clipboard.
class SendMessageBar extends StatefulWidget {
  const SendMessageBar({super.key});

  @override
  State<SendMessageBar> createState() => _SendMessageBarState();
}

class _SendMessageBarState extends State<SendMessageBar> {
  static const _allowedMimeTypes = ['text/plain', 'image/*'];

  final _controller = TextEditingController();
  final _uriContent = UriContent();
  Uint8List? _imageBytes;
  String _imageExtension = 'png';
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _hasContent => _controller.text.trim().isNotEmpty || _imageBytes != null;

  Future<void> _onContentInserted(KeyboardInsertedContent content) async {
    if (content.mimeType.startsWith('image/')) {
      var data = content.data;
      if (data == null && content.uri.isNotEmpty) {
        data = await _uriContent.fromOrNull(Uri.parse(content.uri));
      }
      if (!mounted || data == null || data.isEmpty) {
        return;
      }
      setState(() {
        _imageBytes = data;
        _imageExtension = _extensionForMimeType(content.mimeType);
      });
      // Quick-clipboard behavior: send the pasted screenshot right away instead
      // of leaving it in the chip and waiting for a manual tap on send.
      unawaited(_send());
      return;
    }

    final data = content.data;
    if (data != null) {
      _insertText(utf8.decode(data, allowMalformed: true));
    }
  }

  void _insertText(String text) {
    final value = _controller.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    final newText = value.text.replaceRange(start, end, text);
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: start + text.length),
    );
    setState(() {});
  }

  String _extensionForMimeType(String mimeType) {
    return switch (mimeType.split('/').last.toLowerCase()) {
      'jpeg' => 'jpg',
      'svg+xml' => 'svg',
      final other => other,
    };
  }

  Future<void> _send() async {
    if (_sending || !_hasContent) {
      return;
    }

    final ref = context.ref;
    final devices = ref.read(nearbyDevicesProvider).allDevices.values.toList();
    if (devices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.sendTab.help)));
      return;
    }

    final target = devices.length == 1 ? devices.single : await _selectDevice(devices);
    if (target == null || !mounted) {
      return;
    }

    final text = _controller.text.trim();
    final image = _imageBytes;
    final files = <CrossFile>[
      if (text.isNotEmpty) _buildTextFile(text),
      if (image != null) _buildImageFile(image),
    ];
    if (files.isEmpty) {
      return;
    }

    _controller.clear();
    setState(() {
      _imageBytes = null;
      _sending = true;
    });

    try {
      await ref
          .notifier(sendProvider)
          .startSession(
            target: target,
            files: files,
            background: false,
          );
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  Future<Device?> _selectDevice(List<Device> devices) {
    return showDialog<Device>(
      context: context,
      builder: (context) {
        return SimpleDialog(
          title: Text(t.sendTab.nearbyDevices),
          children: [
            for (final device in devices)
              SimpleDialogOption(
                onPressed: () => Navigator.of(context).pop(device),
                child: Text(device.alias),
              ),
          ],
        );
      },
    );
  }

  CrossFile _buildTextFile(String text) {
    final bytes = utf8.encode(text);
    return CrossFile(
      name: '${const Uuid().v4()}.txt',
      fileType: FileType.text,
      size: bytes.length,
      thumbnail: null,
      asset: null,
      path: null,
      bytes: bytes,
      lastModified: null,
      lastAccessed: null,
    );
  }

  CrossFile _buildImageFile(Uint8List bytes) {
    final now = DateTime.now();
    final name =
        'clipboard_${now.year}-${_twoDigits(now.month)}-${_twoDigits(now.day)}_${_twoDigits(now.hour)}-${_twoDigits(now.minute)}-${_twoDigits(now.second)}.$_imageExtension';
    return CrossFile(
      name: name,
      fileType: FileType.image,
      size: bytes.length,
      thumbnail: bytes,
      asset: null,
      path: null,
      bytes: bytes,
      lastModified: null,
      lastAccessed: null,
    );
  }

  String _twoDigits(int value) => value.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(left: 15, right: 15, top: 4, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_imageBytes != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InputChip(
                avatar: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Image.memory(
                    _imageBytes!,
                    width: 32,
                    height: 32,
                    fit: BoxFit.cover,
                  ),
                ),
                label: Text(t.sendTab.picker.media),
                deleteIcon: const Icon(Icons.close, size: 18),
                onDeleted: () => setState(() => _imageBytes = null),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  minLines: 1,
                  maxLines: 4,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  contentInsertionConfiguration: ContentInsertionConfiguration(
                    allowedMimeTypes: _allowedMimeTypes,
                    onContentInserted: _onContentInserted,
                  ),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: t.sendTab.placeItems,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _hasContent && !_sending ? _send : null,
                tooltip: t.sendTab.title,
                style: IconButton.styleFrom(
                  backgroundColor: colorScheme.primary,
                  foregroundColor: colorScheme.onPrimary,
                  disabledBackgroundColor: colorScheme.secondaryContainer,
                  disabledForegroundColor: colorScheme.onSecondaryContainer,
                  minimumSize: const Size(48, 48),
                ),
                icon: _sending
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
