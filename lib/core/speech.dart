import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Says Japanese out loud with the phone's own text-to-speech: no audio files,
/// nothing downloaded by the app. Whether it works depends on the phone having
/// a Japanese voice (most Android phones with Google's engine do, or can add
/// one in system settings).
abstract class Speech {
  /// Whether a Japanese voice is available.
  Future<bool> available();

  /// Says [text] (pass kana: engines sometimes misread kanji).
  Future<void> speak(String text);
}

class SystemSpeech implements Speech {
  final FlutterTts _tts = FlutterTts();
  bool? _ready;

  Future<bool> _setUp() async {
    if (_ready != null) return _ready!;
    try {
      final ok = await _tts.isLanguageAvailable('ja-JP');
      if (ok == true) {
        await _tts.setLanguage('ja-JP');
        await _tts.setSpeechRate(0.45); // a little slower than default, for learners
      }
      _ready = ok == true;
    } catch (_) {
      _ready = false;
    }
    return _ready!;
  }

  @override
  Future<bool> available() => _setUp();

  @override
  Future<void> speak(String text) async {
    if (!await _setUp()) return;
    await _tts.stop();
    await _tts.speak(text);
  }
}

/// The app's speech. Tests replace it with a fake.
Speech speech = SystemSpeech();

/// A speaker button that says [text]. If the phone has no Japanese voice, it
/// says how to add one instead of failing silently.
class SpeakButton extends StatelessWidget {
  final String text;
  final double size;

  const SpeakButton({super.key, required this.text, this.size = 24});

  static const noVoiceMessage = 'No Japanese voice on this phone. Add one in Android Settings > '
      'System > Languages > Text-to-speech (Google: install Japanese voice data).';

  Future<void> _say(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      if (!await speech.available()) {
        messenger
          ?..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text(noVoiceMessage)));
        return;
      }
      await speech.speak(text);
    } catch (_) {
      // Audio is a nice-to-have; never let it break the screen.
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
        icon: Icon(Icons.volume_up_outlined, size: size),
        tooltip: 'Say it',
        onPressed: () => _say(context),
      );
}
