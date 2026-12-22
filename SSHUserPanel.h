/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only
 */

#import <AppKit/AppKit.h>

// A small modal panel that asks for the user name to connect with.
@interface SSHUserPanel : NSObject
{
  NSPanel *panel;
  NSTextField *field;
  BOOL confirmed;
}

// The trimmed name the user confirmed, or nil when they cancelled.
- (NSString *)runForHost:(NSString *)host suggestion:(NSString *)suggestion;

@end
