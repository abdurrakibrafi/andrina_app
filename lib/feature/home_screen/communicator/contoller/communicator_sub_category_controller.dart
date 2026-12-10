import 'package:audioplayers/audioplayers.dart';
import 'package:chatter_bee/Repository/communicator_repository/communicator_repository.dart';
import 'package:chatter_bee/config/app_url.dart';
import 'package:chatter_bee/config/translations/language_controller.dart';
import 'package:chatter_bee/feature/home_screen/communicator/contoller/communicator_home_controller.dart';
import 'package:chatter_bee/models/communicator_models/communicator_content_model.dart';
import 'package:chatter_bee/routes/app_routes.dart';
import 'package:chatter_bee/services/sentence_bar_service.dart';
import 'package:chatter_bee/services/storage/data_storage.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class CommunicatorSubCategoryController extends GetxController {
  final CommunicatorRepository _repo = CommunicatorRepository();
  final AudioPlayer _audioPlayer = AudioPlayer();

  late final CommCategoryLite parentCategory;

  final RxList<CommSubCategoryLite> subCategories = <CommSubCategoryLite>[].obs;

  /// Words saved directly in this category (e.g. caregiver photos in
  /// People). Shown before the sub-category tiles.
  final RxList<CommItemLite> items = <CommItemLite>[].obs;
  final RxInt selectedItemId = (-1).obs;
  final RxBool isLoading = false.obs;
  final RxInt playingId = (-1).obs;

  @override
  void onInit() {
    super.onInit();
    parentCategory = Get.arguments as CommCategoryLite;
    _load();
  }

  
  String get _currentLang {
    try {
      return LanguageController.to.currentLocale.value.languageCode;
    } catch (_) {
      return 'en';
    }
  }

  
  Future<void> _load() async {
    isLoading.value = true;
    final lang = _currentLang;

    final res = await _repo.getCategoryItems(parentCategory.id, lang: lang);

    isLoading.value = false;

    if (res.isSuccess && res.data != null) {
      final direct = res.data!.items.toList()
        ..sort((a, b) => a.order.compareTo(b.order));
      items.value = direct;
      subCategories.value = res.data!.subCategories;
    }
  }

  bool get _isCaregiver =>
      StorageService().getUserRole()?.trim().toLowerCase() == 'caregiver';

  void onItemTap(CommItemLite item) {
    selectedItemId.value = item.id;
    SentenceBarService.to.addToken(
      text: item.word ?? '',
      imageUrl: item.imageIcon ?? '',
      colorHex: item.color,
      audioUrl: item.speak,
      lang: _currentLang,
    );
    if (!_isCaregiver) {
      _repo.pressContent(contentType: 'item', contentId: item.id);
    }
  }

  Future<void> refresh() async {
    await _load();
    if (Get.isRegistered<CommunicatorHomeController>()) {
      Get.find<CommunicatorHomeController>().loadContent();
    }
  }

  void onSubCategoryTap(CommSubCategoryLite sub) {
    Get.toNamed(AppRoutes.COMMUNICATOR_ITEM, arguments: sub);
  }

  Future<void> playAudio(int id, String? audioPath) async {
    final url = audioPath != null && audioPath.startsWith('http')
        ? audioPath
        : AppUrl.mediaUrl(audioPath);
    if (url == null) return;

    if (playingId.value == id) {
      await _audioPlayer.stop();
      playingId.value = -1;
      return;
    }
    try {
      playingId.value = id;
      await _audioPlayer.play(UrlSource(url));
      _audioPlayer.onPlayerComplete.listen((_) {
        if (playingId.value == id) playingId.value = -1;
      });
    } catch (e) {
      debugPrint('Audio error: $e');
      playingId.value = -1;
    }
  }

  @override
  void onClose() {
    _audioPlayer.dispose();
    super.onClose();
  }
}