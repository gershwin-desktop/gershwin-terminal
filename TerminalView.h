/*
  Copyright (c) 2002 Alexander Malmberg <alexander@malmberg.org>
  Copyright (c) 2015-2017 Sergii Stoian <stoyan255@gmail.com>

  This file is a part of Terminal.app. Terminal.app is free software; you
  can redistribute it and/or modify it under the terms of the GNU General
  Public License as published by the Free Software Foundation; version 2
  of the License. See COPYING or main.m for more information.
*/

#ifndef TerminalView_h
#define TerminalView_h

#include <stdint.h>

#import <Foundation/NSFileHandle.h>
#include "Foundation/NSObjCRuntime.h"
#import <AppKit/NSScroller.h>
#import <AppKit/NSView.h>
#import <AppKit/NSMenu.h>

#import "Terminal.h"
#import "TerminalParser_Linux.h"

#import "Defaults.h"

#define SCROLLBACK_DEFAULT 256
#define SCROLLBACK_MAX INT_MAX

extern NSString *TerminalViewBecameIdleNotification;
extern NSString *TerminalViewBecameNonIdleNotification;
extern NSString *TerminalViewTitleDidChangeNotification;
extern NSString *TerminalViewSizeDidChangeNotification;

struct selection_range {
  int location, length;
};

@interface TerminalView : NSView
{
  Defaults *defaults;
  NSString *xtermTitle;
  NSString *xtermIconTitle;

  NSString *programPath;
  NSString *childTerminalName;
  int child_pid;

  int master_fd;
  NSFileHandle *masterFDHandle;

  NSObject<TerminalParser> *terminalParser;

  NSFont *font;
  NSFont *boldFont;
  int font_encoding;
  int boldFont_encoding;
  float fx, fy, fx0, fy0;

  struct {
    int x0, y0, x1, y1;
  } dirty;

  unsigned char *write_buf;
  int write_buf_len;
  int write_buf_size;

  // ---
  // Scrolling
  // ---
  NSScroller *scroller;
  BOOL shouldScrollBottomOnInput; /* preference */

  // Scrollback
  screen_char_t *scrollback; /* scrollback buffer content storage */
  int curr_sb_position;      /* 0 = bottom; negative value = posision */
  int max_sb_depth;          /* maximum scrollback size in lines */
  int curr_sb_depth;         /* current scrollback size in lines */
  int alloc_sb_depth;        /* current number of lines which have allocated memory for */

  /* Scrolling by compositing takes a long while, so we break out of such
     loops fairly often to process other events */
  int num_scrolls;
  /* To avoid doing lots of scrolling compositing, we combine multiple
     full-screen scrolls. pending_scroll is the combined pending line delta */
  int pending_scroll;

  // ---
  // Screen - visible part of terminal contents
  // ---
  screen_char_t *screen;
  int screen_width;   // window width in characters (screen_char_t)
  int screen_height;  // window height in lines

  // Alternate screen buffer (xterm 1047/1049)
  screen_char_t *alt_screen_buffer;
  int alt_screen_alloc_w, alt_screen_alloc_h;
  BOOL on_alt_screen;

  int cursor_x, cursor_y;
  int current_x, current_y;

  int draw_all; /* 0=only lazy, 1=don't know, do all, 2=do all */
  BOOL shouldDrawCursor;

  BOOL shouldIgnoreResize;
  BOOL shouldUpdateTitlebar;
  BOOL isActivityMonitorEnabled;
  BOOL cursorVisible;

  float border_x, border_y;
  float requested_border_x, requested_border_y;
  CGFloat aligned_scale;

  // Selection
  struct selection_range selection;
  NSString *additionalWordCharacters;

  // ------
  // Colors
  // ------
  NSColor *cursorColor;
  NSUInteger cursorStyle;
  BOOL cursor_blink_visible;
  // Window:Background
  CGFloat WIN_BG_H;
  CGFloat WIN_BG_S;
  CGFloat WIN_BG_B;

  // Window:Selection
  CGFloat WIN_SEL_H;
  CGFloat WIN_SEL_S;
  CGFloat WIN_SEL_B;

  // Text:Normal
  CGFloat TEXT_NORM_H;
  CGFloat TEXT_NORM_S;
  CGFloat TEXT_NORM_B;

  // Text:Blink
  CGFloat TEXT_BLINK_H;
  CGFloat TEXT_BLINK_S;
  CGFloat TEXT_BLINK_B;

  // Text:Bold
  CGFloat TEXT_BOLD_H;
  CGFloat TEXT_BOLD_S;
  CGFloat TEXT_BOLD_B;

  // Text:Inverse
  CGFloat INV_BG_H;
  CGFloat INV_BG_S;
  CGFloat INV_BG_B;
  CGFloat INV_FG_H;
  CGFloat INV_FG_S;
  CGFloat INV_FG_B;

  // Per-instance state for the _CONTENT_ACTIVITY titlebar signal.
  // Must be per-instance: a static would let only the first terminal window
  // ever signal, and would let one busy terminal suppress all others.
  void *actDpy;
  unsigned long actWin;
  unsigned long actAtom;
  NSTimeInterval actLast;

  /* Input methods: the text being composed (drawn at the cursor), nil
     when none; the key -interpretKeyEvents: is on, and whether something
     took it. */
  NSAttributedString *_marked;
  NSRange _markedSelection;
  NSEvent *_currentKey;
  BOOL _keyHandled;
  BOOL _keySent;          // a callback already sent the key itself to the terminal
  BOOL _abandonPending;   // tell the input method once its callback has returned
}

- initWithPreferences:(id)preferences;
- (Defaults *)preferences;  // used by terminal parser
- (BOOL)resizeScrollbackBuffer:(BOOL)shouldGrow;

- (NSObject<TerminalParser> *)terminalParser;

- (NSRange)selectedRange;
- (void)setSelectedRange:(NSRange)range;
- (void)scrollRangeToVisible:(NSRange)range;
- (NSString *)stringRepresentation;

- (void)setIgnoreResize:(BOOL)ignore;
- (void)setBorderX:(float)x Y:(float)y;
// The cell size in points, aligned to the device pixels of the window.
- (NSSize)characterCellSize;
// Aligns cells, border and lines to the device pixels of the window's
// current scale factor and redraws everything.
- (void)alignToWindowScale;

- (void)setAdditionalWordCharacters:(NSString *)str;

- (void)setFont:(NSFont *)aFont;
- (void)setBoldFont:(NSFont *)bFont;
- (int)scrollBufferLength;
- (BOOL)setScrollBufferMaxLength:(int)lines;
- (void)setScrollBottomOnInput:(BOOL)scrollBottom;
- (void)setCursorStyle:(NSUInteger)style;
- (void)blinkCursor;

- (void)setCharset:(NSString *)charsetName;
- (void)setDoubleEscape:(BOOL)doubleEscape;
- (void)setAlternateAsMeta:(BOOL)altAsMeta;

- (NSString *)xtermTitle;
- (NSString *)xtermIconTitle;
- (NSString *)programPath;
- (void)updateProgramPath;
- (NSString *)deviceName;
- (NSSize)windowSize;

- (BOOL)isUserProgramRunning;
// The pty's foreground process group, -1 when there is no pty or it cannot
// be read; and the shell (or program) started in it, 0 before that.
- (pid_t)foregroundProcessGroup;
- (pid_t)shellPID;

+ (void)registerPasteboardTypes;

@end

@interface TerminalView (display) <TerminalScreen>

- (void)updateColors:(Defaults *)prefs;
- (void)setNeedsLazyDisplayInRect:(NSRect)r;

@end

@interface TerminalView (scrolling)
- (void)setScroller:(NSScroller *)sc;
@end

@interface TerminalView (Input_Output) <RunLoopEvents>

- (void)readData;
- (void)writeData;

- (void)closeProgram;

// Next 3 methods return PID of program
- (int)runProgram:(NSString *)path withArguments:(NSArray *)args initialInput:(NSString *)d;
- (int)runProgram:(NSString *)path
    withArguments:(NSArray *)args
      inDirectory:(NSString *)directory
     initialInput:(NSString *)d
             arg0:(NSString *)arg0;
- (int)runShell;
// Same as -runShell, but the shell starts in the given directory.
- (int)runShellInDirectory:(NSString *)directory;
// Same, and the shell is given command followed by a newline as its first
// input, so quitting the program leaves the shell in the window.
- (int)runShellInDirectory:(NSString *)directory initialCommand:(NSString *)command;

@end

#endif
