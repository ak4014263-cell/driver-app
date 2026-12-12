import 'dart:io';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:driver/constant/constant.dart';
import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/models/document_model.dart';
import 'package:driver/models/driver_document_model.dart';
import 'package:driver/utils/fire_store_utils.dart';

class DetailsUploadController extends GetxController {
  Rx<DocumentModel> documentModel = DocumentModel().obs;

  Rx<DateTime?> selectedDate = DateTime.now().obs;

  RxString frontImage = "".obs;
  RxString backImage = "".obs;

  RxBool isLoading = true.obs;

  @override
  void onInit() {
    getArgument();
    super.onInit();
  }

  Future<void> getArgument() async {
    dynamic argumentData = Get.arguments;
    if (argumentData != null) {
      documentModel.value = argumentData['documentModel'];
    }
    getDocument();
    update();
  }

  Rx<Documents> documents = Documents().obs;

  Future<void> getDocument() async {
    try {
      final value = await FireStoreUtils.getDocumentOfDriver();
      if (value != null && value.documents != null) {
        final docs = value.documents!;
        final contain = docs.where((element) => element.documentId == documentModel.value.id);
        if (contain.isNotEmpty) {
          documents.value = contain.first;
          frontImage.value = documents.value.frontImage ?? '';
          backImage.value = documents.value.backImage ?? '';
        }
      }
    } finally {
      isLoading.value = false;
    }
  }

  final ImagePicker _imagePicker = ImagePicker();

  Future pickFile({required ImageSource source, required String type}) async {
    try {
      XFile? image = await _imagePicker.pickImage(source: source);
      if (image == null) return;
      Get.back();

      if (type == "front") {
        frontImage.value = image.path;
      } else {
        backImage.value = image.path;
      }
    } catch (e) {
      if (source == ImageSource.camera) {
        ShowToastDialog.showToast("Camera access is not enabled. Please allow camera permission.");
      } else {
        ShowToastDialog.showToast("Storage permission is not enabled. Please allow it.");
      }
    }
  }

  Future<void> uploadDocument() async {
    ShowToastDialog.showLoader("Please wait");
    try {
      String frontImageFileName = File(frontImage.value).path.split('/').last;
      String backImageFileName = File(backImage.value).path.split('/').last;

      if (frontImage.value.isNotEmpty && Constant().hasValidUrl(frontImage.value) == false) {
        frontImage.value = await Constant.uploadUserImageToFireStorage(
          File(frontImage.value),
          "driverDocument/${FireStoreUtils.getCurrentUid()}",
          frontImageFileName,
        );
      }

      if (backImage.value.isNotEmpty && Constant().hasValidUrl(backImage.value) == false) {
        backImage.value = await Constant.uploadUserImageToFireStorage(
          File(backImage.value),
          "driverDocument/${FireStoreUtils.getCurrentUid()}",
          backImageFileName,
        );
      }
      documents.value.frontImage = frontImage.value;
      documents.value.backImage = backImage.value;
      documents.value.documentId = documentModel.value.id;
      documents.value.status = "uploaded";

      final value = await FireStoreUtils.uploadDriverDocument(documents.value);
      if (value) {
        ShowToastDialog.showToast("Document upload successfully");
        Get.back(result: true);
      } else {
        ShowToastDialog.showToast("Document upload failed. Please try again.");
      }
    } catch (e) {
      ShowToastDialog.showToast("Document upload failed. Please try again.");
    } finally {
      ShowToastDialog.closeLoader();
    }
  }
}
