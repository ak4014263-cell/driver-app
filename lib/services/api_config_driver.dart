import 'package:flutter_dotenv/flutter_dotenv.dart';

/// API Configuration for Tangzo Self-Hosted Backend
class ApiConfig {
  // Base URLs (loaded from .env, with localhost fallback)
  static String get baseUrl =>
      dotenv.env['API_BASE_URL'] ?? "http://localhost:4000/api/v1";

  static String get socketUrl =>
      dotenv.env['SOCKET_URL'] ?? "http://localhost:4000";
  
  // API Endpoints
  
  // Auth
  static const String otpSend = "/auth/otp/send";
  static const String otpVerify = "/auth/otp/verify";
  static const String emailLogin = "/auth/login";
  static const String emailRegister = "/auth/register";
  static const String refresh = "/auth/refresh";
  static const String logout = "/auth/logout";
  static const String passwordChange = "/auth/password";
  static const String me = "/auth/me";
  
  // Users
  static const String userMe = "/users/me";
  static const String userAddresses = "/users/me/addresses";
  static const String userDocuments = "/users/me/documents";

  // Drivers
  static const String driverLocationUpdate = "/drivers/me/location";
  static const String driverOnline = "/drivers/me/online";
  static const String driverOffers = "/drivers/me/offers";
  static const String driverActiveOrders = "/drivers/me/orders/active";
  static String driverAcceptOffer(String offerId) => "/drivers/me/offers/$offerId/accept";
  static String driverRejectOffer(String offerId) => "/drivers/me/offers/$offerId/reject";

  // Orders
  static String orderPickup(String id) => "/orders/$id/pickup";
  static String orderReached(String id) => "/orders/$id/reached";
  static String orderDeliver(String id) => "/orders/$id/deliver";

  // Payouts
  static const String payouts = "/payouts";
  static const String payoutMethod = "/payouts/method";
  
  // Vendors
  static const String vendors = "/vendors";
  static const String vendorNearby = "/vendors/nearby";
  
  // Products
  static const String products = "/products";
  static const String productSearch = "/products/search";
  
  // Orders
  static const String orders = "/orders";
  static const String orderQuote = "/orders/quote";
  static const String orderCancel = "/orders/:id/cancel";
  static const String orderDriverLocation = "/orders/:id/driver-location";
  
  // Payments
  static const String paymentCreate = "/payments/cashfree/create";
  static const String paymentVerify = "/payments/cashfree/verify";
  
  // Wallet
  static const String wallet = "/wallet";
  
  // Reviews
  static const String reviews = "/reviews";
  
  // Favorites
  static const String favorites = "/favorites";
  static const String favoriteVendor = "/favorites/vendors/:id";
  static const String favoriteProduct = "/favorites/products/:id";
  
  // Chat
  static const String chatThreads = "/chat/threads";
  static const String chatMessages = "/chat/threads/:id/messages";
  static const String chatSeen = "/chat/threads/:id/seen";
  
  // Dine-in
  static const String dineIn = "/dine-in";
  static const String dineInCancel = "/dine-in/:id/cancel";
  
  // Gift Cards
  static const String giftCards = "/gift-cards/purchases";
  static const String giftCardPurchase = "/gift-cards/purchase";
  static const String giftCardRedeem = "/gift-cards/redeem";
  
  // Catalog
  static const String coupons = "/coupons";
  static const String cashbacks = "/cashbacks";
  static const String zones = "/catalog/zones";
  static const String taxes = "/catalog/taxes";
  static const String banners = "/catalog/banners";
  static const String settings = "/settings";
  
  // Uploads
  static const String upload = "/uploads";
  
  // Helper methods
  static String vendorDetail(String id) => "/vendors/$id";
  static String productDetail(String id) => "/products/$id";
  static String orderDetail(String id) => "/orders/$id";
  static String cancelOrder(String id) => "/orders/$id/cancel";
  static String driverLocation(String orderId) => "/orders/$orderId/driver-location";
  static String dineInCancelById(String id) => "/dine-in/$id/cancel";
  static String favoriteVendorById(String id) => "/favorites/vendors/$id";
  static String favoriteProductById(String id) => "/favorites/products/$id";
  static String chatMessagesById(String threadId) => "/chat/threads/$threadId/messages";
  static String chatSeenById(String threadId) => "/chat/threads/$threadId/seen";
}
