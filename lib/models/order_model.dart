import 'package:driver/constant/constant.dart';
import 'package:driver/utils/timestamp.dart';
import 'package:driver/models/cart_product_model.dart';
import 'package:driver/models/cashbackModel.dart';
import 'package:driver/models/driver_cashback_model.dart';
import 'package:driver/models/tax_model.dart';
import 'package:driver/models/user_model.dart';
import 'package:driver/models/vendor_model.dart';

class OrderModel {
  ShippingAddress? address;
  String? status;
  String? couponId;
  String? vendorID;
  String? driverID;
  num? discount;
  String? authorID;
  String? estimatedTimeToPrepare;
  Timestamp? createdAt;
  Timestamp? triggerDelivery;
  List<TaxModel>? taxSetting;
  List<TaxModel>? driverDeliveryTax;
  List<TaxModel>? packagingTax;
  List<TaxModel>? platformTax;
  String? paymentMethod;
  List<CartProductModel>? products;
  String? adminCommissionType;
  VendorModel? vendor;
  String? id;
  String? adminCommission;
  String? couponCode;
  Map<String, dynamic>? specialDiscount;
  String? deliveryCharge;
  Timestamp? scheduleTime;
  String? tipAmount;
  String? notes;
  UserModel? author;
  UserModel? driver;
  bool? takeAway;
  List<dynamic>? rejectedByDrivers;
  CashbackModel? cashback;
  DriverCashbackModel? driverCashback;
  bool? isFreeDelivery;
  bool? isPosOrder;
  String? taxScope;
  String? platformFee;
  String? offerId;
  /// Finer step text from the backend (Order Ready, Driver at Restaurant, ...). Status stays the same.
  String? stageLabel;
  bool reachedRestaurant = false;
  bool orderReady = false;
  bool handedOver = false;
  OrderModel(
      {this.address,
        this.status,
        this.couponId,
        this.vendorID,
        this.driverID,
        this.discount,
        this.authorID,
        this.estimatedTimeToPrepare,
        this.createdAt,
        this.triggerDelivery,
        this.taxSetting,
        this.paymentMethod,
        this.products,
        this.adminCommissionType,
        this.vendor,
        this.id,
        this.adminCommission,
        this.couponCode,
        this.specialDiscount,
        this.deliveryCharge,
        this.scheduleTime,
        this.tipAmount,
        this.notes,
        this.author,
        this.driver,
        this.takeAway,
        this.rejectedByDrivers,
        this.cashback,
        this.driverCashback,
        this.isFreeDelivery,
        this.driverDeliveryTax,
        this.packagingTax,
        this.platformTax,this.taxScope, this.platformFee,this.isPosOrder,this.offerId});

  static const Map<String, String> _statusMap = {
    'DRIVER_PENDING': Constant.driverPending,
    'DRIVER_ACCEPTED': Constant.driverAccepted,
    'ORDER_SHIPPED': Constant.orderShipped,
    'IN_TRANSIT': Constant.orderInTransit,
    'ORDER_COMPLETED': Constant.orderCompleted,
    'ORDER_CANCELLED': Constant.orderCancelled,
    'ORDER_REJECTED': Constant.orderRejected,
    'DRIVER_REJECTED': Constant.driverRejected,
    'NO_RIDER': Constant.noRiderAvailable,
    'ORDER_PLACED': Constant.orderPlaced,
    'ORDER_ACCEPTED': Constant.orderAccepted,
  };

  static String? _normalizeStatus(dynamic raw) {
    final s = raw?.toString();
    if (s == null) return null;
    return _statusMap[s] ?? s;
  }

  OrderModel.fromJson(Map<String, dynamic> json) {
    address = json['address'] != null ? ShippingAddress.fromJson(json['address']) : null;
    status = _normalizeStatus(json['status']);
    stageLabel = json['stageLabel']?.toString();
    final pd = json['partnerData'];
    if (pd is Map) {
      reachedRestaurant = pd['reachedAt'] != null;
      orderReady = pd['readyAt'] != null;
      handedOver = pd['handoverAt'] != null;
    }
    couponId = json['couponId'];
    vendorID = json['vendorID'] ?? json['vendorId'];
    driverID = json['driverID'] ?? json['driverId'];
    discount = json['discount'] is num
        ? json['discount']
        : num.tryParse(json['discount']?.toString() ?? '');
    authorID = json['authorID'] ?? json['customerId'];
    estimatedTimeToPrepare = json['estimatedTimeToPrepare'];
    createdAt = Timestamp.tryParse(json['createdAt']);
    triggerDelivery = Timestamp.tryParse(json['triggerDelevery'] ?? json['triggerDelivery']) ?? Timestamp.now();
    paymentMethod = json['payment_method'] ?? json['paymentMethod'];
    final rawProducts = json['products'] ?? json['items'];
    if (rawProducts is List) {
      products = <CartProductModel>[];
      for (final v in rawProducts) {
        if (v is Map<String, dynamic>) {
          products!.add(CartProductModel.fromJson(v));
        }
      }
    }
    adminCommissionType = json['adminCommissionType'];
    vendor = json['vendor'] != null ? VendorModel.fromJson(json['vendor']) : null;
    id = json['id'];
    adminCommission = json['adminCommission']?.toString();
    couponCode = json['couponCode'];
    specialDiscount = json['specialDiscount'];
    final rawDeliveryCharge = json['deliveryCharge']?.toString() ?? '';
    deliveryCharge = rawDeliveryCharge.isEmpty ? '0.0' : rawDeliveryCharge;
    scheduleTime = Timestamp.tryParse(json['scheduleTime']);
    final rawTip = (json['tip_amount'] ?? json['tipAmount'])?.toString() ?? '';
    tipAmount = rawTip.isEmpty ? '0.0' : rawTip;
    notes = json['notes'];
    final rawAuthor = json['author'] ?? json['customer'];
    author = rawAuthor != null ? UserModel.fromJson(rawAuthor) : null;
    driver = json['driver'] != null ? UserModel.fromJson(json['driver']) : null;
    takeAway = json['takeAway'];
    rejectedByDrivers = json['rejectedByDrivers'] ?? [];
    cashback = json['cashback'] != null ? CashbackModel.fromJson(json['cashback']) : null;
    driverCashback = json['driverCashback'] != null ? DriverCashbackModel.fromJson(json['driverCashback']) : null;
    isFreeDelivery = json['isFreeDelivery'] ?? false;
    if (json['taxSetting'] != null) {
      taxSetting = <TaxModel>[];
      json['taxSetting'].forEach((v) {
        taxSetting!.add(TaxModel.fromJson(v));
      });
    }
    if (json['platformTax'] != null) {
      platformTax = <TaxModel>[];
      json['platformTax'].forEach((v) {
        platformTax!.add(TaxModel.fromJson(v));
      });
    }
    if (json['packagingTax'] != null) {
      packagingTax = <TaxModel>[];
      json['packagingTax'].forEach((v) {
        packagingTax!.add(TaxModel.fromJson(v));
      });
    }

    if (json['driverDeliveryTax'] != null) {
      driverDeliveryTax = <TaxModel>[];
      json['driverDeliveryTax'].forEach((v) {
        driverDeliveryTax!.add(TaxModel.fromJson(v));
      });
    }
    taxScope = json['taxScope'];
    platformFee = json['platformFee']?.toString();
    isPosOrder = json['isPosOrder'] ?? false;
    offerId = json['offerId']?.toString();
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    if (address != null) {
      data['address'] = address!.toJson();
    }
    data['status'] = status;
    data['couponId'] = couponId;
    data['vendorID'] = vendorID;
    data['driverID'] = driverID;
    data['discount'] = discount;
    data['authorID'] = authorID;
    data['estimatedTimeToPrepare'] = estimatedTimeToPrepare;
    data['createdAt'] = createdAt?.toJson();
    data['triggerDelivery'] = triggerDelivery?.toJson();
    data['payment_method'] = paymentMethod;
    if (products != null) {
      data['products'] = products!.map((v) => v.toJson()).toList();
    }
    data['adminCommissionType'] = adminCommissionType;
    if (vendor != null) {
      data['vendor'] = vendor!.toJson();
    }
    data['id'] = id;
    data['adminCommission'] = adminCommission;
    data['couponCode'] = couponCode;
    data['specialDiscount'] = specialDiscount;
    data['deliveryCharge'] = deliveryCharge;
    data['scheduleTime'] = scheduleTime?.toJson();
    data['tip_amount'] = tipAmount;
    data['notes'] = notes;
    if (author != null) {
      data['author'] = author!.toJson();
    }
    if (driver != null) {
      data['driver'] = driver!.toJson();
    }
    data['takeAway'] = takeAway;
    data['rejectedByDrivers'] = rejectedByDrivers;
    data['cashback'] = cashback?.toJson();
    data['driverCashback'] = driverCashback?.toJson();
    data['isFreeDelivery'] = isFreeDelivery ?? false;
    if (taxSetting != null) {
      data['taxSetting'] = taxSetting!.map((v) => v.toJson()).toList();
    }
    if (platformTax != null) {
      data['platformTax'] = platformTax!.map((v) => v.toJson()).toList();
    }
    if (packagingTax != null) {
      data['packagingTax'] = packagingTax!.map((v) => v.toJson()).toList();
    }
    if (driverDeliveryTax != null) {
      data['driverDeliveryTax'] = driverDeliveryTax!.map((v) => v.toJson()).toList();
    }
    data['taxScope'] = taxScope;
    data['platformFee'] = platformFee;
    data['isPosOrder'] = isPosOrder ?? false;
    if (offerId != null) {
      data['offerId'] = offerId;
    }
    return data;
  }
}
