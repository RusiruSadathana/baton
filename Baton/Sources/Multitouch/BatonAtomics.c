//
//  BatonAtomics.c
//

#include "BatonAtomics.h"

#include <stdatomic.h>
#include <time.h>

static _Atomic int32_t  gFingerCount      = 0;
static _Atomic uint64_t gMomentumDeadline = 0;
static _Atomic bool     gPointerFreeze    = true;
static _Atomic bool     gSuppression      = true;
static _Atomic uint64_t gTapDisabledCount = 0;

void BatonSetFingerCount(int32_t count) {
    atomic_store_explicit(&gFingerCount, count, memory_order_relaxed);
}

int32_t BatonGetFingerCount(void) {
    return atomic_load_explicit(&gFingerCount, memory_order_relaxed);
}

void BatonSetMomentumDeadline(uint64_t deadlineNanos) {
    atomic_store_explicit(&gMomentumDeadline, deadlineNanos, memory_order_relaxed);
}

uint64_t BatonGetMomentumDeadline(void) {
    return atomic_load_explicit(&gMomentumDeadline, memory_order_relaxed);
}

void BatonSetPointerFreezeEnabled(bool enabled) {
    atomic_store_explicit(&gPointerFreeze, enabled, memory_order_relaxed);
}

bool BatonGetPointerFreezeEnabled(void) {
    return atomic_load_explicit(&gPointerFreeze, memory_order_relaxed);
}

void BatonSetSuppressionEnabled(bool enabled) {
    atomic_store_explicit(&gSuppression, enabled, memory_order_relaxed);
}

bool BatonGetSuppressionEnabled(void) {
    return atomic_load_explicit(&gSuppression, memory_order_relaxed);
}

void BatonIncrementTapDisabledCount(void) {
    atomic_fetch_add_explicit(&gTapDisabledCount, 1, memory_order_relaxed);
}

uint64_t BatonGetTapDisabledCount(void) {
    return atomic_load_explicit(&gTapDisabledCount, memory_order_relaxed);
}

uint64_t BatonNowNanos(void) {
    // Nanoseconds directly, so the tap callback never does timebase maths.
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}
