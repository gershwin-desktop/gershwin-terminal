/*
  Copyright (c) 2002, 2003 Alexander Malmberg <alexander@malmberg.org>
  Copyright (c) 2015-2017 Sergii Stoian <stoyan255@gmail.com>

  This file is a part of Terminal.app. Terminal.app is free software; you
  can redistribute it and/or modify it under the terms of the GNU General
  Public License as published by the Free Software Foundation; version 2
  of the License. See COPYING or main.m for more information.
*/

#import <math.h>
#import <sys/wait.h>

#import <Foundation/NSDebug.h>
#import <Foundation/NSNotification.h>
#import <Foundation/NSString.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSScroller.h>
#import <AppKit/NSWindow.h>

#include <X11/Xatom.h>
#include <X11/Xutil.h>
#import <GNUstepGUI/GSDisplayServer.h>
#import <GNUstepGUI/GSTheme.h>

#import "Controller.h"
#import "Defaults.h"
#import "FlipSide.h"
#import "TerminalWindow.h"
#import "TerminalView.h"

NSString *TerminalWindowNoMoreActiveWindowsNotification =
    @"TerminalWindowNoMoreActiveWindowsNotification";
NSString *TerminalWindowSizeDidChangeNotification = @"TerminalWindowSizeDidChangeNotification";

@interface TerminalWindowController ()
- (void)layoutTerminalContent;
- initWithPreferences:(NSDictionary *)defs
          startupFile:(NSString *)path
             flipSide:(BOOL)isFlipSide
               parent:(unsigned long)parentWindowId;
@end

// A borderless window is refused key status by default, but the flip side
// has to receive keyboard input.
@interface TerminalFlipSideWindow : NSWindow
@end

@implementation TerminalFlipSideWindow
- (BOOL)canBecomeKeyWindow
{
  return YES;
}

// The window manager asks this window to close with WM_DELETE_WINDOW, which
// libs-back hands to -performClose:.  NSWindow's version beeps whenever the
// delegate holds the close back, which here only means the confirmation
// sheet is coming up, and would ask again while it is up.
- (void)performClose:(id)sender
{
  id delegate = [self delegate];

  // The confirmation is already up; asking again would stack a second one.
  if ([self attachedSheet] != nil) {
    return;
  }
  if ([delegate respondsToSelector:@selector(windowShouldClose:)] &&
      ![delegate windowShouldClose:self]) {
    return;
  }
  [self close];
}
@end

// Asked the way the window manager asks: a theme that draws a grow box
// says so, and its size, through these.
@interface GSTheme (TerminalGrowBox)
- (BOOL)resizeZoneHasGrowBox;
- (CGFloat)resizeZoneGrowBoxSize;
@end

// Paints the strip right of the terminal view that the scroller leaves
// free next to a wider grow box. The terminal view itself must stay out of
// the grow box's column: it redraws without the grow box, a sibling above
// it, being drawn again.
@interface TerminalContentView : NSView
{
  NSColor *backgroundColor;
}
- (void)setBackgroundColor:(NSColor *)color;
@end

@implementation TerminalContentView
- (void)dealloc
{
  [backgroundColor release];
  [super dealloc];
}
- (void)setBackgroundColor:(NSColor *)color
{
  ASSIGN(backgroundColor, color);
  [self setNeedsDisplay:YES];
}
- (void)drawRect:(NSRect)rect
{
  [backgroundColor set];
  NSRectFill(rect);
}
@end

// The grow box sits over the bottom right corner of the content view and
// can be wider than the scroller, so the scroller has to end above it and
// the text has to stay left of it.
static CGFloat TerminalGrowBoxSize(void)
{
  GSTheme *theme = [GSTheme theme];

  if ([theme respondsToSelector:@selector(resizeZoneHasGrowBox)] &&
      [theme respondsToSelector:@selector(resizeZoneGrowBoxSize)] &&
      [theme resizeZoneHasGrowBox]) {
    return [theme resizeZoneGrowBoxSize];
  }
  return 0;
}

@implementation TerminalWindowController

#define CONTENT_H_BORDER 4
#define CONTENT_V_BORDER 2

- (void)calculateSizes
{
  // Scroller
  scrollerWidth = (scrollBackEnabled == YES) ? [NSScroller scrollerWidth] : 0;
  // Room at the right edge for the scroller and the theme's grow box; the
  // flip side is borderless and never gets a grow box.
  CGFloat rightColumn = flipSide ? scrollerWidth : MAX(scrollerWidth, TerminalGrowBoxSize());

  // calc the rects for our window
  winContentSize = NSMakeSize(charCellSize.width * terminalColumns + rightColumn + 1,
                              charCellSize.height * terminalRows + 1);
  winMinimumSize = NSMakeSize(charCellSize.width * MIN_COLUMNS + rightColumn + 1,
                              charCellSize.height * MIN_LINES + 1);
  // add the borders to the size
  winContentSize.width += CONTENT_H_BORDER;
  winContentSize.height += CONTENT_V_BORDER;
  winMinimumSize.width += CONTENT_H_BORDER;
  winMinimumSize.height += CONTENT_V_BORDER;
}

- (id)_setupWindow
{
  NSRect contentRect, windowRect;
  NSUInteger styleMask;

  // Make cache of preferences
  scrollBackEnabled = [preferences scrollBackEnabled];
  terminalRows = [preferences windowHeight];
  terminalColumns = [preferences windowWidth];
  titleBarElementsMask = [preferences titleBarElementsMask];
  titleBarCustomTitle = [preferences customTitle];

  // Sizes
  charCellSize = [Defaults characterCellSizeForFont:[preferences terminalFont]];
  [self calculateSizes];

  // NSLog(@"TerminalWindow: create window: %ix%i char cell:%@ window content:%@",
  //       terminalColumns, terminalRows,
  //       NSStringFromSize(charCellSize),
  //       NSStringFromSize(winContentSize));

  windowCloseBehavior = [preferences windowCloseBehavior];

  if (flipSide) {
    // The flip side must always go away together with its shell, whatever
    // the user chose for ordinary windows.
    windowCloseBehavior = WindowCloseAlways;
    // The window manager resizes this window to the size of the front side,
    // so start from a fixed size instead of the preferred rows and columns.
    winContentSize = NSMakeSize(600, 400);
    contentRect = NSMakeRect(0, 0, 600, 400);
    // Closable but without a titlebar: libs-back lists WM_DELETE_WINDOW in
    // WM_PROTOCOLS only for a closable window, and it rewrites the property
    // every time the window is ordered front, so the window manager can ask
    // this window to close (and Terminal ask about a running program) only
    // with the style bit.  The window manager never frames it for that:
    // it recognizes the flip side by its role.
    styleMask = NSBorderlessWindowMask | NSClosableWindowMask;
    win = [[TerminalFlipSideWindow alloc] initWithContentRect:contentRect
                                                    styleMask:styleMask
                                                      backing:NSBackingStoreRetained
                                                        defer:YES];
  } else {
    contentRect = NSMakeRect(0, 0, winContentSize.width, winContentSize.height);
    styleMask = (NSClosableWindowMask | NSTitledWindowMask | NSResizableWindowMask |
                 NSMiniaturizableWindowMask);
    win = [[NSWindow alloc] initWithContentRect:contentRect
                                      styleMask:styleMask
                                        backing:NSBackingStoreRetained
                                          defer:YES];
  }

  if (!(self = [super initWithWindow:win]))
    return nil;

  windowRect = [win frame];
  winMinimumSize.width += windowRect.size.width - winContentSize.width;
  winMinimumSize.height += windowRect.size.height - winContentSize.height;

  [win setTitle:titleBarCustomTitle];
  [win setDelegate:self];

  [win setContentSize:winContentSize];
  if (!flipSide) {
    // The window manager sets the flip side's size exactly; snapping it to
    // whole cells would leave it short of the front side's frame.
    [win setResizeIncrements:NSMakeSize(charCellSize.width, charCellSize.height)];
    [win setMinSize:winMinimumSize];
  }

  // Plain container with explicit layout. GSHbox/GSTable is not used here
  // anymore: it keeps row/column geometry as incremental state which can
  // desync from the window during live resizes (notably top-edge drags,
  // where origin and height change with every event) and leave the
  // terminal view with a stale or collapsed frame.
  containerView =
      [[TerminalContentView alloc] initWithFrame:NSMakeRect(0, 0, winContentSize.width, winContentSize.height)];
  [containerView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  [(TerminalContentView *)containerView setBackgroundColor:[preferences windowBackgroundColor]];

  // Scroller (Create First but Do NOT Add to containerView Yet)
  scroller = [[NSScroller alloc] initWithFrame:NSMakeRect(0, 0, scrollerWidth, charCellSize.height)];
  [scroller setArrowsPosition:NSScrollerArrowsMaxEnd];
  [scroller setEnabled:YES];
  [scroller setAutoresizingMask:NSViewHeightSizable | NSViewMinXMargin];

  // View (Initialize After Scroller is Created)
  tView = [[TerminalView alloc] initWithPreferences:preferences];
  [tView setIgnoreResize:YES];
  [tView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

  // Link Scroller to tView BEFORE Adding tView to containerView
  [tView setScroller:scroller];

  [containerView addSubview:tView];
  [tView release];
  [tView setIgnoreResize:NO];
  [win makeFirstResponder:tView];

  [tView setBorderX:4 Y:2];

  // Scroller Sits on the Right Edge
  if (scrollBackEnabled)
  {
    [containerView addSubview:scroller];
    [scroller release];
  }

  // Apply exact frames (and the initial terminal grid size) before the
  // container becomes the window's content view.
  [self layoutTerminalContent];

  [win setContentView:containerView];
  DESTROY(containerView);

  [win release];

  return self;
}

// Single source of truth for the layout of the terminal view and scroller
// inside the window's content view. Called on every window resize so the
// frames are re-asserted from the actual content rect instead of relying
// only on autoresizing chains that can desync during live resizes.
- (void)layoutTerminalContent
{
  NSRect content = [[win contentView] frame];
  CGFloat scrollerW = (scrollBackEnabled == YES) ? scrollerWidth : 0;
  // No grow box is drawn while the window shows no resize indicator (full
  // screen), so the scroller then reaches the bottom.
  CGFloat growBox = [win showsResizeIndicator] ? TerminalGrowBoxSize() : 0;

  [tView setFrame:NSMakeRect(0, 0, content.size.width - MAX(scrollerW, growBox),
                             content.size.height)];

  if (scrollerW > 0) {
    [scroller setFrame:NSMakeRect(content.size.width - scrollerW, growBox, scrollerW,
                                  content.size.height - growBox)];
  }
}

- (void)showWindow:(id)sender
{
  [super showWindow:sender];

  // Hint the compositor to bypass (unredirect) this opaque terminal window.
  // This must be done after the window is first ordered on screen, because
  // with defer:YES the X11 window isn't created until orderFront: is called
  // by showWindow:.  Setting it in _setupWindow is too early.
  {
    GSDisplayServer *server = GSCurrentServer();
    Display *dpy = (Display *)[server serverDevice];
    Window xwin = (Window)(intptr_t)[server windowDevice:[win windowNumber]];

    if (dpy && xwin)
      {
        Atom bypassAtom = XInternAtom(dpy, "_NET_WM_BYPASS_COMPOSITOR", False);
        unsigned long value = 1;
        XChangeProperty(dpy, xwin, bypassAtom, XA_CARDINAL, 32,
                        PropModeReplace, (unsigned char *)&value, 1);

        if (flipSide)
          {
            // The window manager recognizes the flip side by this role and
            // pairs it with the front side through the transient hint.
            // Both must be set after the window is mapped, see above.
            static const char role[] = "flipside";
            Atom roleAtom = XInternAtom(dpy, "WM_WINDOW_ROLE", False);

            XChangeProperty(dpy, xwin, roleAtom, XA_STRING, 8, PropModeReplace,
                            (const unsigned char *)role, sizeof(role) - 1);
            XSetTransientForHint(dpy, xwin, (Window)flipSideParent);
            XFlush(dpy);
          }
      }
  }
}

- init
{
  [self initWithPreferences:nil startupFile:nil];

  return self;
}

- initWithPreferences:(NSDictionary *)defs startupFile:(NSString *)path
{
  return [self initWithPreferences:defs startupFile:path flipSide:NO parent:0];
}

- initFlipSideWithParent:(unsigned long)parentWindowId
{
  return [self initWithPreferences:nil startupFile:nil flipSide:YES parent:parentWindowId];
}

- initWithPreferences:(NSDictionary *)defs
          startupFile:(NSString *)path
             flipSide:(BOOL)isFlipSide
               parent:(unsigned long)parentWindowId
{
  self = [super init];

  // Must be known before _setupWindow builds the window.
  flipSide = isFlipSide;
  flipSideParent = parentWindowId;

  if (defs == nil) {
    preferences = [[Defaults alloc] init];
  } else {
    preferences = [[Defaults alloc] initWithDefaults:defs];
  }
  [self _setupWindow];
  [[self window] setRepresentedFilename:path];

  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(preferencesDidChange:)
                                               name:TerminalPreferencesDidChangeNotification
                                             object:win];

  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(viewBecameIdle:)
                                               name:TerminalViewBecameIdleNotification
                                             object:tView];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(viewBecameNonIdle:)
                                               name:TerminalViewBecameNonIdleNotification
                                             object:tView];

  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(viewSizeDidChange:)
                                               name:TerminalViewSizeDidChangeNotification
                                             object:tView];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(updateTitleBar:)
                                               name:TerminalViewTitleDidChangeNotification
                                             object:tView];
  // By name: libs-gui only posts it where windows have per-monitor scales.
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(windowScaleDidChange:)
                                               name:@"NSWindowDidChangeBackingPropertiesNotification"
                                             object:win];

  return self;
}

// The cells are aligned to the device pixels of the window's own factor,
// so a cell has another size in points on a monitor of another scale.
// The window is fitted to the rows and columns it had: fitting the rows and
// columns to the window instead would cut off text at the right edge.
- (void)windowScaleDidChange:(NSNotification *)aNotification
{
  NSSize cells = [tView windowSize];

  [tView setIgnoreResize:YES];
  [tView alignToWindowScale];
  if (!flipSide) {
    charCellSize = [tView characterCellSize];
    terminalColumns = cells.width;
    terminalRows = cells.height;
    [self calculateSizes];
    [win setResizeIncrements:NSMakeSize(charCellSize.width, charCellSize.height)];
    [win setMinSize:winMinimumSize];
    [win setContentSize:winContentSize];
  }
  [tView setIgnoreResize:NO];
  [tView alignToWindowScale];
}

- (void)dealloc
{
  // NSLog(@"Window DEALLOC.");

  [[NSNotificationCenter defaultCenter] removeObserver:self];
  // [preferences release];
  [super dealloc];
}

// --- Accessories ---
- (TerminalView *)terminalView
{
  return tView;
}

- (WindowCloseBehavior)closeBehavior
{
  return windowCloseBehavior;
}

// Title Bar elements
- (NSString *)shellPath
{
  return [tView programPath];
}

- (NSString *)deviceName
{
  return [tView deviceName];
}

// File name without extension
- (NSString *)fileName
{
  return [[[[self window] representedFilename] lastPathComponent] stringByDeletingPathExtension];
}

- (NSString *)windowSizeString
{
  NSSize size = [tView windowSize];

  return [NSString stringWithFormat:@"%.0fx%.0f", size.width, size.height];
}

// --- Notifications ---
- (void)viewSizeDidChange:(NSNotification *)aNotification
{
  [self updateWindowSize:[[aNotification object] windowSize]];
}

- (void)updateTitleBar:(NSNotification *)aNotification
{
  NSString *title;
  NSString *shellPath = [self shellPath];
  NSString *terminalWindowTitle = [tView xtermTitle];
  NSString *file;
  BOOL isActivityMonitorEnabled = [preferences isActivityMonitorEnabled];

  // NSLog(@"updateTitleBar");

  title = [NSString new];

  if (aNotification) {
    titleBarElementsMask = [preferences titleBarElementsMask];
  }
  if (titleBarElementsMask & TitleBarShellPath) {
    title = [title stringByAppendingFormat:@"%@ ", shellPath];
  }
  if (titleBarElementsMask & TitleBarDeviceName) {
    title = [title stringByAppendingFormat:@"(%@) ", [self deviceName]];
  }
  if (titleBarElementsMask & TitleBarWindowSize) {
    title = [title stringByAppendingFormat:@"%@ ", [self windowSizeString]];
  }

  if (titleBarElementsMask & TitleBarCustomTitle) {
    if ([title length] == 0) {
      title = [NSString stringWithFormat:@"%@ ", titleBarCustomTitle];
    } else {
      title = [NSString stringWithFormat:@"%@ \u2014 %@", titleBarCustomTitle, title];
    }
  }

  if ((titleBarElementsMask & TitleBarFileName) && (file = [self fileName]) != nil) {
    if ([title length] == 0) {
      title = [NSString stringWithFormat:@"%@", file];
    } else {
      title = [title stringByAppendingFormat:@"\u2014 %@", file];
    }
  }
  if ((titleBarElementsMask & TitleBarXTermTitle) && [terminalWindowTitle length]) {
    if ([title length] == 0) {
      title = [NSString stringWithFormat:@"%@", terminalWindowTitle];
    } else {
      title = [title stringByAppendingFormat:@"\u2014 %@", terminalWindowTitle];
    }
  }

  [win setTitle:title];

  if (isActivityMonitorEnabled != NO) {
    [win setDocumentEdited:[tView isUserProgramRunning]];
  }

  if (isActivityMonitorEnabled && ([win isMiniaturized] != NO)) {
    if (miniIconView == nil) {
      NSString *scrImagePath = [[NSBundle mainBundle] pathForResource:@"ScrollingOutput"
                                                               ofType:@"tiff"];

      miniIconView = [[TerminalIcon alloc] initWithFrame:NSMakeRect(0, 0, 64, 64)
                                          scrollingFrame:NSMakeRect(13, 17, 27, 23)];
      [miniIconView setImageScaling:NSScaleNone];
      miniIconView.iconImage = [NSApp applicationIconImage];
      miniIconView.scrollingImage = [[NSImage alloc] initWithContentsOfFile:scrImagePath];
      miniIconView.isMiniWindow = YES;
      [[win counterpart] setContentView:miniIconView];

      [miniIconView release];
    }

    [miniIconView setTitle:shellPath];

    if ( ([tView isUserProgramRunning] != NO)) {
      miniIconView.isAnimates = YES;
      [miniIconView animate];
    } else {
      miniIconView.isAnimates = NO;
      [miniIconView setNeedsDisplay:YES];
      [miniIconView display];
    }

  } else if (miniIconView) {
    [miniIconView setTitle:shellPath];
  } else {
    [win setMiniwindowTitle:shellPath];
  }
}

// NSWindow delegate method. Posted for every window size change, including
// live drags of any edge. Re-asserting the layout here makes the terminal
// recover even when autoresizing leaves stale frames mid-drag (this is what
// used to show up as an empty window when resizing from the top edge).
- (void)windowDidResize:(NSNotification *)aNotification
{
  [self layoutTerminalContent];
  [tView setNeedsDisplay:YES];
}

- (void)windowWillClose:(NSNotification *)aNotification
{
  // NSLog(@"Window WILL close.");

  [tView closeProgram];

  [[NSApp delegate] closeTerminalWindow:self];

  [self autorelease];
}

- (void)flipSideCloseConfirmationDidEnd:(NSAlert *)alert
                             returnCode:(NSInteger)returnCode
                            contextInfo:(void *)contextInfo
{
  [alert autorelease];
  if (returnCode == NSAlertSecondButtonReturn) {
    // Later, so that the sheet is off the window before the window goes.
    [win performSelector:@selector(close) withObject:nil afterDelay:0.0];
  }
}

- (BOOL)windowShouldClose:(id)sender
{
  if (flipSide) {
    // A sheet rather than a panel: the window sits on the back of another
    // application's window or stands alone as an orphan, and the question
    // belongs to it.  Which program runs is not asked: there is no portable
    // way to name it reliably.
    if (FlipSideHasForegroundJob([tView foregroundProcessGroup], [tView shellPID])) {
      NSAlert *alert = [[NSAlert alloc] init];

      [alert setMessageText:_(@"A program is still running in this terminal.")];
      [alert setInformativeText:_(@"Closing the window will end it.")];
      // The first button is the default one: Return must not end the work.
      [alert addButtonWithTitle:_(@"Cancel")];
      [alert addButtonWithTitle:_(@"Close")];
      [alert setAlertStyle:NSWarningAlertStyle];
      [alert beginSheetModalForWindow:win
                        modalDelegate:self
                       didEndSelector:@selector(flipSideCloseConfirmationDidEnd:returnCode:contextInfo:)
                          contextInfo:NULL];
      return NO;
    }
    return YES;
  }
  if ([tView isUserProgramRunning]) {
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:_(@"A process is running in this terminal.")];
    [alert setInformativeText:_(@"Closing this window will terminate it. Are you sure?")];
    [alert addButtonWithTitle:_(@"Close")];
    [alert addButtonWithTitle:_(@"Cancel")];
    [alert setAlertStyle:NSWarningAlertStyle];
    NSInteger result = [alert runModal];
    [alert release];
    return (result == NSAlertFirstButtonReturn);
  }
  return YES;
}

- (void)viewBecameIdle:(NSNotification *)aNotification
{
  NSString *t;

  NSDebugLLog(@"idle", @"%@ _becameIdle", self);

  t = [[self window] title];
  t = [t stringByAppendingString:_(@" (idle)")];
  [[self window] setTitle:t];

  t = [[self window] miniwindowTitle];
  t = [t stringByAppendingString:_(@" (idle)")];
  [[self window] setMiniwindowTitle:t];

  [[NSApp delegate] terminalWindow:self becameIdle:YES];
}

- (void)viewBecameNonIdle:(NSNotification *)aNotification
{
  NSDebugLLog(@"idle", @"%@ _becameNonIdle", self);

  [[NSApp delegate] terminalWindow:self becameIdle:NO];
}

// --- Preferences ---
- (Defaults *)preferences
{
  return preferences;
}

- (Defaults *)livePreferences
{
  return livePreferences;
}

- (Defaults *)livePreferencesCreateIfNotExist:(BOOL)create
{
  if (!livePreferences && create == YES) {
    livePreferences = [preferences copy];
  }

  return livePreferences;
}

// Use explicit (by keys) reading of changed preferences to check some
// setting was passed to us. Using Defaults methods always returns some values.
- (void)preferencesDidChange:(NSNotification *)notif
{
  Defaults *prefs = [[notif userInfo] objectForKey:@"Preferences"];
  int intValue;
  BOOL boolValue;
  BOOL isWindowSizeChanged = NO;
  // NSFont   *font = nil;

  [self livePreferencesCreateIfNotExist:YES];

  //--- For Window usage only ---
  if ((intValue = [prefs integerForKey:WindowHeightKey]) > 0 && (intValue != terminalRows)) {
    terminalRows = intValue;
    isWindowSizeChanged = YES;
    [livePreferences setWindowHeight:intValue];
  }
  if ((intValue = [prefs integerForKey:WindowWidthKey]) > 0 && (intValue != terminalColumns)) {
    intValue = [prefs windowWidth];
    terminalColumns = intValue;
    isWindowSizeChanged = YES;
    [livePreferences setWindowWidth:intValue];
  }

  // Title Bar:
  if ([prefs objectForKey:TitleBarElementsMaskKey]) {
    intValue = [prefs titleBarElementsMask];
    if (intValue != titleBarElementsMask) {
      titleBarElementsMask = intValue;
      [livePreferences setTitleBarElementsMask:intValue];
    }
    titleBarCustomTitle = [prefs customTitle];
    [livePreferences setCustomTitle:titleBarCustomTitle];
    [self updateTitleBar:nil];
  }

  if ([prefs objectForKey:WindowCloseBehaviorKey]) {
    windowCloseBehavior = [prefs integerForKey:WindowCloseBehaviorKey];
    [livePreferences setWindowCloseBehavior:windowCloseBehavior];
  }

  //--- For Window and View usage ---
  if ([prefs objectForKey:ScrollBackEnabledKey]) {
    boolValue = [prefs boolForKey:ScrollBackEnabledKey];
    if (boolValue != scrollBackEnabled) {
      scrollBackEnabled = boolValue;
      if (scrollBackEnabled == YES) {
        // While detached the controller owns the scroller (see below).
        [[win contentView] addSubview:scroller];
        [scroller release];
        // calculateSizes() set this to 0 if scrollback was disabled at
        // startup; it must be correct before layoutTerminalContent runs.
        scrollerWidth = [NSScroller scrollerWidth];
      } else {
        // Detached views are released by removeFromSuperview, so keep
        // the scroller alive for toggling it back on later.
        [scroller retain];
        [scroller removeFromSuperview];
      }
      [self layoutTerminalContent];
      isWindowSizeChanged = YES;
      [livePreferences setScrollBackEnabled:boolValue];
    }
  }

  if ([prefs objectForKey:ScrollBackUnlimitedKey] != nil) {
    [livePreferences setScrollBackUnlimited:[prefs boolForKey:ScrollBackUnlimitedKey]];
  }

  if ([prefs objectForKey:ScrollBackLinesKey] != nil) {
    intValue = [prefs scrollBackLines];  // contains sanity checks
    if (scrollBackEnabled == YES) {
      [tView setScrollBufferMaxLength:intValue];
      [livePreferences setScrollBackLines:intValue];
    } else {
      [tView setScrollBufferMaxLength:0];
    }
  }

  //---  For TerminalView usage only ---
  // Font changed
  if ([prefs objectForKey:TerminalFontKey]) {  // Should be a separate method: font can be changed
                                               // in defferent ways.
    [self setFont:[prefs terminalFont] updateWindowSize:NO];
    isWindowSizeChanged = YES;
  }
  // Bold font changed
  if ([prefs objectForKey:TerminalFontUseBoldKey]) {
    [livePreferences setUseBoldTerminalFont:[prefs useBoldTerminalFont]];
    [self setFont:nil updateWindowSize:NO];
  }

  // Display:
  if ([prefs objectForKey:ScrollBottomOnInputKey]) {
    boolValue = [prefs scrollBottomOnInput];
    [tView setScrollBottomOnInput:boolValue];
    [livePreferences setScrollBottomOnInput:boolValue];
  }

  // Shell:
  if ([prefs objectForKey:ShellKey]) {
    [livePreferences setShell:[prefs objectForKey:ShellKey]];
    [livePreferences setLoginShell:[prefs boolForKey:LoginShellKey]];
  }

  // Selection:
  if ([prefs objectForKey:WordCharactersKey]) {
    [tView setAdditionalWordCharacters:[prefs objectForKey:WordCharactersKey]];
    [livePreferences setWordCharacters:[prefs objectForKey:WordCharactersKey]];
  }

  // Linux:
  if ([prefs objectForKey:CharacterSetKey]) {
    NSString *cs = [prefs objectForKey:CharacterSetKey];
    [tView setCharset:cs];
    [livePreferences setCharacterSet:cs];
  }
  if ([prefs objectForKey:DoubleEscapeKey]) {
    boolValue = [prefs doubleEscape];
    [tView setDoubleEscape:boolValue];
    [livePreferences setDoubleEscape:boolValue];
  }
  if ([prefs objectForKey:AlternateAsMetaKey]) {
    boolValue = [prefs alternateAsMeta];
    [tView setAlternateAsMeta:boolValue];
    [livePreferences setAlternateAsMeta:boolValue];
  }
  // Colors:
  if ([prefs objectForKey:CursorColorKey]) {
    [tView setCursorStyle:[prefs cursorStyle]];
    [tView updateColors:prefs];  // TODO
    [(TerminalContentView *)[win contentView] setBackgroundColor:[prefs windowBackgroundColor]];
    [tView blinkCursor];
    [tView setNeedsDisplayInRect:[tView frame]];

    // Update live preferences
    [livePreferences setCursorColor:[prefs cursorColor]];
    [livePreferences setCursorStyle:[prefs cursorStyle]];
    [livePreferences setCursorBlinking:[prefs isCursorBlinking]];
    [livePreferences setWindowBackgroundColor:[prefs windowBackgroundColor]];
    [livePreferences setWindowSelectionColor:[prefs windowSelectionColor]];
    [livePreferences setTextNormalColor:[prefs textNormalColor]];
    [livePreferences setTextBoldColor:[prefs textBoldColor]];
    [livePreferences setTextBlinklColor:[prefs textBlinkColor]];
    [livePreferences setTextInverseBackground:[prefs textInverseBackground]];
    [livePreferences setTextInverseForeground:[prefs textInverseForeground]];
    [livePreferences setUseBoldTerminalFont:[prefs useBoldTerminalFont]];
  }

  //---  For TerminalParser usage only ---
  // TODO: First, GNUstep preferences should have reasonable settings (see
  // comment in terminal parser about Command, Alternate and Control modifiers).
  // The best way is to create Preferences' Keyboard panel.
  // if ((value = [prefs objectForKey:CharacterSetKey]))
  // if ((value = [prefs objectForKey:CommandAsMetaKey]))
  // if ((value = [prefs objectForKey:DoubleEscapeKey]))
  if (isWindowSizeChanged) {
    [self calculateSizes];
    [win setContentSize:winContentSize];
    [[NSNotificationCenter defaultCenter]
        postNotificationName:TerminalWindowSizeDidChangeNotification
                      object:self];
  }
}

// --- Actions ---
// Update preferences. Don't do actual window resizing.
- (void)updateWindowSize:(NSSize)size
{
  [self livePreferencesCreateIfNotExist:YES];

  if (size.width != [livePreferences windowWidth]) {
    [livePreferences setWindowWidth:size.width];
    terminalColumns = size.width;
  }
  if (size.height != [livePreferences windowHeight]) {
    [livePreferences setWindowHeight:size.height];
    terminalRows = size.height;
  }

  [self updateTitleBar:nil];

  [[NSNotificationCenter defaultCenter] postNotificationName:TerminalWindowSizeDidChangeNotification
                                                      object:self];
}

- (void)setFont:(NSFont *)newFont updateWindowSize:(BOOL)resizeWindow
{
  NSFont *font;
  Defaults *prefs = [self livePreferencesCreateIfNotExist:YES];

  // Font
  if (newFont != nil) {
    font = [newFont screenFont];

    [prefs setTerminalFont:font];

    charCellSize = [Defaults characterCellSizeForFont:font];
    [win setResizeIncrements:NSMakeSize(charCellSize.width, charCellSize.height)];
    [tView setFont:font];
  } else {
    font = [prefs terminalFont];
  }

  // Bold font
  if ([prefs useBoldTerminalFont] == YES)
    [tView setBoldFont:[Defaults boldTerminalFontForFont:font]];
  else
    [tView setBoldFont:font];

  [tView setNeedsDisplay:YES];

  // Window
  if (resizeWindow) {
    // TODO: it must be one place to update window size
    // (TerminalView or TerminalWindow not both)
    [self updateWindowSize:[tView windowSize]];
    [self calculateSizes];
    [win setContentSize:winContentSize];
  }

  // [[NSNotificationCenter defaultCenter]
  //       	postNotificationName:TerminalWindowSizeDidChangeNotification
  //                             object:self];
}

// NSFontPanel delegate method.
// Called when clicked "Set" button in font panel or menu items under Font
// submenu.
- (void)changeFont:(id)sender
{
  NSFont *font;

  if ([sender isKindOfClass:[NSFontManager class]])  // Font Panel
  {
    font = [livePreferences terminalFont];
    if (font == nil)
      font = [preferences terminalFont];

    // NSLog(@"Selected font: %@ converted: %@", [sender selectedFont],
    //       [sender convertFont:[preferences terminalFont]]);

    [self setFont:[sender convertFont:font] updateWindowSize:YES];
  } else {
    // NSLog(@"TerminalWindow: changeFont called by %@", [sender className]);
  }
}

@end
