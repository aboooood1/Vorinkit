import 'package:flutter/services.dart';

/// Entry points from outside the app (Android): the home-screen widget,
/// app shortcuts and share-to-Vorinkit.
///
/// Native side: MainActivity (android/.../MainActivity.kt) copies shared
/// streams into the app cache directory and forwards a payload map:
///
/// ```dart
/// {
///   'action': String?,    // 'search' or 'tool:<toolId>', else null
///   'shareType': String?, // 'image' | 'pdf' | 'text', else null
///   'text': String?,      // shared plain text, if any
///   'files': List<String>, // cache paths of copied shared files
///   'names': List<String>, // original display names, same order as files
/// }
/// ```
///
/// Usage: subscribe to [stream] for warm starts (app already running) and
/// call [initial] once at startup for the cold-start payload. Each payload
/// is delivered exactly once, through whichever of the two Dart touches
/// first, so listening to both never double-handles a share/tap. On
/// platforms without the native side (iOS/desktop/tests) [initial]
/// returns null and [stream] simply never emits.
class Incoming {
  Incoming._();

  static const MethodChannel _methodChannel =
      MethodChannel('vorinkit/incoming');
  static const EventChannel _eventChannel =
      EventChannel('vorinkit/incoming_events');

  /// Payload that launched the app, or null for a normal launch.
  ///
  /// If a shared file is still being copied natively, this future waits
  /// for the copy to finish instead of returning null.
  static Future<Map<String, dynamic>?> initial() async {
    try {
      final result =
          await _methodChannel.invokeMapMethod<String, dynamic>('getInitial');
      if (result == null) return null;
      return _normalize(result);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Stream<Map<String, dynamic>>? _stream;

  /// Payloads arriving while the app is already running (widget/shortcut
  /// tap or a new share). Broadcast: safe to listen to more than once.
  static Stream<Map<String, dynamic>> get stream {
    return _stream ??= _eventChannel
        .receiveBroadcastStream()
        .map((event) => _normalize(
              Map<String, dynamic>.from(event as Map),
            ));
  }

  static Map<String, dynamic> _normalize(Map<String, dynamic> payload) {
    List<String> stringList(Object? value) {
      if (value is List) {
        return value.map((item) => item.toString()).toList();
      }
      return <String>[];
    }

    return <String, dynamic>{
      'action': payload['action'] as String?,
      'shareType': payload['shareType'] as String?,
      'text': payload['text'] as String?,
      'files': stringList(payload['files']),
      'names': stringList(payload['names']),
    };
  }
}
