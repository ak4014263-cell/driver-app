import 'package:driver/utils/timestamp.dart';
import 'package:driver/app/order_list_screen/order_details_screen.dart';
import 'package:driver/app/wallet_screen/payment_list_screen.dart';
import 'package:driver/constant/show_toast_dialog.dart';
import 'package:driver/controllers/wallet_controller.dart';
import 'package:driver/models/order_model.dart';

import 'package:driver/utils/translation_notifier.dart';
import 'package:driver/widget/translated_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import 'package:driver/constant/constant.dart';
import 'package:driver/models/wallet_transaction_model.dart';
import 'package:driver/models/withdrawal_model.dart';
import 'package:driver/themes/app_them_data.dart';
import 'package:driver/themes/responsive.dart';
import 'package:driver/themes/round_button_fill.dart';
import 'package:driver/themes/text_field_widget.dart';
import 'package:driver/utils/dark_theme_provider.dart';
import 'package:driver/utils/fire_store_utils.dart';
import 'package:driver/widget/my_separator.dart';

class WalletScreen extends StatelessWidget {
  final bool? isAppBarShow;

  const WalletScreen({super.key, required this.isAppBarShow});

  @override
  Widget build(BuildContext context) {
    final themeChange = Provider.of<DarkThemeProvider>(context);
    return GetX(
        init: WalletController(),
        builder: (controller) {
          return Scaffold(
            appBar: isAppBarShow == true
                ? AppBar(
                    backgroundColor: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey50,
                    centerTitle: false,
                    iconTheme: IconThemeData(color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900, size: 20),
                    title: TranslatedText(
                      "Wallet",
                      style: TextStyle(color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900, fontSize: 18, fontFamily: AppThemeData.medium),
                    ),
                  )
                : null,
            body: controller.isLoading.value
                ? Constant.loader()
                : Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        child: Container(
                          width: Responsive.width(100, context),
                          decoration: const BoxDecoration(
                            borderRadius: BorderRadius.all(Radius.circular(20)),
                            image: DecorationImage(
                              image: AssetImage("assets/images/wallet.png"),
                              fit: BoxFit.fill,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                            child: Column(
                              children: [
                                TranslatedText(
                                  "My Wallet",
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey900,
                                    fontSize: 16,
                                    overflow: TextOverflow.ellipsis,
                                    fontFamily: AppThemeData.regular,
                                  ),
                                ),
                                Text(
                                  Constant.amountShow(amount: "${controller.userModel.value.walletAmount}"),
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey900,
                                    fontSize: 40,
                                    overflow: TextOverflow.ellipsis,
                                    fontFamily: AppThemeData.bold,
                                  ),
                                ),
                                const SizedBox(
                                  height: 20,
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: RoundedButtonFill(
                                          title: "Withdraw",
                                          width: 24,
                                          height: 5.5,
                                          color: AppThemeData.grey50,
                                          textColor: AppThemeData.grey900,
                                          borderRadius: 200,
                                          onPress: () {
                                            if ((Constant.userModel!.userBankDetails != null && Constant.userModel!.userBankDetails!.accountNumber.isNotEmpty) ||
                                                controller.withdrawMethodModel.value.id != null) {
                                              controller.amountTextFieldController.value.text = '';
                                              controller.noteTextFieldController.value.text = '';
                                              withdrawalCardBottomSheet(context, controller);
                                            } else {
                                              ShowToastDialog.showToast("Please enter payment method");
                                            }
                                          },
                                        ),
                                      ),
                                      const SizedBox(
                                        width: 20,
                                      ),
                                      Expanded(
                                        child: RoundedButtonFill(
                                          title: "Top up",
                                          width: 24,
                                          height: 5.5,
                                          borderRadius: 200,
                                          color: AppThemeData.driverApp300,
                                          textColor: AppThemeData.grey50,
                                          onPress: () async {
                                            await Get.to(const PaymentListScreen());
                                            await controller.getWalletTransaction();
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              ],
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: ValueListenableBuilder(
                            valueListenable: TranslationNotifier.refresh,
                            builder: (_, __, ___) {
                              return DefaultTabController(
                                length: 2,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    TabBar(
                                      onTap: (value) {
                                        controller.selectedTabIndex.value = value;
                                      },
                                      tabAlignment: TabAlignment.start,
                                      labelStyle: const TextStyle(fontFamily: AppThemeData.semiBold),
                                      labelColor: themeChange.getThem() ? AppThemeData.secondary300 : AppThemeData.secondary300,
                                      unselectedLabelStyle: const TextStyle(fontFamily: AppThemeData.medium),
                                      unselectedLabelColor: themeChange.getThem() ? AppThemeData.grey400 : AppThemeData.grey500,
                                      indicatorColor: AppThemeData.secondary300,
                                      indicatorWeight: 1,
                                      isScrollable: true,
                                      dividerColor: Colors.transparent,
                                      tabs: [
                                        // Tab(
                                        //   text: "Transaction History",
                                        // ),
                                        Tab(
                                          text: "Top up History".tr,
                                        ),
                                        Tab(
                                          text: "Withdrawal History".tr,
                                        ),
                                      ],
                                    ),
                                    Expanded(
                                      child: TabBarView(
                                        children: [
                                          // Padding(
                                          //   padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                          //   child: Column(
                                          //     crossAxisAlignment: CrossAxisAlignment.start,
                                          //     children: [
                                          //       SizedBox(
                                          //         width: 120,
                                          //         child: DropdownButtonFormField<String>(
                                          //             isExpanded: true,
                                          //             borderRadius: const BorderRadius.all(Radius.circular(0)),
                                          //             hint: TranslatedText(
                                          //               'Select zone',
                                          //               style: TextStyle(
                                          //                 fontSize: 14,
                                          //                 color: themeChange.getThem() ? AppThemeData.grey700 : AppThemeData.grey700,
                                          //                 fontFamily: AppThemeData.regular,
                                          //               ),
                                          //             ),
                                          //             decoration: InputDecoration(
                                          //               errorStyle: const TextStyle(color: Colors.red),
                                          //               isDense: true,
                                          //               filled: true,
                                          //               fillColor: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey50,
                                          //               disabledBorder: UnderlineInputBorder(
                                          //                 borderRadius: const BorderRadius.all(Radius.circular(400)),
                                          //                 borderSide: BorderSide(color: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey50, width: 1),
                                          //               ),
                                          //               focusedBorder: OutlineInputBorder(
                                          //                 borderRadius: const BorderRadius.all(Radius.circular(400)),
                                          //                 borderSide: BorderSide(color: themeChange.getThem() ? AppThemeData.secondary300 : AppThemeData.secondary300, width: 1),
                                          //               ),
                                          //               enabledBorder: OutlineInputBorder(
                                          //                 borderRadius: const BorderRadius.all(Radius.circular(400)),
                                          //                 borderSide: BorderSide(color: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey50, width: 1),
                                          //               ),
                                          //               errorBorder: OutlineInputBorder(
                                          //                 borderRadius: const BorderRadius.all(Radius.circular(400)),
                                          //                 borderSide: BorderSide(color: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey50, width: 1),
                                          //               ),
                                          //               border: OutlineInputBorder(
                                          //                 borderRadius: const BorderRadius.all(Radius.circular(400)),
                                          //                 borderSide: BorderSide(color: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey50, width: 1),
                                          //               ),
                                          //             ),
                                          //             initialValue: controller.selectedDropDownValue.value,
                                          //             onChanged: (value) {
                                          //               controller.selectedDropDownValue.value = value!;
                                          //               controller.update();
                                          //             },
                                          //             style: TextStyle(fontSize: 14, color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900, fontFamily: AppThemeData.medium),
                                          //             items: controller.dropdownValue.map((item) {
                                          //               return DropdownMenuItem<String>(
                                          //                 value: item,
                                          //                 child: TranslatedText(item.toString()),
                                          //               );
                                          //             }).toList()),
                                          //       ),
                                          //       const SizedBox(
                                          //         height: 10,
                                          //       ),
                                          //       Expanded(
                                          //         child: Container(
                                          //           decoration: ShapeDecoration(
                                          //             color: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey50,
                                          //             shape: RoundedRectangleBorder(
                                          //               borderRadius: BorderRadius.circular(12),
                                          //             ),
                                          //           ),
                                          //           child: Padding(
                                          //             padding: const EdgeInsets.all(8.0),
                                          //             child: transactionCardForOrder(
                                          //               themeChange,
                                          //               controller.selectedDropDownValue.value == "Daily"
                                          //                   ? controller.dailyEarningList
                                          //                   : controller.selectedDropDownValue.value == "Monthly"
                                          //                       ? controller.monthlyEarningList
                                          //                       : controller.yearlyEarningList,
                                          //             ),
                                          //           ),
                                          //         ),
                                          //       )
                                          //     ],
                                          //   ),
                                          // ),
                                          RefreshIndicator(
                                            onRefresh: () => controller.getWalletTransaction(),
                                            child: controller.walletTopTransactionList.isEmpty
                                                ? ListView(
                                                    physics: const AlwaysScrollableScrollPhysics(),
                                                    children: [
                                                      SizedBox(
                                                        height: MediaQuery.of(context).size.height * 0.4,
                                                        child: Constant.showEmptyView(message: "Transaction history not found"),
                                                      ),
                                                    ],
                                                  )
                                                : Padding(
                                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                                    child: Container(
                                                      decoration: ShapeDecoration(
                                                        color: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey50,
                                                        shape: RoundedRectangleBorder(
                                                          borderRadius: BorderRadius.circular(12),
                                                        ),
                                                      ),
                                                      child: Padding(
                                                        padding: const EdgeInsets.all(8.0),
                                                        child: ListView.separated(
                                                          physics: const AlwaysScrollableScrollPhysics(),
                                                          padding: EdgeInsets.zero,
                                                          shrinkWrap: true,
                                                          itemCount: controller.walletTopTransactionList.length,
                                                          itemBuilder: (context, index) {
                                                            WalletTransactionModel walletTractionModel = controller.walletTopTransactionList[index];
                                                            return transactionCard(controller, themeChange, walletTractionModel);
                                                          },
                                                          separatorBuilder: (BuildContext context, int index) {
                                                            return Padding(
                                                              padding: const EdgeInsets.symmetric(vertical: 5),
                                                              child: MySeparator(color: themeChange.getThem() ? AppThemeData.grey700 : AppThemeData.grey200),
                                                            );
                                                          },
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                          ),
                                          RefreshIndicator(
                                            onRefresh: () => controller.getWalletTransaction(),
                                            child: controller.withdrawalList.isEmpty
                                                ? ListView(
                                                    physics: const AlwaysScrollableScrollPhysics(),
                                                    children: [
                                                      SizedBox(
                                                        height: MediaQuery.of(context).size.height * 0.4,
                                                        child: Constant.showEmptyView(message: "Withdrawal history not found"),
                                                      ),
                                                    ],
                                                  )
                                                : Padding(
                                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                                    child: Container(
                                                      decoration: ShapeDecoration(
                                                        color: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey50,
                                                        shape: RoundedRectangleBorder(
                                                          borderRadius: BorderRadius.circular(12),
                                                        ),
                                                      ),
                                                      child: Padding(
                                                        padding: const EdgeInsets.all(8.0),
                                                        child: ListView.separated(
                                                          physics: const AlwaysScrollableScrollPhysics(),
                                                          padding: EdgeInsets.zero,
                                                          shrinkWrap: true,
                                                          itemCount: controller.withdrawalList.length,
                                                          itemBuilder: (context, index) {
                                                            WithdrawalModel walletTractionModel = controller.withdrawalList[index];
                                                            return transactionCardWithdrawal(controller, themeChange, walletTractionModel);
                                                          },
                                                          separatorBuilder: (BuildContext context, int index) {
                                                            return Padding(
                                                              padding: const EdgeInsets.symmetric(vertical: 5),
                                                              child: MySeparator(color: themeChange.getThem() ? AppThemeData.grey700 : AppThemeData.grey200),
                                                            );
                                                          },
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                          ),
                                        ],
                                      ),
                                    )
                                  ],
                                ),
                              );
                            }),
                      ),
                    ],
                  ),
          );
        });
  }

  Future withdrawalCardBottomSheet(BuildContext context, WalletController controller) {
    return showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        isDismissible: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(30),
          ),
        ),
        clipBehavior: Clip.antiAliasWithSaveLayer,
        builder: (context) => FractionallySizedBox(
              heightFactor: 0.8,
              child: StatefulBuilder(builder: (context1, setState) {
                final themeChange = Provider.of<DarkThemeProvider>(context);
                return Obx(
                  () => Scaffold(
                    body: SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TranslatedText(
                                      "Withdrawal",
                                      style: TextStyle(color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800, fontSize: 18, fontFamily: AppThemeData.semiBold),
                                    ),
                                  ),
                                  InkWell(
                                      onTap: () {
                                        Get.back();
                                      },
                                      child: const Icon(Icons.close)),
                                ],
                              ),
                            ),
                            TextFieldWidget(
                              title: 'Withdrawal amount',
                              controller: controller.amountTextFieldController.value,
                              hintText: 'Enter withdrawal amount',
                              textInputType: const TextInputType.numberWithOptions(signed: true, decimal: true),
                              textInputAction: TextInputAction.done,
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(RegExp('[0-9]')),
                              ],
                              prefix: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                child: TranslatedText(
                                  "${Constant.currencyModel!.symbol}",
                                  style: TextStyle(color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900, fontFamily: AppThemeData.semiBold, fontSize: 18),
                                ),
                              ),
                            ),
                            TextFieldWidget(
                              title: 'Notes',
                              controller: controller.noteTextFieldController.value,
                              hintText: 'Add Notes',
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: TranslatedText(
                                "Select Withdraw Method",
                                style: TextStyle(color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800, fontSize: 16, fontFamily: AppThemeData.medium),
                              ),
                            ),
                            Container(
                              decoration: BoxDecoration(borderRadius: const BorderRadius.all(Radius.circular(20)), color: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey50),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                child: Column(
                                  children: [
                                    Constant.userModel!.userBankDetails == null || Constant.userModel!.userBankDetails!.accountNumber.isEmpty
                                        ? const SizedBox()
                                        : InkWell(
                                            onTap: () {
                                              controller.selectedValue.value = 0;
                                            },
                                            child: Row(
                                              children: [
                                                Container(
                                                  width: 50,
                                                  height: 50,
                                                  decoration: ShapeDecoration(
                                                    shape: RoundedRectangleBorder(
                                                      side: BorderSide(width: 1, color: themeChange.getThem() ? AppThemeData.grey700 : AppThemeData.grey200),
                                                      borderRadius: BorderRadius.circular(8),
                                                    ),
                                                  ),
                                                  child: Padding(
                                                    padding: const EdgeInsets.all(10),
                                                    child: SvgPicture.asset("assets/icons/ic_building_four.svg"),
                                                  ),
                                                ),
                                                const SizedBox(
                                                  width: 10,
                                                ),
                                                Expanded(
                                                  child: TranslatedText(
                                                    "Bank Transfer",
                                                    style: TextStyle(color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900, fontSize: 16, fontFamily: AppThemeData.medium),
                                                  ),
                                                ),
                                                Radio(
                                                  value: 0,
                                                  groupValue: controller.selectedValue.value,
                                                  activeColor: AppThemeData.secondary300,
                                                  onChanged: (value) {
                                                    controller.selectedValue.value = value!;
                                                  },
                                                ),
                                              ],
                                            ),
                                          ),
                                    const SizedBox(
                                      height: 10,
                                    ),
                                    controller.withdrawMethodModel.value.flutterWave == null || (controller.flutterWaveModel.value.isWithdrawEnabled == false)
                                        ? const SizedBox()
                                        : InkWell(
                                            onTap: () {
                                              controller.selectedValue.value = 1;
                                            },
                                            child: Row(
                                              children: [
                                                Container(
                                                  width: 50,
                                                  height: 50,
                                                  decoration: ShapeDecoration(
                                                    shape: RoundedRectangleBorder(
                                                      side: BorderSide(width: 1, color: themeChange.getThem() ? AppThemeData.grey700 : AppThemeData.grey200),
                                                      borderRadius: BorderRadius.circular(8),
                                                    ),
                                                  ),
                                                  child: Padding(
                                                    padding: const EdgeInsets.all(10),
                                                    child: Image.asset("assets/images/flutterwave.png"),
                                                  ),
                                                ),
                                                const SizedBox(
                                                  width: 10,
                                                ),
                                                Expanded(
                                                  child: TranslatedText(
                                                    "Flutter wave",
                                                    style: TextStyle(color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900, fontSize: 16, fontFamily: AppThemeData.medium),
                                                  ),
                                                ),
                                                Radio(
                                                  value: 1,
                                                  groupValue: controller.selectedValue.value,
                                                  activeColor: AppThemeData.secondary300,
                                                  onChanged: (value) {
                                                    controller.selectedValue.value = value!;
                                                  },
                                                ),
                                              ],
                                            ),
                                          ),
                                    const SizedBox(
                                      height: 10,
                                    ),
                                    controller.withdrawMethodModel.value.paypal == null || (controller.payPalModel.value.isWithdrawEnabled == false)
                                        ? const SizedBox()
                                        : InkWell(
                                            onTap: () {
                                              controller.selectedValue.value = 2;
                                            },
                                            child: Row(
                                              children: [
                                                Container(
                                                  width: 50,
                                                  height: 50,
                                                  decoration: ShapeDecoration(
                                                    shape: RoundedRectangleBorder(
                                                      side: BorderSide(width: 1, color: themeChange.getThem() ? AppThemeData.grey700 : AppThemeData.grey200),
                                                      borderRadius: BorderRadius.circular(8),
                                                    ),
                                                  ),
                                                  child: Padding(
                                                    padding: const EdgeInsets.all(10),
                                                    child: Image.asset("assets/images/paypal.png"),
                                                  ),
                                                ),
                                                const SizedBox(
                                                  width: 10,
                                                ),
                                                Expanded(
                                                  child: TranslatedText(
                                                    "PayPal",
                                                    style: TextStyle(color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900, fontSize: 16, fontFamily: AppThemeData.medium),
                                                  ),
                                                ),
                                                Radio(
                                                  value: 2,
                                                  groupValue: controller.selectedValue.value,
                                                  activeColor: AppThemeData.secondary300,
                                                  onChanged: (value) {
                                                    controller.selectedValue.value = value!;
                                                  },
                                                ),
                                              ],
                                            ),
                                          ),
                                    const SizedBox(
                                      height: 10,
                                    ),
                                    controller.withdrawMethodModel.value.razorpay == null || (controller.razorPayModel.value.isWithdrawEnabled == false)
                                        ? const SizedBox()
                                        : InkWell(
                                            onTap: () {
                                              controller.selectedValue.value = 3;
                                            },
                                            child: Row(
                                              children: [
                                                Container(
                                                  width: 50,
                                                  height: 50,
                                                  decoration: ShapeDecoration(
                                                    shape: RoundedRectangleBorder(
                                                      side: BorderSide(width: 1, color: themeChange.getThem() ? AppThemeData.grey700 : AppThemeData.grey200),
                                                      borderRadius: BorderRadius.circular(8),
                                                    ),
                                                  ),
                                                  child: Padding(
                                                    padding: const EdgeInsets.all(10),
                                                    child: Image.asset("assets/images/razorpay.png"),
                                                  ),
                                                ),
                                                const SizedBox(
                                                  width: 10,
                                                ),
                                                Expanded(
                                                  child: TranslatedText(
                                                    "RazorPay",
                                                    style: TextStyle(color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900, fontSize: 16, fontFamily: AppThemeData.medium),
                                                  ),
                                                ),
                                                Radio(
                                                  value: 3,
                                                  groupValue: controller.selectedValue.value,
                                                  activeColor: AppThemeData.secondary300,
                                                  onChanged: (value) {
                                                    controller.selectedValue.value = value!;
                                                  },
                                                ),
                                              ],
                                            ),
                                          ),
                                    const SizedBox(
                                      height: 10,
                                    ),
                                    controller.withdrawMethodModel.value.stripe == null || (controller.stripeModel.value.isWithdrawEnabled == false)
                                        ? const SizedBox()
                                        : InkWell(
                                            onTap: () {
                                              controller.selectedValue.value = 4;
                                            },
                                            child: Row(
                                              children: [
                                                Container(
                                                  width: 50,
                                                  height: 50,
                                                  decoration: ShapeDecoration(
                                                    shape: RoundedRectangleBorder(
                                                      side: BorderSide(width: 1, color: themeChange.getThem() ? AppThemeData.grey700 : AppThemeData.grey200),
                                                      borderRadius: BorderRadius.circular(8),
                                                    ),
                                                  ),
                                                  child: Padding(
                                                    padding: const EdgeInsets.all(10),
                                                    child: Image.asset("assets/images/stripe.png"),
                                                  ),
                                                ),
                                                const SizedBox(
                                                  width: 10,
                                                ),
                                                Expanded(
                                                  child: TranslatedText(
                                                    "Stripe",
                                                    style: TextStyle(color: themeChange.getThem() ? AppThemeData.grey50 : AppThemeData.grey900, fontSize: 16, fontFamily: AppThemeData.medium),
                                                  ),
                                                ),
                                                Radio(
                                                  value: 4,
                                                  groupValue: controller.selectedValue.value,
                                                  activeColor: AppThemeData.secondary300,
                                                  onChanged: (value) {
                                                    controller.selectedValue.value = value!;
                                                  },
                                                ),
                                              ],
                                            ),
                                          ),
                                  ],
                                ),
                              ),
                            )
                          ],
                        ),
                      ),
                    ),
                    bottomNavigationBar: Container(
                      color: themeChange.getThem() ? AppThemeData.grey900 : AppThemeData.grey50,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 20),
                        child: RoundedButtonFill(
                          title: "Withdraw",
                          height: 5.5,
                          color: AppThemeData.driverApp300,
                          textColor: AppThemeData.grey50,
                          fontSizes: 16,
                          onPress: () async {
                            final enteredAmount = double.tryParse(controller.amountTextFieldController.value.text);
                            final minAmount = double.tryParse(Constant.minimumAmountToWithdrawal) ?? 0.0;
                            if (controller.amountTextFieldController.value.text.isEmpty || enteredAmount == null || enteredAmount <= 0) {
                              ShowToastDialog.showToast("Please enter amount");
                            } else if (minAmount > enteredAmount) {
                              ShowToastDialog.showToast("${'Withdraw amount must be greater or equal to'.tr} ${Constant.amountShow(amount: Constant.minimumAmountToWithdrawal)}");
                            } else {
                              if (controller.isWithdrawBTnEnabled.value == true) {
                                controller.isWithdrawBTnEnabled.value = false;
                                try {
                                  WithdrawalModel withdrawHistory = WithdrawalModel(
                                    amount: controller.amountTextFieldController.value.text,
                                    driverID: controller.userModel.value.id,
                                    paymentStatus: "Pending",
                                    paidDate: Timestamp.now(),
                                    id: Constant.getUuid(),
                                    note: controller.noteTextFieldController.value.text,
                                    withdrawMethod: controller.selectedValue.value == 0
                                        ? "bank"
                                        : controller.selectedValue.value == 1
                                            ? "flutterwave"
                                            : controller.selectedValue.value == 2
                                                ? "paypal"
                                                : controller.selectedValue.value == 3
                                                    ? "razorpay"
                                                    : "stripe",
                                  );
                                  final ok = await FireStoreUtils.withdrawWalletAmount(withdrawHistory);
                                  if (ok) {
                                    Get.back();
                                    FireStoreUtils.sendPayoutMail(
                                      amount: controller.amountTextFieldController.value.text,
                                      payoutrequestid: withdrawHistory.id.toString(),
                                    );
                                    controller.getWalletTransaction();
                                  } else {
                                    ShowToastDialog.showToast("Withdrawal failed. Please try again.");
                                  }
                                } finally {
                                  controller.isWithdrawBTnEnabled.value = true;
                                }
                              }
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ));
  }

  InkWell transactionCardWithdrawal(WalletController controller, themeChange, WithdrawalModel transactionModel) {
    return InkWell(
      onTap: () async {},
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Container(
              decoration: ShapeDecoration(
                shape: RoundedRectangleBorder(
                  side: BorderSide(width: 1, color: themeChange.getThem() ? AppThemeData.grey800 : AppThemeData.grey100),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SvgPicture.asset(
                  "assets/icons/ic_debit.svg",
                  height: 16,
                  width: 16,
                ),
              ),
            ),
            const SizedBox(
              width: 10,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TranslatedText(
                              transactionModel.note.toString(),
                              style: TextStyle(
                                fontSize: 16,
                                fontFamily: AppThemeData.semiBold,
                                fontWeight: FontWeight.w600,
                                color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                              ),
                            ),
                            TranslatedText(
                              "(${transactionModel.withdrawMethod?.capitalizeString() ?? ''})",
                              style: TextStyle(
                                fontSize: 14,
                                fontFamily: AppThemeData.medium,
                                fontWeight: FontWeight.w600,
                                color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        "-${Constant.amountShow(amount: transactionModel.amount.toString())}",
                        style: const TextStyle(
                          fontSize: 16,
                          fontFamily: AppThemeData.medium,
                          color: AppThemeData.danger300,
                        ),
                      )
                    ],
                  ),
                  const SizedBox(
                    height: 2,
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TranslatedText(
                          transactionModel.paymentStatus.toString(),
                          style: TextStyle(
                            fontSize: 14,
                            fontFamily: AppThemeData.semiBold,
                            fontWeight: FontWeight.w600,
                            color: transactionModel.paymentStatus == "Success"
                                ? AppThemeData.success400
                                : transactionModel.paymentStatus == "Pending"
                                    ? AppThemeData.driverApp300
                                    : AppThemeData.danger300,
                          ),
                        ),
                      ),
                      TranslatedText(
                        Constant.timestampToDateTime(transactionModel.paidDate!),
                        style: TextStyle(fontSize: 12, fontFamily: AppThemeData.medium, fontWeight: FontWeight.w500, color: themeChange.getThem() ? AppThemeData.grey200 : AppThemeData.grey700),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Widget transactionCardForOrder(themeChange, List<OrderModel> list) {
  //   return list.isEmpty
  //       ? Constant.showEmptyView(message: "Transaction history not found")
  //       : ListView.separated(
  //           padding: EdgeInsets.zero,
  //           shrinkWrap: true,
  //           itemCount: list.length,
  //           itemBuilder: (context, index) {
  //             OrderModel walletTractionModel = list[index];
  //
  //             double amount = 0;
  //             if (walletTractionModel.deliveryCharge != null && walletTractionModel.deliveryCharge!.isNotEmpty) {
  //               amount += double.parse(walletTractionModel.deliveryCharge!);
  //             }
  //
  //             if (walletTractionModel.tipAmount != null && walletTractionModel.tipAmount!.isNotEmpty) {
  //               amount += double.parse(walletTractionModel.tipAmount!);
  //             }
  //             double totalAmount = 0.0;
  //             if (walletTractionModel.paymentMethod == 'cod') {
  //               double subTotal = 0.0;
  //               double specialDiscountAmount = 0.0;
  //               double taxAmount = 0.0;
  //
  //               for (var element in walletTractionModel.products!) {
  //                 if (double.parse(element.discountPrice.toString()) <= 0) {
  //                   subTotal = subTotal +
  //                       double.parse(element.price.toString()) * double.parse(element.quantity.toString()) +
  //                       (double.parse(element.extrasPrice.toString()) * double.parse(element.quantity.toString()));
  //                 } else {
  //                   subTotal = subTotal +
  //                       double.parse(element.discountPrice.toString()) * double.parse(element.quantity.toString()) +
  //                       (double.parse(element.extrasPrice.toString()) * double.parse(element.quantity.toString()));
  //                 }
  //               }
  //
  //               if (walletTractionModel.specialDiscount != null && walletTractionModel.specialDiscount!['special_discount'] != null) {
  //                 specialDiscountAmount = double.parse(walletTractionModel.specialDiscount!['special_discount'].toString());
  //               }
  //
  //               if (walletTractionModel.taxSetting != null) {
  //                 for (var element in walletTractionModel.taxSetting!) {
  //                   taxAmount = taxAmount + Constant.calculateTax(amount: (subTotal - double.parse(walletTractionModel.discount.toString()) - specialDiscountAmount).toString(), taxModel: element);
  //                 }
  //               }
  //
  //               totalAmount = (subTotal - double.parse(walletTractionModel.discount.toString()) - specialDiscountAmount) + taxAmount;
  //             }
  //
  //             return Column(
  //               children: [
  //                 Padding(
  //                   padding: const EdgeInsets.symmetric(vertical: 5),
  //                   child: Row(
  //                     children: [
  //                       Container(
  //                         decoration: ShapeDecoration(
  //                           shape: RoundedRectangleBorder(
  //                             side: BorderSide(width: 1, color: themeChange.getThem() ? AppThemeData.grey800 : AppThemeData.grey100),
  //                             borderRadius: BorderRadius.circular(8),
  //                           ),
  //                         ),
  //                         child: Padding(
  //                           padding: const EdgeInsets.all(16),
  //                           child: SvgPicture.asset(
  //                             "assets/icons/ic_credit.svg",
  //                             height: 16,
  //                             width: 16,
  //                           ),
  //                         ),
  //                       ),
  //                       const SizedBox(
  //                         width: 10,
  //                       ),
  //                       Expanded(
  //                         child: Column(
  //                           crossAxisAlignment: CrossAxisAlignment.start,
  //                           children: [
  //                             Row(
  //                               children: [
  //                                 Expanded(
  //                                   child: TranslatedText(
  //                                     walletTractionModel.isFreeDelivery == true ? "Delivery charge paid by admin".tr : "Delivery charge paid by customer",
  //                                     style: TextStyle(
  //                                       fontSize: 16,
  //                                       fontFamily: AppThemeData.semiBold,
  //                                       fontWeight: FontWeight.w600,
  //                                       color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
  //                                     ),
  //                                   ),
  //                                 ),
  //                                 TranslatedText(
  //                                   Constant.amountShow(amount: amount.toString()),
  //                                   style: const TextStyle(
  //                                     fontSize: 16,
  //                                     fontFamily: AppThemeData.medium,
  //                                     color: AppThemeData.success400,
  //                                   ),
  //                                 )
  //                               ],
  //                             ),
  //                             const SizedBox(
  //                               height: 2,
  //                             ),
  //                             Row(
  //                               mainAxisAlignment: MainAxisAlignment.spaceBetween,
  //                               children: [
  //                                 TranslatedText(
  //                                   Constant.timestampToDateTime(walletTractionModel.createdAt!),
  //                                   style: TextStyle(
  //                                       fontSize: 12, fontFamily: AppThemeData.medium, fontWeight: FontWeight.w500, color: themeChange.getThem() ? AppThemeData.grey200 : AppThemeData.grey700),
  //                                 ),
  //                                 if (walletTractionModel.paymentMethod == 'cod' && walletTractionModel.isFreeDelivery == false)
  //                                   TranslatedText(
  //                                     '(${"Cash"})',
  //                                     style: const TextStyle(
  //                                       fontSize: 14,
  //                                       fontFamily: AppThemeData.medium,
  //                                       color: AppThemeData.success400,
  //                                     ),
  //                                   )
  //                               ],
  //                             ),
  //                           ],
  //                         ),
  //                       ),
  //                     ],
  //                   ),
  //                 ),
  //                 if (walletTractionModel.paymentMethod == 'cod')
  //                   Padding(
  //                     padding: const EdgeInsets.symmetric(vertical: 5),
  //                     child: Row(
  //                       children: [
  //                         Container(
  //                           decoration: ShapeDecoration(
  //                             shape: RoundedRectangleBorder(
  //                               side: BorderSide(width: 1, color: themeChange.getThem() ? AppThemeData.grey800 : AppThemeData.grey100),
  //                               borderRadius: BorderRadius.circular(8),
  //                             ),
  //                           ),
  //                           child: Padding(
  //                             padding: const EdgeInsets.all(16),
  //                             child: SvgPicture.asset(
  //                               "assets/icons/ic_debit.svg",
  //                               height: 16,
  //                               width: 16,
  //                             ),
  //                           ),
  //                         ),
  //                         const SizedBox(
  //                           width: 10,
  //                         ),
  //                         Expanded(
  //                           child: Column(
  //                             crossAxisAlignment: CrossAxisAlignment.start,
  //                             children: [
  //                               Row(
  //                                 children: [
  //                                   Expanded(
  //                                     child: TranslatedText(
  //                                       "COD restaurant payment\n(driver settlement)",
  //                                       style: TextStyle(
  //                                         fontSize: 16,
  //                                         fontFamily: AppThemeData.semiBold,
  //                                         fontWeight: FontWeight.w600,
  //                                         color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
  //                                       ),
  //                                     ),
  //                                   ),
  //                                   TranslatedText(
  //                                     Constant.amountShow(amount: totalAmount.toString()),
  //                                     style: const TextStyle(
  //                                       fontSize: 16,
  //                                       fontFamily: AppThemeData.medium,
  //                                       color: AppThemeData.danger300,
  //                                     ),
  //                                   )
  //                                 ],
  //                               ),
  //                               const SizedBox(
  //                                 height: 2,
  //                               ),
  //                               TranslatedText(
  //                                 Constant.timestampToDateTime(walletTractionModel.createdAt!),
  //                                 style:
  //                                     TextStyle(fontSize: 12, fontFamily: AppThemeData.medium, fontWeight: FontWeight.w500, color: themeChange.getThem() ? AppThemeData.grey200 : AppThemeData.grey700),
  //                               ),
  //                             ],
  //                           ),
  //                         ),
  //                       ],
  //                     ),
  //                   ),
  //               ],
  //             );
  //           },
  //           separatorBuilder: (BuildContext context, int index) {
  //             return Padding(
  //               padding: const EdgeInsets.symmetric(vertical: 5),
  //               child: MySeparator(color: themeChange.getThem() ? AppThemeData.grey700 : AppThemeData.grey200),
  //             );
  //           },
  //         );
  // }

  InkWell transactionCard(WalletController controller, themeChange, WalletTransactionModel transactionModel) {
    return InkWell(
      onTap: () async {
        if (transactionModel.orderId != null && transactionModel.orderId?.isNotEmpty == true) {
          OrderModel? orderModel = await FireStoreUtils.getOrderById(transactionModel.orderId!);
          Get.to(const OrderDetailsScreen(), arguments: {"orderModel": orderModel});
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Container(
              decoration: ShapeDecoration(
                shape: RoundedRectangleBorder(
                  side: BorderSide(width: 1, color: themeChange.getThem() ? AppThemeData.grey800 : AppThemeData.grey100),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: transactionModel.isTopup == false
                    ? SvgPicture.asset(
                        "assets/icons/ic_debit.svg",
                        height: 16,
                        width: 16,
                      )
                    : SvgPicture.asset(
                        "assets/icons/ic_credit.svg",
                        height: 16,
                        width: 16,
                      ),
              ),
            ),
            const SizedBox(
              width: 10,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TranslatedText(
                          transactionModel.note.toString(),
                          style: TextStyle(
                            fontSize: 16,
                            fontFamily: AppThemeData.semiBold,
                            fontWeight: FontWeight.w600,
                            color: themeChange.getThem() ? AppThemeData.grey100 : AppThemeData.grey800,
                          ),
                        ),
                      ),
                      Text(
                        transactionModel.isTopup == false ? "-${Constant.amountShow(amount: transactionModel.amount.toString())}" : Constant.amountShow(amount: transactionModel.amount.toString()),
                        style: TextStyle(
                          fontSize: 16,
                          fontFamily: AppThemeData.medium,
                          color: transactionModel.isTopup == true ? AppThemeData.success400 : AppThemeData.danger300,
                        ),
                      )
                    ],
                  ),
                  const SizedBox(
                    height: 2,
                  ),
                  TranslatedText(
                    Constant.timestampToDateTime(transactionModel.date!),
                    style: TextStyle(fontSize: 12, fontFamily: AppThemeData.medium, fontWeight: FontWeight.w500, color: themeChange.getThem() ? AppThemeData.grey200 : AppThemeData.grey700),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
