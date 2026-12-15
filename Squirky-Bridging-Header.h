//
// Squirky, macOS system utility for managing windows on your Mac.
// 
// https://squirky.com
// 
// Copyright © 2024, VisualGraphX
// 
// This file is part of Squirky.
// Licensed under GNU General Public License v3.0
// See LICENSE file.
//

#import <AppKit/AppKit.h>

AXError _AXUIElementGetWindow(AXUIElementRef element, uint32_t *identifier);

@interface NSScreen (Private)
+ (NSArray *)screens;
@end

extern CFArrayRef CGSCopyManagedDisplaySpaces(int cid);
extern int CGSMainConnectionID(void);

typedef int CGSConnectionID;
CGError CGSSetConnectionProperty(CGSConnectionID cid, CGSConnectionID targetCID, CFStringRef key, CFTypeRef value);
int _CGSDefaultConnection();
typedef uint64_t CGSSpaceID;
CGSSpaceID CGSGetActiveSpace(CGSConnectionID cid);
