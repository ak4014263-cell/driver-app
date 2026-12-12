import 'package:driver/utils/timestamp.dart';

class WithdrawalModel {
  String? amount;
  String? adminNote;
  String? note;
  String? id;
  Timestamp? paidDate;
  String? paymentStatus;
  String? vendorID;
  String? driverID;
  String? withdrawMethod;

  WithdrawalModel({this.amount, this.adminNote, this.note, this.id, this.paidDate,this.driverID ,this.paymentStatus, this.vendorID, this.withdrawMethod});

  WithdrawalModel.fromJson(Map<String, dynamic> json) {
    amount = json['amount'] == null ? "0.0" : json['amount'].toString();
    adminNote = json['adminNote'];
    note = json['note'];
    id = json['id'];
    paidDate = Timestamp.tryParse(json['paidDate'] ?? json['paidAt'] ?? json['createdAt']);
    paymentStatus = json['paymentStatus'] ?? json['status'];
    vendorID = json['vendorID'] ?? json['vendorId'];
    withdrawMethod = json['withdrawMethod'];
    driverID = json['driverID'] ?? json['userId'];
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    data['amount'] = amount;
    data['adminNote'] = adminNote;
    data['note'] = note;
    data['id'] = id;
    data['paidDate'] = paidDate?.toJson();
    data['paymentStatus'] = paymentStatus;
    data['vendorID'] = vendorID;
    data['driverID'] = driverID;
    data['withdrawMethod'] = withdrawMethod;
    return data;
  }
}
