import 'dart:io';

import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/services/api_service.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Downloads a PDF of an order from the backend and opens the share sheet,
/// so it can be saved, printed or sent from there.
///
/// [kind]: '' = customer bill copy, '/b2b' = commission invoice from Tangzo to the restaurant,
/// '/driver' = delivery earnings statement of the rider.
class InvoiceDownload {
  static Future<void> share(String? orderId, {String kind = ''}) async {
    if (orderId == null || orderId.isEmpty) return;
    ShowToastDialog.showLoader("Preparing document");
    try {
      final res = await ApiService().get('/orders/$orderId/invoice$kind');
      ShowToastDialog.closeLoader();
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
        ShowToastDialog.showToast("This document is not available for this order");
        return;
      }
      final dir = await getTemporaryDirectory();
      final name = kind == '/b2b' ? 'commission-invoice' : (kind == '/driver' ? 'earnings-statement' : 'invoice');
      final file = File('${dir.path}/$name-$orderId.pdf');
      await file.writeAsBytes(res.bodyBytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path, mimeType: 'application/pdf')], subject: 'Tangzo $name $orderId'),
      );
    } catch (e) {
      ShowToastDialog.closeLoader();
      ShowToastDialog.showToast("Could not download the document");
    }
  }
}