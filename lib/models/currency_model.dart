import 'package:driver/utils/timestamp.dart';

class CurrencyModel {
  Timestamp? createdAt;
  String? symbol;
  String? code;
  bool? enable;
  bool? symbolAtRight;
  String? name;
  int? decimalDigits;
  String? id;
  Timestamp? updatedAt;

  CurrencyModel({this.createdAt, this.symbol, this.code, this.enable, this.symbolAtRight, this.name, this.decimalDigits, this.id, this.updatedAt});

  CurrencyModel.fromJson(Map<String, dynamic> json) {
    createdAt = Timestamp.tryParse(json['createdAt']);
    symbol = json['symbol'];
    code = json['code'];
    enable = json['enable'] ?? json['isActive'];
    symbolAtRight = json['symbolAtRight'];
    name = json['name'];
    final rawDigits = json['decimal_degits'] ?? json['decimalDigits'];
    decimalDigits = rawDigits != null ? (rawDigits is num ? rawDigits.toInt() : int.tryParse(rawDigits.toString()) ?? 0) : 0;
    id = json['id'];
    updatedAt = Timestamp.tryParse(json['updatedAt']);
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    data['createdAt'] = createdAt;
    data['symbol'] = symbol;
    data['code'] = code;
    data['enable'] = enable;
    data['symbolAtRight'] = symbolAtRight;
    data['name'] = name;
    data['decimal_degits'] = decimalDigits;
    data['id'] = id;
    data['updatedAt'] = updatedAt;
    return data;
  }
}
