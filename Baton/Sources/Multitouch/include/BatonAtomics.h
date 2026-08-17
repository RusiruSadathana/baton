//
//  BatonAtomics.h
//  The only state shared between the two event streams.
//
//  Finger counts arrive on the multitouch framework's callback thread.
//  Scroll events arrive on the CGEvent tap's run loop. They are never
//  synchronized with each other, and the tap callback must not block, take a
//  lock that a slower thread might hold, or allocate. Plain relaxed C11
//  atomics are exactly the right amount of machinery: one store on the touch
//  side, one load on the tap side.
//

#ifndef BATON_ATOMICS_H
#define BATON_ATOMICS_H

#include <stdint.h>
#include <stdbool.h>

/// Live count of fingers resting on the trackpad. Written by the touch
/// callback on every frame, read by the event tap callback on every event.
void     BatonSetFingerCount(int32_t count);
int32_t  BatonGetFingerCount(void);

/// Deadline (CLOCK_UPTIME_RAW nanoseconds) until which momentum-phase scroll
/// events are swallowed after the fingers lift. Zero means "not armed".
void     BatonSetMomentumDeadline(uint64_t deadlineNanos);
uint64_t BatonGetMomentumDeadline(void);

/// Mirrors the "Freeze pointer during gestures" preference. Read by the tap
/// callback to decide whether pointer motion is swallowed at three fingers.
void     BatonSetPointerFreezeEnabled(bool enabled);
bool     BatonGetPointerFreezeEnabled(void);

/// Master switch. When false the tap callback returns every event untouched.
void     BatonSetSuppressionEnabled(bool enabled);
bool     BatonGetSuppressionEnabled(void);

/// Bumped by the tap callback when macOS disables the tap. The callback may
/// not log; a timer on the main queue reports changes to this counter.
void     BatonIncrementTapDisabledCount(void);
uint64_t BatonGetTapDisabledCount(void);

/// Monotonic clock the tap callback uses. A bare syscall-free read.
uint64_t BatonNowNanos(void);

#endif /* BATON_ATOMICS_H */
