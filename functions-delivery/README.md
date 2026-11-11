# Delivery dispatch (1st gen)

## Why order 2 was stuck

Cloud Console only had **`deliveryDispatch`**.  
Waiting orders after a busy driver finishes rely on **`driverBecameAvailable`** (and now also **`onOrderCompletedAssign`**). Those were not deployed.

## Flow (singleOrderReceive = true)

1. Order 1 → driver accepts → driver busy  
2. Order 2 → restaurant accepts → no free driver → stays **Order Accepted**  
3. Driver completes order 1 → becomes free  
4. `driverBecameAvailable` **or** `onOrderCompletedAssign` assigns order 2 to that driver  

## Deploy

Multi-codebase projects need the **codebase** name in `--only` (not bare function names).

```bash
# 1) Remove the old default-codebase deliveryDispatch (same name cannot exist twice)
firebase functions:delete deliveryDispatch --force

# 2) Deploy all delivery functions from this codebase
firebase deploy --only functions:delivery-dispatch
```

Wrong (fails with "No function matches"):
```bash
firebase deploy --only functions:deliveryDispatch,functions:driverBecameAvailable
```

Right (filter by codebase, or codebase:function):
```bash
firebase deploy --only functions:delivery-dispatch
# or
firebase deploy --only functions:delivery-dispatch:deliveryDispatch,functions:delivery-dispatch:driverBecameAvailable,functions:delivery-dispatch:onOrderCompletedAssign
```

## Settings

`settings/DriverNearBy.singleOrderReceive = true` for one-active-order mode (required for “wait then assign same driver”).

## Dispatch filters (common “driver nearby but no order” causes)

- Empty `zoneId` (`""`) on the driver must **not** block — fixed in code.
- `wallet_amount` stored as a string breaks Firestore `>=` queries — wallet is filtered in memory now.
- Restaurant must accept first (`Order Accepted`) before any driver is offered the order.
- If no free driver is found, `dispatchWakeAt` retries for ~10 minutes.
