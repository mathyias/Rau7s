// Folds and unfolds the iPhone Duo simulator: hinge <degrees>, 0 is closed and 180 is open flat. simctl has no command
// for it, so this runs inside the simulator (xcrun simctl spawn) and posts the event that the hinge slider of Xcode's
// Device Hub posts. That event is private to Apple and undocumented: a new Xcode may change it. Used only by
// tools/screens.sh and never part of the app.
//
// Adapted from https://github.com/artemnovichkov/hinge
// Copyright (c) 2026 Artem Novichkov. Licensed under the MIT License:
// Permission is hereby granted, free of charge, to any person obtaining a copy of this software
// and associated documentation files (the "Software"), to deal in the Software without restriction,
// including without limitation the rights to use, copy, modify, merge, publish, distribute,
// sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions: The above copyright notice and this
// permission notice shall be included in all copies or substantial portions of the Software.
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED.
#include <CoreFoundation/CoreFoundation.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;

extern IOHIDEventRef IOHIDEventCreateVendorDefinedEvent(CFAllocatorRef allocator, uint64_t timeStamp,
    uint32_t usagePage, uint32_t usage, uint32_t version, const uint8_t *data, CFIndex length, uint32_t options);
extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreateWithType(CFAllocatorRef allocator, int type,
    CFDictionaryRef properties);
extern void IOHIDEventSystemClientDispatchEvent(IOHIDEventSystemClientRef client, IOHIDEventRef event);
extern CFDataRef IOCFSerialize(CFTypeRef object, CFOptionFlags options);

// The name of the sender differs between releases of Xcode 27, so the event is posted under both.
static int post(IOHIDEventSystemClientRef client, CFStringRef provider, double degrees) {
    CFNumberRef value = CFNumberCreate(NULL, kCFNumberDoubleType, &degrees);
    const void *keys[] = {CFSTR("provider"), CFSTR("source"), CFSTR("type"), CFSTR("value")};
    const void *values[] = {provider, CFSTR("hinge-slider-control"), CFSTR("range"), value};
    CFDictionaryRef payload = CFDictionaryCreate(NULL, keys, values, 4,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFDataRef data = IOCFSerialize(payload, 1);
    if (!data) return 1;
    IOHIDEventRef event = IOHIDEventCreateVendorDefinedEvent(NULL, mach_absolute_time(), 0xFF61, 0x5B, 0,
        CFDataGetBytePtr(data), CFDataGetLength(data), 0);
    if (!event) return 1;
    IOHIDEventSystemClientDispatchEvent(client, event);
    usleep(200000);
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 2) {
        fprintf(stderr, "usage: hinge <degrees>\n");
        return 64;
    }
    double degrees = atof(argv[1]);
    if (degrees < 0) degrees = 0;
    if (degrees > 180) degrees = 180;
    IOHIDEventSystemClientRef client = IOHIDEventSystemClientCreateWithType(NULL, 4, NULL);
    if (!client) {
        fprintf(stderr, "hinge: no event system client\n");
        return 1;
    }
    return post(client, CFSTR("com.apple.Virtualization"), degrees)
        | post(client, CFSTR("com.apple.Virtualization.VirtualMachines"), degrees);
}
