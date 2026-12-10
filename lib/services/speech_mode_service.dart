import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SpeechMode {
  speakImmediately,
  buildThenSpeak,
  speakImmediatelyOnly,
}

class SpeechModeService extends GetxService {
  static SpeechModeService get to => Get.find();

  static const _storageKey = 'speech_mode';

  final Rx<SpeechMode> currentMode = SpeechMode.speakImmediately.obs;

  bool get speaksOnTap =>
      currentMode.value == SpeechMode.speakImmediately ||
      currentMode.value == SpeechMode.speakImmediatelyOnly;

  bool get buildsSentence =>
      currentMode.value == SpeechMode.speakImmediately ||
      currentMode.value == SpeechMode.buildThenSpeak;

  bool get showSentenceBar =>
      currentMode.value != SpeechMode.speakImmediatelyOnly;

  Future<SpeechModeService> init() async {
    final prefs = await SharedPreferences.getInstance();
    currentMode.value = _fromKey(prefs.getString(_storageKey));
    return this;
  }

  Future<void> setMode(SpeechMode mode) async {
    currentMode.value = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, mode.name);
  }

  /// Server value of the profile `speech_mode` field.
  static String toServer(SpeechMode mode) {
    switch (mode) {
      case SpeechMode.speakImmediately:
        return 'speak_words_immediately';
      case SpeechMode.buildThenSpeak:
        return 'build_sentence_then_speak';
      case SpeechMode.speakImmediatelyOnly:
        return 'speak_immediately_only';
    }
  }

  static SpeechMode? fromServer(Object? value) {
    switch (value?.toString()) {
      case 'speak_words_immediately':
        return SpeechMode.speakImmediately;
      case 'build_sentence_then_speak':
        return SpeechMode.buildThenSpeak;
      case 'speak_immediately_only':
        return SpeechMode.speakImmediatelyOnly;
      default:
        return null;
    }
  }

  /// The server decides caregiver notifications from the profile
  /// `speech_mode`, so the app follows the server value when it gets one.
  Future<void> applyServerValue(Object? value) async {
    final mode = fromServer(value);
    if (mode != null && mode != currentMode.value) await setMode(mode);
  }

  SpeechMode _fromKey(String? value) {
    switch (value) {
      case 'buildThenSpeak':
        return SpeechMode.buildThenSpeak;
      case 'speakImmediatelyOnly':
      case 'immediateOnly':
        return SpeechMode.speakImmediatelyOnly;
      default:
        return SpeechMode.buildThenSpeak;
    }
  }
}
