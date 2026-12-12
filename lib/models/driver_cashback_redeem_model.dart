import 'package:driver/utils/timestamp.dart';

class DriverCashbackRedeemModel {
  final String? id;
  final String? cashbackId;
  final String? userId;
  final String? orderId;
  final Timestamp? createdAt;

  DriverCashbackRedeemModel({
    this.id,
    this.cashbackId,
    this.userId,
    this.orderId,
    this.createdAt,
  });

  factory DriverCashbackRedeemModel.fromJson(Map<String, dynamic> json) {
    return DriverCashbackRedeemModel(
      id: json['id'],
      cashbackId: json['cashbackId'],
      userId: json['userId'],
      orderId: json['orderId'],
      createdAt: Timestamp.tryParse(json['createdAt']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'cashbackId': cashbackId,
      'userId': userId,
      'orderId': orderId,
      'createdAt': createdAt?.toJson(),
    };
  }
}
