/**
 * Replicates customer app payable total from
 * `customer/lib/controllers/cart_controller.dart` calculatePrice() and
 * `customer/lib/constant/constant.dart` sendOrderEmail amount block.
 *
 * Formula:
 *   (subTotal - discounts) + taxes + (freeDelivery ? 0 : deliveryCharge) + tip
 *   + packagingCharge + platformFee
 */

const AMOUNT_DECIMAL_DIGITS = 3;

function roundAmount(value) {
  const parsed = Number(value);
  if (!Number.isFinite(parsed)) return 0;
  return Number(parsed.toFixed(AMOUNT_DECIMAL_DIGITS));
}

function toNumber(value, fallback = 0) {
  if (value === null || value === undefined || value === "") return fallback;
  const n = Number(value);
  return Number.isFinite(n) ? n : fallback;
}

function calculateTax(amount, taxModel) {
  if (!taxModel || taxModel.enable !== true) return 0;
  const taxVal = toNumber(taxModel.tax);
  if (taxModel.type === "fix") {
    return roundAmount(taxVal);
  }
  return roundAmount((toNumber(amount) * taxVal) / 100);
}

function productUnitPrice(product) {
  const discountPrice = toNumber(product.discountPrice);
  if (discountPrice > 0) return discountPrice;
  return toNumber(product.price);
}

function productExtrasPrice(product) {
  // Firestore field is extras_price; Dart model exposes extrasPrice
  if (product.extras_price !== undefined && product.extras_price !== null) {
    return toNumber(product.extras_price);
  }
  return toNumber(product.extrasPrice);
}

/**
 * @param {object} orderData restaurant_orders document
 * @returns {{ productValue: number, paymentMode: 'cod'|'prepaid', codAmount: number, breakdown: object }}
 */
function computeOrderPayable(orderData) {
  const products = Array.isArray(orderData.products) ? orderData.products : [];
  let subTotal = 0;

  for (const product of products) {
    const price = productUnitPrice(product);
    const qty = toNumber(product.quantity, 1);
    const extras = productExtrasPrice(product);
    subTotal += price * qty + extras * qty;
  }
  subTotal = roundAmount(subTotal);

  const couponAmount = roundAmount(toNumber(orderData.discount));
  let specialDiscountAmount = 0;
  if (
    orderData.specialDiscount &&
    orderData.specialDiscount.special_discount !== undefined &&
    orderData.specialDiscount.special_discount !== null
  ) {
    specialDiscountAmount = roundAmount(
      toNumber(orderData.specialDiscount.special_discount)
    );
  }
  const totalDiscount = roundAmount(couponAmount + specialDiscountAmount);

  let discountRatio = 0;
  if (subTotal > 0 && totalDiscount > 0) {
    discountRatio = totalDiscount / subTotal;
  }

  let productTaxAmount = 0;
  let orderTaxAmount = 0;
  let driverDeliveryTaxAmount = 0;
  let packagingTaxAmount = 0;
  let platformTaxAmount = 0;

  const taxScope = orderData.taxScope || "";

  if (taxScope === "product") {
    for (const product of products) {
      const price = productUnitPrice(product);
      const qty = toNumber(product.quantity, 1);
      const extras = productExtrasPrice(product);
      const itemAmount = price * qty + extras * qty;
      const discountedItemAmount = itemAmount - itemAmount * discountRatio;
      const taxSettings = Array.isArray(product.taxSetting)
        ? product.taxSetting
        : [];
      for (const taxElement of taxSettings) {
        if (taxElement.type === "fix") {
          productTaxAmount += calculateTax(discountedItemAmount, taxElement) * qty;
        } else {
          productTaxAmount += calculateTax(discountedItemAmount, taxElement);
        }
      }
    }
  }

  if (taxScope === "order") {
    const taxSettings = Array.isArray(orderData.taxSetting)
      ? orderData.taxSetting
      : [];
    for (const taxElement of taxSettings) {
      orderTaxAmount += calculateTax(subTotal - totalDiscount, taxElement);
    }
  }

  const deliveryCharges = roundAmount(toNumber(orderData.deliveryCharge));
  const deliveryTips = roundAmount(toNumber(orderData.tip_amount));
  const vendor = orderData.vendor || {};
  const packagingCharge = roundAmount(toNumber(vendor.packagingCharge));
  const platformFee = roundAmount(toNumber(orderData.platformFee));

  const isTakeAway = orderData.takeAway === true;
  const isSelfDelivery = vendor.isSelfDelivery === true;
  const isFreeDelivery = orderData.isFreeDelivery === true;

  if (!isTakeAway && !isSelfDelivery) {
    const deliveryTaxes = Array.isArray(orderData.driverDeliveryTax)
      ? orderData.driverDeliveryTax
      : [];
    for (const taxElement of deliveryTaxes) {
      driverDeliveryTaxAmount += calculateTax(deliveryCharges, taxElement);
    }
  }

  if (packagingCharge > 0) {
    const packagingTaxes = Array.isArray(orderData.packagingTax)
      ? orderData.packagingTax
      : [];
    for (const taxElement of packagingTaxes) {
      packagingTaxAmount += calculateTax(packagingCharge, taxElement);
    }
  }

  if (platformFee > 0) {
    const platformTaxes = Array.isArray(orderData.platformTax)
      ? orderData.platformTax
      : [];
    for (const taxElement of platformTaxes) {
      platformTaxAmount += calculateTax(platformFee, taxElement);
    }
  }

  productTaxAmount = roundAmount(productTaxAmount);
  orderTaxAmount = roundAmount(orderTaxAmount);
  driverDeliveryTaxAmount = roundAmount(driverDeliveryTaxAmount);
  packagingTaxAmount = roundAmount(packagingTaxAmount);
  platformTaxAmount = roundAmount(platformTaxAmount);
  const totalTaxAmount = roundAmount(
    productTaxAmount +
      orderTaxAmount +
      driverDeliveryTaxAmount +
      packagingTaxAmount +
      platformTaxAmount
  );

  // Match cart_controller: free delivery zeroes deliveryCharges only; tip stays.
  const deliveryPortion = isFreeDelivery ? 0 : deliveryCharges;

  let productValue = roundAmount(
    subTotal -
      totalDiscount +
      totalTaxAmount +
      deliveryPortion +
      deliveryTips +
      packagingCharge +
      platformFee
  );

  // Fallbacks when cart math yields 0 (test SKUs / odd field shapes).
  if (productValue <= 0) {
    const storedCandidates = [
      orderData.finalTotal,
      orderData.final_total,
      orderData.total_amount,
      orderData.totalAmount,
      orderData.vendor && orderData.vendor.price,
    ];
    for (const c of storedCandidates) {
      const n = roundAmount(toNumber(c));
      if (n > 0) {
        productValue = n;
        break;
      }
    }
  }
  // Shadowfax rejects / mis-handles zero product_value on staging tests.
  if (productValue <= 0) {
    productValue = 1;
  }

  const paymentMethod = String(orderData.payment_method || "")
    .trim()
    .toLowerCase();
  const paymentMode = paymentMethod === "cod" ? "cod" : "prepaid";
  const codAmount = paymentMode === "cod" ? productValue : 0;

  return {
    productValue,
    paymentMode,
    codAmount,
    breakdown: {
      subTotal,
      totalDiscount,
      totalTaxAmount,
      deliveryCharges: deliveryPortion,
      deliveryTips,
      packagingCharge,
      platformFee,
    },
  };
}

module.exports = {
  roundAmount,
  computeOrderPayable,
};
