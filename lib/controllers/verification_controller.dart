import 'package:get/get.dart';
import 'package:driver/models/document_model.dart';
import 'package:driver/models/driver_document_model.dart';
import 'package:driver/utils/fire_store_utils.dart';

class VerificationController extends GetxController {
  RxBool isLoading = true.obs;

  @override
  void onInit() {
    getDocument();
    super.onInit();
  }

  RxList documentList = <DocumentModel>[].obs;
  RxList driverDocumentList = <Documents>[].obs;

  Future<void> getDocument() async {
    try {
      documentList.value = await FireStoreUtils.getDocumentList();
      final driverDocs = await FireStoreUtils.getDocumentOfDriver();
      if (driverDocs != null && driverDocs.documents != null) {
        driverDocumentList.value = driverDocs.documents!;
      }
    } finally {
      isLoading.value = false;
      update();
    }
  }
}
