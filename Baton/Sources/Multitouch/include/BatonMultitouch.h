//
//  BatonMultitouch.h
//  Layout of the undocumented contact struct delivered by the private
//  multitouch framework, plus the function-pointer types we resolve at
//  runtime with dlsym.
//
//  Nothing here links against anything. The framework is opened by absolute
//  path at runtime (see MultitouchBridge.swift) precisely so that a moved or
//  renamed framework degrades into a message instead of a launch failure.
//
//  The layout below is not published by Apple and has differed between
//  releases. Do not trust it: BatonTouchStream validates every field it
//  reads against a plausibility range before a single gesture is allowed
//  through. See TouchStream.swift.
//

#ifndef BATON_MULTITOUCH_H
#define BATON_MULTITOUCH_H

#include <stdint.h>
#include <CoreFoundation/CoreFoundation.h>

/// A point in the device's normalized (0...1) or millimetre space.
typedef struct {
    float x;
    float y;
} BatonTouchPoint;

/// Position paired with its first derivative, as the framework reports it.
typedef struct {
    BatonTouchPoint position;
    BatonTouchPoint velocity;
} BatonTouchReadout;

/// Contact state values reported in `state`.
/// Only MakeTouch (3) and Touching (4) mean "actually resting on the glass".
typedef enum {
    BatonTouchStateNotTracking  = 0,
    BatonTouchStateStartInRange = 1,
    BatonTouchStateHoverInRange = 2,
    BatonTouchStateMakeTouch    = 3,
    BatonTouchStateTouching     = 4,
    BatonTouchStateBreakTouch   = 5,
    BatonTouchStateLingerInRange= 6,
    BatonTouchStateOutOfRange   = 7
} BatonTouchState;

/// One finger, for one frame.
typedef struct {
    int32_t           frame;
    double            timestamp;
    int32_t           pathIndex;      /// stable per-contact identifier
    int32_t           state;          /// BatonTouchState
    int32_t           fingerID;
    int32_t           handID;
    BatonTouchReadout normalized;     /// 0...1 across the trackpad surface
    float             size;
    int32_t           pressure;
    float             angle;
    float             majorAxis;
    float             minorAxis;
    BatonTouchReadout absolute;       /// millimetres
    int32_t           reserved[2];
    float             density;
} BatonContact;

/// Opaque handle to a multitouch device.
typedef void *BatonDeviceRef;

/// Per-frame callback the framework invokes on its own thread.
typedef int32_t (*BatonContactFrameCallback)(BatonDeviceRef device,
                                             BatonContact *contacts,
                                             int32_t contactCount,
                                             double timestamp,
                                             int32_t frameNumber);

/* Symbols resolved with dlsym. */
typedef BatonDeviceRef (*BatonDeviceCreateDefaultFn)(void);
typedef CFMutableArrayRef (*BatonDeviceCreateListFn)(void);
typedef void (*BatonRegisterCallbackFn)(BatonDeviceRef, BatonContactFrameCallback);
typedef void (*BatonUnregisterCallbackFn)(BatonDeviceRef, BatonContactFrameCallback);
typedef void (*BatonDeviceStartFn)(BatonDeviceRef, int32_t);
typedef void (*BatonDeviceStopFn)(BatonDeviceRef);
typedef void (*BatonDeviceReleaseFn)(BatonDeviceRef);

/// Byte size the Swift side asserts against, so a compiler or SDK change that
/// silently repacks the struct is caught at startup rather than in the field.
static const size_t BatonContactExpectedStride = sizeof(BatonContact);

#endif /* BATON_MULTITOUCH_H */
