import 'dart:convert';

import 'package:driver/models/tax_model.dart';

class CartProductModel {
  String? id;
  String? categoryId;
  String? name;
  String? photo;
  String? price;
  String? discountPrice;
  String? vendorID;
  int? quantity;
  String? extrasPrice;
  List<dynamic>? extras;
  VariantInfo? variantInfo;
  List<TaxModel>? taxSetting;

  CartProductModel({this.id, this.categoryId, this.name, this.photo, this.price, this.discountPrice, this.vendorID, this.quantity, this.extrasPrice, this.variantInfo, this.extras, this.taxSetting});

  CartProductModel.fromJson(Map<String, dynamic> json) {
    id = json['id']?.toString();
    categoryId = (json['category_id'] ?? json['categoryId'])?.toString();
    name = json['name']?.toString();
    photo = json['photo']?.toString();
    price = (json['price'] ?? json['unitPrice'])?.toString() ?? "0.0";
    discountPrice = json['discountPrice']?.toString() ?? "0.0";
    vendorID = (json['vendorID'] ?? json['vendorId'])?.toString();
    quantity = json['quantity'] is int
        ? json['quantity'] as int
        : int.tryParse(json['quantity']?.toString() ?? '');
    extrasPrice = (json['extras_price'] ?? json['extrasPrice'])?.toString() ?? "0.0";

    extras = json['extras'] == "null" || json['extras'] == null
        ? null
        : json['extras'] is String
            ? List<dynamic>.from(jsonDecode(json['extras']))
            : List<dynamic>.from(json['extras']);

    final rawVariant = json['variant_info'] ?? json['variantInfo'];
    variantInfo = rawVariant == "null" || rawVariant == null
        ? null
        : rawVariant is String
            ? VariantInfo.fromJson(jsonDecode(rawVariant))
            : VariantInfo.fromJson(Map<String, dynamic>.from(rawVariant as Map));

    taxSetting = json['taxSetting'] == null
        ? []
        : json['taxSetting'] is String
            ? (jsonDecode(json['taxSetting']) as List).map((e) => TaxModel.fromJson(e)).toList()
            : json['taxSetting'] is List
                ? (json['taxSetting'] as List).map((e) => TaxModel.fromJson(e)).toList()
                : [];
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    data['id'] = id;
    data['category_id'] = categoryId;
    data['name'] = name;
    data['photo'] = photo;
    data['price'] = price;
    data['discountPrice'] = discountPrice;
    data['vendorID'] = vendorID;
    data['quantity'] = quantity;
    data['extras_price'] = extrasPrice;
    data['extras'] = extras;
    if (variantInfo != null) {
      data['variant_info'] = variantInfo?.toJson(); // Handle null value
    }
    // ✅ Convert List<Map> to String
    data['taxSetting'] = taxSetting == null ? [] : taxSetting!.map((e) => e.toJson()).toList();
    return data;
  }
}

class VariantInfo {
  String? variantId;
  String? variantPrice;
  String? variantSku;
  String? variantImage;
  Map<String, dynamic>? variantOptions;

  VariantInfo({this.variantId, this.variantPrice, this.variantSku, this.variantImage, this.variantOptions});

  VariantInfo.fromJson(Map<String, dynamic> json) {
    variantId = (json['variant_id'] ?? json['variantId'])?.toString() ?? '';
    variantPrice = (json['variant_price'] ?? json['variantPrice'])?.toString() ?? '0.0';
    variantSku = (json['variant_sku'] ?? json['variantSku'])?.toString() ?? '';
    variantImage = (json['variant_image'] ?? json['variantImage'])?.toString() ?? '';
    final rawOptions = json['variant_options'] ?? json['variantOptions'];
    variantOptions = rawOptions is Map ? Map<String, dynamic>.from(rawOptions) : {};
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    data['variant_id'] = variantId;
    data['variant_price'] = variantPrice;
    data['variant_sku'] = variantSku;
    data['variant_image'] = variantImage;
    data['variant_options'] = variantOptions;
    return data;
  }
}
