import {admin} from "../auth/verify_token";
import {REDIS_TTL} from "../config";
import {getOrFillJson, cacheDel} from "../cache/cache_get_set";
import {dashboardStatsKey, dashboardStatsLockKey} from "../cache/cache_keys";

export type DashboardStats = {
  cachedAt: number;
  orders: number;
  products: number;
  customers: number;
  drivers: number;
  vendors: number;
  placed: number;
  confirmed: number;
  shipped: number;
  completed: number;
  rejected: number;
  failed: number;
  pending: number;
};

async function countQuery(
  query: FirebaseFirestore.Query,
): Promise<number> {
  const snap = await query.count().get();
  return snap.data().count;
}

async function loadDashboardStats(): Promise<DashboardStats> {
  const db = admin.firestore();
  const orders = db.collection("restaurant_orders");
  const [
    ordersCount,
    products,
    customers,
    drivers,
    vendors,
    placed,
    confirmedAccepted,
    confirmedDriverAccepted,
    shipped,
    inTransit,
    completed,
    rejected,
    failed,
    pending,
  ] = await Promise.all([
    countQuery(orders),
    countQuery(db.collection("vendor_products")),
    countQuery(db.collection("users").where("role", "==", "customer")),
    countQuery(db.collection("users").where("role", "==", "driver")),
    countQuery(db.collection("vendors").where("title", "!=", "")),
    countQuery(orders.where("status", "in", ["Order Placed"])),
    countQuery(orders.where("status", "in", ["Order Accepted"])),
    countQuery(orders.where("status", "in", ["Driver Accepted"])),
    countQuery(orders.where("status", "in", ["Order Shipped"])),
    countQuery(orders.where("status", "in", ["In Transit"])),
    countQuery(orders.where("status", "in", ["Order Completed"])),
    countQuery(orders.where("status", "in", ["Order Rejected"])),
    countQuery(orders.where("status", "in", ["Driver Rejected"])),
    countQuery(orders.where("status", "in", ["Driver Pending"])),
  ]);

  return {
    cachedAt: Date.now(),
    orders: ordersCount,
    products,
    customers,
    drivers,
    vendors,
    placed,
    confirmed: confirmedAccepted + confirmedDriverAccepted,
    shipped: shipped + inTransit,
    completed,
    rejected,
    failed,
    pending,
  };
}

export async function getDashboardStatsCached(
  options?: {forceRefresh?: boolean},
): Promise<DashboardStats & {source: "redis" | "firestore"}> {
  const {value, source} = await getOrFillJson({
    key: dashboardStatsKey(),
    lockKey: dashboardStatsLockKey(),
    ttlSeconds: REDIS_TTL.dashboardStatsSeconds,
    forceRefresh: options?.forceRefresh === true,
    loader: loadDashboardStats,
  });
  return {...value, source};
}

export async function invalidateDashboardStatsCache(): Promise<void> {
  await cacheDel(dashboardStatsKey(), dashboardStatsLockKey());
}
