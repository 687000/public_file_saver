// ignore_for_file: invalid_runtime_check_with_js_interop_types

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter_web_plugins/flutter_web_plugins.dart';

import 'public_file_saver_platform_interface.dart';
import 'src/public_saved_file.dart';

/// Web implementation of [PublicFileSaverPlatform].
///
/// [saveBytesWithDialog] uses `showSaveFilePicker` when the browser supports
/// the File System Access API. Other browsers fall back to a standard browser
/// download, whose destination is controlled by browser settings.
///
/// The returned [PublicSavedFile] only contains [PublicSavedFile.fileName]
/// because the actual save location is not exposed to JavaScript for privacy
/// reasons.
class PublicFileSaverWeb extends PublicFileSaverPlatform {
  static void registerWith(Registrar registrar) {
    PublicFileSaverPlatform.instance = PublicFileSaverWeb();
  }

  @override
  Future<PublicSavedFile?> saveBytes({
    required Uint8List bytes,
    required String fileName,
    String mimeType = 'application/octet-stream',
    String? subDir,
  }) async {
    _triggerDownload(bytes, fileName, mimeType);
    return PublicSavedFile(fileName: fileName);
  }

  @override
  Future<PublicSavedFile?> saveBytesWithDialog({
    required Uint8List bytes,
    required String fileName,
    String mimeType = 'application/octet-stream',
    List<String>? fileSuffixChoices,
  }) {
    return _saveWithDialog(
      data: Future<PublicFileSaveData>.value(
        PublicFileSaveData(
          bytes: bytes,
          fileName: fileName,
          mimeType: mimeType,
        ),
      ),
      suggestedFileName: fileName,
    );
  }

  @override
  Future<PublicSavedFile?> saveBytesWithDialogDeferred({
    required Future<PublicFileSaveData> data,
    required String suggestedFileName,
  }) {
    return _saveWithDialog(
      data: data,
      suggestedFileName: suggestedFileName,
    );
  }

  Future<PublicSavedFile?> _saveWithDialog({
    required Future<PublicFileSaveData> data,
    required String suggestedFileName,
  }) {
    if (!globalContext.has('showSaveFilePicker')) {
      return _downloadWhenReady(data);
    }

    // This call must happen synchronously in the original click handler.
    // Awaiting file preparation first would consume the browser's transient
    // user activation and cause showSaveFilePicker to throw SecurityError.
    try {
      final options = <String, Object?>{
        'suggestedName': suggestedFileName,
      }.jsify();
      final pickerPromise = globalContext.callMethodVarArgs<JSAny?>(
        'showSaveFilePicker'.toJS,
        <JSAny?>[options],
      );
      return _writeToPickedFile(pickerPromise as JSPromise<JSObject>, data);
    } catch (error, stackTrace) {
      return Future<PublicSavedFile?>.error(error, stackTrace);
    }
  }

  Future<PublicSavedFile?> _writeToPickedFile(
    JSPromise<JSObject> pickerPromise,
    Future<PublicFileSaveData> data,
  ) async {
    try {
      final handle = await pickerPromise.toDart;
      final resolved = await data;
      final writablePromise = handle.callMethodVarArgs<JSAny?>(
        'createWritable'.toJS,
        const <JSAny?>[],
      );
      final writable = await (writablePromise as JSPromise<JSObject>).toDart;
      final blob = _createBlob(resolved.bytes, resolved.mimeType);
      final writePromise = writable.callMethodVarArgs<JSAny?>(
        'write'.toJS,
        <JSAny?>[blob],
      );
      await (writePromise as JSPromise<JSAny?>).toDart;
      final closePromise = writable.callMethodVarArgs<JSAny?>(
        'close'.toJS,
        const <JSAny?>[],
      );
      await (closePromise as JSPromise<JSAny?>).toDart;

      final pickedName = handle.getProperty<JSString>('name'.toJS).toDart;
      return PublicSavedFile(
        fileName: pickedName.isNotEmpty ? pickedName : resolved.fileName,
      );
    } catch (error, stackTrace) {
      if (_isAbortError(error)) return null;
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<PublicSavedFile?> _downloadWhenReady(
    Future<PublicFileSaveData> data,
  ) async {
    final resolved = await data;
    _triggerDownload(resolved.bytes, resolved.fileName, resolved.mimeType);
    return PublicSavedFile(fileName: resolved.fileName);
  }

  bool _isAbortError(Object error) {
    try {
      if (error is JSObject) {
        return error.getProperty<JSString>('name'.toJS).toDart == 'AbortError';
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  void _triggerDownload(Uint8List bytes, String fileName, String mimeType) {
    final url = _createObjectUrl(_createBlob(bytes, mimeType));
    final anchor = _document.createElement('a')
      ..setAttribute('href', url)
      ..setAttribute('download', fileName)
      ..setAttribute('style', 'display: none');
    _document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    // Deliberately delay revocation: revoking synchronously right after
    // click() can abort the download in some browsers (notably Safari).
    unawaited(Future<void>.delayed(const Duration(seconds: 30), () {
      _revokeObjectUrl(url);
    }));
  }
}

// Minimal DOM bindings built on dart:js_interop (instead of dart:html) so the
// plugin compiles to WebAssembly.

_Blob _createBlob(Uint8List bytes, String mimeType) {
  return _Blob(<JSAny>[bytes.toJS].toJS, _BlobOptions(type: mimeType));
}

@JS('Blob')
extension type _Blob._(JSObject _) implements JSObject {
  external factory _Blob(JSArray<JSAny> parts, _BlobOptions options);
}

extension type _BlobOptions._(JSObject _) implements JSObject {
  external factory _BlobOptions({String type});
}

@JS('URL.createObjectURL')
external String _createObjectUrl(_Blob blob);

@JS('URL.revokeObjectURL')
external void _revokeObjectUrl(String url);

@JS('document')
external _Document get _document;

extension type _Document._(JSObject _) implements JSObject {
  external _Element createElement(String tagName);
  external _Element? get body;
}

extension type _Element._(JSObject _) implements JSObject {
  external void setAttribute(String name, String value);
  external void append(_Element node);
  external void click();
  external void remove();
}
