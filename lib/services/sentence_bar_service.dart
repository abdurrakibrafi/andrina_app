import 'package:audioplayers/audioplayers.dart';
import 'package:chatter_bee/config/app_url.dart';
import 'package:chatter_bee/services/communicator_session_service.dart';
import 'package:chatter_bee/services/speech_mode_service.dart';
import 'package:chatter_bee/services/tts_service.dart';
import 'package:chatter_bee/utils/buddy_bee_encouragement.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class SentenceToken {
  final String text;
  final String imageUrl;
  final String colorHex;

  /// Recorded voice for this word. Played instead of TTS when present.
  final String audioUrl;

  const SentenceToken({
    required this.text,
    this.imageUrl = '',
    this.colorHex = '#FFD700',
    this.audioUrl = '',
  });
}

class SentenceBarService extends GetxService {
  static SentenceBarService get to => Get.find();

  final RxList<SentenceToken> tokens = <SentenceToken>[].obs;
  final TextEditingController typeController = TextEditingController();
  final FocusNode typeFocusNode = FocusNode();

  Worker? _profileWorker;
  final AudioPlayer _player = AudioPlayer();

  @override
  void onInit() {
    super.onInit();
    // The sentence is scoped to the communicator profile: it survives board
    // and screen changes but is cleared when the profile changes.
    if (Get.isRegistered<CommunicatorSessionService>()) {
      _profileWorker = ever<int>(
        CommunicatorSessionService.to.communicatorId,
        (_) => clear(),
      );
    }
  }

  String get spokenText =>
      tokens.map((t) => t.text.trim()).where((t) => t.isNotEmpty).join(' ');

  /// Delete: removes the last word of the sentence.
  void removeLast() {
    if (tokens.isNotEmpty) tokens.removeLast();
  }

  void addToken({
    required String text,
    String imageUrl = '',
    String colorHex = '#FFD700',
    String? audioUrl,
    String? lang,
  }) {
    final word = text.trim();
    if (word.isEmpty) return;
    final audio = AppUrl.mediaUrl(audioUrl) ?? '';
    final mode = SpeechModeService.to;
    if (mode.buildsSentence) {
      tokens.add(SentenceToken(
        text: word,
        imageUrl: imageUrl,
        colorHex: colorHex,
        audioUrl: audio,
      ));
    }
    if (mode.speaksOnTap) {
      _say(word, audio, lang);
      BuddyBeeEncouragement.maybeShow();
    }
  }

  /// Plays the recorded voice when there is one, otherwise device TTS.
  Future<void> _say(String text, String audioUrl, String? lang) async {
    if (audioUrl.isNotEmpty) {
      try {
        await TtsService.to.stop();
        await _player.stop();
        await _player.play(UrlSource(audioUrl));
        return;
      } catch (e) {
        debugPrint('Recorded voice failed, using TTS: $e');
      }
    }
    await TtsService.to.speak(text, lang: lang ?? 'en');
  }

  void beginTyping() {
    typeController.clear();
    typeFocusNode.requestFocus();
  }

  void submitTyped({String? lang}) {
    final text = typeController.text.trim();
    typeController.clear();
    if (text.isEmpty) return;
    addToken(text: text, lang: lang);
    typeFocusNode.unfocus();
  }

  Future<void> speakAll({String? lang}) async {
    final sentence = spokenText;
    if (sentence.isEmpty) return;
    // A single word with a recorded voice plays that recording.
    if (tokens.length == 1) {
      await _say(sentence, tokens.first.audioUrl, lang);
    } else {
      await TtsService.to.speak(sentence, lang: lang ?? 'en');
    }
    BuddyBeeEncouragement.maybeShow();
  }

  void clear() {
    TtsService.to.stop();
    _player.stop();
    tokens.clear();
    typeController.clear();
  }

  @override
  void onClose() {
    _profileWorker?.dispose();
    _player.dispose();
    typeController.dispose();
    typeFocusNode.dispose();
    super.onClose();
  }
}
