import 'package:driver/utils/timestamp.dart';
import 'package:driver/constant/constant.dart';
import 'package:driver/models/subscription_plan_model.dart';

class UserModel {
  String? id;
  String? firstName;
  String? lastName;
  String? email;
  String? profilePictureURL;
  String? fcmToken;
  String? countryCode;
  String? countryISOCode;
  String? phoneNumber;
  num? walletAmount;
  bool? active;
  bool? isActive;
  bool? isDocumentVerify;
  Timestamp? createdAt;
  String? role;
  UserLocation? location;
  UserBankDetails? userBankDetails;
  List<ShippingAddress>? shippingAddress;
  String? carName;
  String? carNumber;
  String? carPictureURL;
  List<dynamic>? inProgressOrderID;
  List<dynamic>? orderRequestData;
  String? vendorID;
  String? zoneId;
  num? rotation;
  String? appIdentifier;
  String? provider;
  String? subscriptionPlanId;
  Timestamp? subscriptionExpiryDate;
  SubscriptionPlanModel? subscriptionPlan;
  bool? isAutoVerify;

  UserModel({
    this.id,
    this.firstName,
    this.lastName,
    this.active,
    this.isActive,
    this.isDocumentVerify,
    this.email,
    this.profilePictureURL,
    this.fcmToken,
    this.countryCode,
    this.countryISOCode,
    this.phoneNumber,
    this.walletAmount,
    this.createdAt,
    this.role,
    this.location,
    this.shippingAddress,
    this.carName,
    this.carNumber,
    this.carPictureURL,
    this.inProgressOrderID,
    this.orderRequestData,
    this.vendorID,
    this.zoneId,
    this.rotation,
    this.appIdentifier,
    this.provider,
    this.subscriptionPlanId,
    this.subscriptionExpiryDate,
    this.subscriptionPlan,
    this.isAutoVerify,
  });

  String fullName() {
    return "${firstName ?? ''} ${lastName ?? ''}";
  }

  static num? _parseNum(dynamic value) {
    if (value == null) return null;
    if (value is num) return value;
    if (value is String) return num.tryParse(value);
    return null;
  }

  UserModel.fromJson(Map<String, dynamic> json) {
    id = json['id'];
    email = json['email'];
    firstName = json['firstName'];
    lastName = json['lastName'];
    profilePictureURL = json['profilePictureURL'] ?? json['profilePictureUrl'];
    fcmToken = json['fcmToken'];
    countryCode = json['countryCode'];
    countryISOCode = json['countryISOCode'] ?? json['countryIsoCode'];
    phoneNumber = json['phoneNumber'];
    walletAmount = _parseNum(json['wallet_amount'] ?? json['walletAmount']) ?? 0;
    createdAt = Timestamp.tryParse(json['createdAt']);
    active = json['active'];
    isActive = json['isActive'] ?? json['isOnline'];
    isDocumentVerify = json['isDocumentVerify'] ?? json['isDocumentVerified'] ?? false;
    role = json['role'] ?? 'user';
    location = json['location'] != null ? UserLocation.fromJson(json['location']) : null;
    final rawBank = json['userBankDetails'] ?? json['bankDetails'];
    userBankDetails = rawBank != null ? UserBankDetails.fromJson(rawBank) : null;
    final rawAddresses = json['shippingAddress'] ?? json['addresses'];
    if (rawAddresses is List) {
      shippingAddress = <ShippingAddress>[];
      for (final v in rawAddresses) {
        if (v is Map<String, dynamic>) {
          shippingAddress!.add(ShippingAddress.fromJson(v));
        }
      }
    }
    carName = json['carName'];
    carNumber = json['carNumber'];
    carPictureURL = json['carPictureURL'] ?? json['carPictureUrl'];
    inProgressOrderID = json['inProgressOrderID'] ?? [];
    orderRequestData = json['orderRequestData'] ?? [];
    vendorID = json['vendorID'] ?? json['vendorId'] ?? '';
    zoneId = json['zoneId'] ?? '';
    rotation = _parseNum(json['rotation']);
    appIdentifier = json['appIdentifier'];
    provider = json['provider'];
    subscriptionPlanId = json['subscriptionPlanId'];
    subscriptionExpiryDate = Timestamp.tryParse(json['subscriptionExpiryDate']);
    final rawPlan = json['subscription_plan'] ?? json['subscriptionPlan'];
    subscriptionPlan = rawPlan != null ? SubscriptionPlanModel.fromJson(rawPlan) : null;
    isAutoVerify = json['isAutoVerify'];
  }

  Map<String, dynamic> toUpdateMeJson() {
    return {
      if (firstName != null) 'firstName': firstName,
      if (lastName != null) 'lastName': lastName,
      if (email != null) 'email': email,
      if (profilePictureURL != null) 'profilePictureUrl': profilePictureURL,
      if (countryCode != null) 'countryCode': countryCode,
      if (countryISOCode != null) 'countryIsoCode': countryISOCode,
      if (phoneNumber != null) 'phoneNumber': phoneNumber,
      if (fcmToken != null) 'fcmToken': fcmToken,
      if (appIdentifier != null) 'appIdentifier': appIdentifier,
      'zoneId': (zoneId != null && zoneId!.isNotEmpty) ? zoneId : null,
      if (userBankDetails != null) 'bankDetails': userBankDetails!.toJson(),
      if (role == Constant.userRoleDriver) ...{
        if (carName != null) 'carName': carName,
        if (carNumber != null) 'carNumber': carNumber,
        if (carPictureURL != null) 'carPictureUrl': carPictureURL,
      },
    };
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    data['id'] = id;
    data['email'] = email;
    data['firstName'] = firstName;
    data['lastName'] = lastName;
    data['profilePictureURL'] = profilePictureURL;
    data['fcmToken'] = fcmToken;
    data['countryCode'] = countryCode;
    data['countryISOCode'] = countryISOCode;
    data['phoneNumber'] = phoneNumber;
    data['wallet_amount'] = walletAmount ?? 0;
    data['createdAt'] = createdAt?.toJson();
    data['active'] = active;
    data['isActive'] = isActive;
    data['role'] = role;
    data['isDocumentVerify'] = isDocumentVerify;
    data['zoneId'] = zoneId;

    if (location != null) {
      data['location'] = location!.toJson();
    }
    if (userBankDetails != null) {
      data['userBankDetails'] = userBankDetails!.toJson();
    }
    if (shippingAddress != null) {
      data['shippingAddress'] = shippingAddress!.map((v) => v.toJson()).toList();
    }
    if (role == Constant.userRoleDriver) {
      data['vendorID'] = vendorID;
      data['carName'] = carName;
      data['carNumber'] = carNumber;
      data['carPictureURL'] = carPictureURL;
      data['inProgressOrderID'] = inProgressOrderID;
      data['orderRequestData'] = orderRequestData;
      data['rotation'] = rotation;
    }
    if (role == Constant.userRoleVendor) {
      data['vendorID'] = vendorID;
      data['subscriptionPlanId'] = subscriptionPlanId;
      data['subscriptionExpiryDate'] = subscriptionExpiryDate?.toJson();
      data['subscription_plan'] = subscriptionPlan?.toJson();
    }
    data['appIdentifier'] = appIdentifier;
    data['provider'] = provider;
    data['isAutoVerify'] = isAutoVerify;
    return data;
  }
}

class UserLocation {
  double? latitude;
  double? longitude;

  UserLocation({this.latitude, this.longitude});

  UserLocation.fromJson(dynamic json) {
    if (json == null) return;
    // Firestore may store a GeoPoint or a plain {latitude, longitude} map.
    if (json is GeoPoint) {
      latitude = json.latitude;
      longitude = json.longitude;
      return;
    }
    if (json is Map) {
      final lat = json['latitude'] ?? json['_latitude'];
      final lng = json['longitude'] ?? json['_longitude'];
      latitude = lat == null ? null : double.tryParse(lat.toString());
      longitude = lng == null ? null : double.tryParse(lng.toString());
    }
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    data['latitude'] = latitude;
    data['longitude'] = longitude;
    return data;
  }
}

class ShippingAddress {
  String? id;
  String? address;
  String? addressAs;
  String? landmark;
  String? locality;
  UserLocation? location;
  bool? isDefault;

  ShippingAddress({this.address, this.landmark, this.locality, this.location, this.isDefault, this.addressAs, this.id});

  ShippingAddress.fromJson(Map<String, dynamic> json) {
    id = json['id'];
    address = json['address'];
    landmark = json['landmark'];
    locality = json['locality'];
    isDefault = json['isDefault'];
    addressAs = json['addressAs'];
    if (json['location'] != null) {
      location = UserLocation.fromJson(json['location']);
    } else if (json['latitude'] != null && json['longitude'] != null) {
      // The backend stores flat latitude/longitude on the address.
      location = UserLocation.fromJson({'latitude': json['latitude'], 'longitude': json['longitude']});
    }
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    data['id'] = id;
    data['address'] = address;
    data['landmark'] = landmark;
    data['locality'] = locality;
    data['isDefault'] = isDefault;
    data['addressAs'] = addressAs;
    if (location != null) {
      data['location'] = location!.toJson();
    }
    return data;
  }

  String getFullAddress() {
    return '${address == null || address!.isEmpty ? "" : address} $locality ${landmark == null || landmark!.isEmpty ? "" : landmark.toString()}';
  }
}

class UserBankDetails {
  String bankName;
  String branchName;
  String holderName;
  String accountNumber;
  String otherDetails;

  UserBankDetails({
    this.bankName = '',
    this.otherDetails = '',
    this.branchName = '',
    this.accountNumber = '',
    this.holderName = '',
  });

  factory UserBankDetails.fromJson(Map<String, dynamic> parsedJson) {
    return UserBankDetails(
      bankName: parsedJson['bankName'] ?? '',
      branchName: parsedJson['branchName'] ?? '',
      holderName: parsedJson['holderName'] ?? '',
      accountNumber: parsedJson['accountNumber'] ?? '',
      otherDetails: parsedJson['otherDetails'] ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'bankName': bankName,
      'branchName': branchName,
      'holderName': holderName,
      'accountNumber': accountNumber,
      'otherDetails': otherDetails,
    };
  }
}
