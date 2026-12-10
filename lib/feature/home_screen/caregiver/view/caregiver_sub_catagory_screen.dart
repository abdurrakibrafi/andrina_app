import 'package:chatter_bee/feature/home_screen/caregiver/controller/caregiver_sub_catagory_controller.dart';
import 'package:chatter_bee/feature/core_board/widgets/core_access_bar.dart';
import 'package:chatter_bee/feature/home_screen/caregiver/view/caregiver_home_screen.dart'
    show CgFolderCard, CgAACButtonCard;
import 'package:chatter_bee/widgets/sentence_bar.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:chatter_bee/widgets/app_shimmer.dart';

Color _parseColor(String hex, Color fallback) {
  try {
    return Color(int.parse('FF${hex.replaceAll('#', '')}', radix: 16));
  } catch (_) {
    return fallback;
  }
}

int _crossAxisCount(BuildContext context) {
  final w = MediaQuery.of(context).size.width;
  if (w >= 900) return 6;
  if (w >= 600) return 4;
  return 3;
}


class CaregiverSubCategoryScreen extends StatelessWidget {
  const CaregiverSubCategoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<CaregiverSubCategoryController>();

    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new,
              size: 18, color: Color(0xFF1A1A1A)),
          onPressed: () => Get.back(),
        ),
        title: Text(
          controller.parentCategory.name,
          style: GoogleFonts.nunito(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF1A1A1A)),
        ),
        actions: [
          Obx(() => Padding(
            padding: const EdgeInsets.only(right: 8),
            child: GestureDetector(
              onTap: controller.toggleEditMode,
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: controller.isEditMode.value
                      ? const Color(0xFFFFC857)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFFFC857)),
                ),
                child: Text(
                  controller.isEditMode.value ? 'done'.tr : 'edit'.tr,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: controller.isEditMode.value
                          ? Colors.black
                          : const Color(0xFFFFC857)),
                ),
              ),
            ),
          )),
          Obx(() => !controller.isEditMode.value
              ? Padding(
            padding: const EdgeInsets.only(right: 12),
            child: PopupMenuButton<String>(
              onSelected: (v) => v == 'word'
                  ? controller.addWord()
                  : controller.showAddSheet(),
              itemBuilder: (_) => [
                PopupMenuItem(
                    value: 'word', child: Text('cw_add_button'.tr)),
                PopupMenuItem(
                    value: 'sub', child: Text('add_sub_category'.tr)),
              ],
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                    color: const Color(0xFFFFC857),
                    borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.add,
                    color: Colors.black, size: 20),
              ),
            ),
          )
              : const SizedBox.shrink()),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: SentenceBar(hint: 'cb_sentence_hint'.tr),
        ),
        const CoreAccessBar(),
        Expanded(child: Obx(() {
        final subs = controller.subCategories.toList();
        final directItems = controller.directItems.toList();

        if (controller.isLoading.value && subs.isEmpty && directItems.isEmpty) {
          return const AppShimmerGrid();
        }

        // Direct words first (by order), then the sub-category folders.
        final extra = directItems.length;

        if (subs.isEmpty && extra == 0) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.folder_open_outlined,
                    size: 64, color: Colors.grey[300]),
                const SizedBox(height: 12),
                Text('no_sub_categories_yet'.tr,
                    style: TextStyle(
                        color: Colors.grey[500], fontSize: 15)),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: controller.showAddSheet,
                  icon: const Icon(Icons.add, color: Colors.black),
                  label: Text('add_sub_category'.tr,
                      style: const TextStyle(color: Colors.black)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFFC857),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ),
          );
        }

        return OrientationBuilder(builder: (context, _) {
          final cols = _crossAxisCount(context);
          return RefreshIndicator(
            onRefresh: controller.refresh,
            color: const Color(0xFFFFC857),
            child: GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 0.82,
              ),
              itemCount: extra + subs.length,
              itemBuilder: (_, i) {
                if (i < extra) {
                  final item = directItems[i];
                  final editing = controller.isEditMode.value;
                  return CgAACButtonCard(
                    imageUrl: item.imageIcon,
                    label: item.word ?? '',
                    bgColor:
                        _parseColor(item.color, const Color(0xFFFFD700)),
                    isSelected: false,
                    showEditBtn: editing,
                    // Editing words happens on the category's item screen.
                    onTap: editing
                        ? controller.openDirectItems
                        : () => controller.onDirectItemTap(item),
                    onEditTap: controller.openDirectItems,
                  );
                }
                final sub = subs[i - extra];
                return Obx(() {
                  final isSelected =
                  controller.selectedIds.contains(sub.id);
                  return CgFolderCard(
                    imageUrl: sub.imageIcon,
                    label: sub.name,
                    subLabel: sub.itemsCount > 0
                        ? '${sub.itemsCount} ${'items_count_suffix'.tr}'
                        : null,
                    bgColor: _parseColor(
                        sub.color, const Color(0xFFB5CFD1)),
                    isSelected: isSelected,
                    showEditBtn: controller.isEditMode.value,
                    onTap: () => controller.onSubCategoryTap(sub),
                    onEditTap: () => controller.showEditSheet(sub),
                  );
                });
              },
            ),
          );
        });
      })),
      ]),
    );
  }
}