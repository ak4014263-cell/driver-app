import 'package:driver/utils/timestamp.dart';

class WalletTransactionModel {
  String? userId;
  String? paymentMethod;
  double? amount;
  bool? isTopup;
  String? orderId;
  String? paymentStatus;
  Timestamp? date;
  String? id;
  String? transactionUser;
  String? note;

  WalletTransactionModel({
    this.userId,
    this.paymentMethod,
    this.amount,
    this.isTopup,
    this.orderId,
    this.paymentStatus,
    this.date,
    this.id,
    this.transactionUser,
    this.note,
  });

  WalletTransactionModel.fromJson(Map<String, dynamic> json) {
    id = json['id'];
    userId = json['user_id'] ?? json['userId'];
    paymentMethod = json['payment_method'] ?? json['paymentMethod'];
    amount = double.tryParse("${json['amount'] ?? 0.0}") ?? 0.0;
    isTopup = json['isTopUp'] ?? json['isTopup'];
    orderId = json['order_id'] ?? json['orderId'];
    paymentStatus = json['payment_status'] ?? json['paymentStatus'];
    date = Timestamp.tryParse(json['date'] ?? json['createdAt']);
    transactionUser = json['transactionUser'] ?? 'customer';
    note = json['note'] ?? 'Wallet Top-up';
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    data['id'] = id;
    data['user_id'] = userId;
    data['payment_method'] = paymentMethod;
    data['amount'] = amount;
    data['isTopUp'] = isTopup;
    data['order_id'] = orderId;
    data['payment_status'] = paymentStatus;
    data['date'] = date?.toJson();
    data['transactionUser'] = transactionUser;
    data['note'] = note;
    return data;
  }
}
