/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only
 */

#import "SSHUserPanel.h"

// Gershwin metrics: 24 px at the sides, 20 at the bottom, 15 at the top,
// 8 between texts, 12 between buttons, buttons 20 high and 100 wide at least,
// text fields 22 high, 20 between groups of controls
static const CGFloat kSide = 24.0;
static const CGFloat kBottom = 20.0;
static const CGFloat kTop = 15.0;
static const CGFloat kWidth = 380.0;
static const CGFloat kButtonHeight = 20.0;
static const CGFloat kButtonWidth = 100.0;
static const CGFloat kButtonGap = 12.0;
static const CGFloat kFieldHeight = 22.0;
static const CGFloat kTextGap = 8.0;
static const CGFloat kGroupGap = 20.0;
static const CGFloat kLabelHeight = 18.0;

@implementation SSHUserPanel

- (void)dealloc
{
  [panel release];
  [super dealloc];
}

- (void)confirm:(id)sender
{
  confirmed = YES;
  [NSApp stopModal];
}

- (void)cancel:(id)sender
{
  confirmed = NO;
  [NSApp stopModal];
}

- (NSTextField *)labelWithText:(NSString *)text frame:(NSRect)frame bold:(BOOL)bold
{
  NSTextField *label = [[[NSTextField alloc] initWithFrame:frame] autorelease];

  [label setStringValue:text];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBordered:NO];
  [label setBezeled:NO];
  [label setDrawsBackground:NO];
  [label setFont:bold ? [NSFont boldSystemFontOfSize:13] : [NSFont systemFontOfSize:13]];
  return label;
}

- (NSString *)runForHost:(NSString *)host suggestion:(NSString *)suggestion
{
  NSView *content;
  NSButton *connect;
  NSButton *cancel;
  CGFloat y;

  panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kWidth, 140)
                                     styleMask:NSTitledWindowMask
                                       backing:NSBackingStoreBuffered
                                         defer:NO];
  content = [panel contentView];

  // Built from the bottom up: buttons, field, texts
  y = kBottom;
  cancel = [[[NSButton alloc] initWithFrame:NSMakeRect(kWidth - kSide - kButtonWidth - kButtonGap - kButtonWidth, y,
                                                             kButtonWidth, kButtonHeight)]
      autorelease];
  [cancel setTitle:NSLocalizedString(@"Cancel", nil)];
  [cancel setBezelStyle:NSRoundedBezelStyle];
  [cancel setTarget:self];
  [cancel setAction:@selector(cancel:)];
  [cancel setKeyEquivalent:@"\033"];
  [content addSubview:cancel];

  connect = [[[NSButton alloc] initWithFrame:NSMakeRect(kWidth - kSide - kButtonWidth, y, kButtonWidth, kButtonHeight)] autorelease];
  [connect setTitle:NSLocalizedString(@"Connect", nil)];
  [connect setBezelStyle:NSRoundedBezelStyle];
  [connect setTarget:self];
  [connect setAction:@selector(confirm:)];
  [connect setKeyEquivalent:@"\r"];
  [content addSubview:connect];
  [panel setDefaultButtonCell:[connect cell]];

  y += kButtonHeight + kGroupGap;
  field = [[[NSTextField alloc] initWithFrame:NSMakeRect(kSide, y, kWidth - 2 * kSide, kFieldHeight)] autorelease];
  [field setStringValue:suggestion ? suggestion : @""];
  [content addSubview:field];

  y += kFieldHeight + kTextGap;
  [content addSubview:[self labelWithText:NSLocalizedString(@"User name for the remote computer:", nil)
                                    frame:NSMakeRect(kSide, y, kWidth - 2 * kSide, kLabelHeight)
                                     bold:NO]];
  y += kLabelHeight + kTextGap;
  [content addSubview:[self labelWithText:[NSString stringWithFormat:NSLocalizedString(@"Connect to %@", nil), host]
                                    frame:NSMakeRect(kSide, y, kWidth - 2 * kSide, kLabelHeight)
                                     bold:YES]];
  y += kLabelHeight + kTop;

  [panel setContentSize:NSMakeSize(kWidth, y)];
  [panel setTitle:@""];
  [panel center];
  [panel makeFirstResponder:field];
  [NSApp activateIgnoringOtherApps:YES];
  [NSApp runModalForWindow:panel];
  [panel orderOut:nil];

  return confirmed ? [[field stringValue] stringByTrimmingCharactersInSet:
                                              [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                   : nil;
}

@end
