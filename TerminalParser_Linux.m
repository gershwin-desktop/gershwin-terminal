/*
  Copyright (c) 2002, 2003 Alexander Malmberg <alexander@malmberg.org>
  Copyright (c) 2017 Sergii Stoian <stoyan255@gmail.com>

  This file is a part of Terminal.app. Terminal.app is free software; you
  can redistribute it and/or modify it under the terms of the GNU General
  Public License as published by the Free Software Foundation; version 2
  of the License. See COPYING or main.m for more information.
*/
/*
  lots borrowed from linux/drivers/char/console.c, GNU GPL:ed
*/
/*
  linux/drivers/char/console.c

  Copyright (C) 1991, 1992  Linus Torvalds
*/

#include <Foundation/NSString.h>
#include <Foundation/NSDebug.h>
#include <AppKit/NSGraphics.h>

#include <netinet/in.h>

/* TODO */
#include <AppKit/NSEvent.h>

#include "TerminalParser_Linux.h"
#include "CharacterWidth.h"

#import "Defaults.h"

#include "charmaps.h"

#define set_translate(charset, foo) _set_translate(charset)
static const unichar *_set_translate(int charset)
{
  if (charset < 0 || charset >= 4)
    return translate_maps[0];
  return translate_maps[charset];
}

@interface TerminalParser_Linux (private)

#define csi_J(foo, vpar) [self _csi_J:vpar]
#define csi_K(foo, vpar) [self _csi_K:vpar]
#define csi_L(foo, vpar) [self _csi_L:vpar]
#define csi_M(foo, vpar) [self _csi_M:vpar]
#define csi_P(foo, vpar) [self _csi_P:vpar]
#define csi_X(foo, vpar) [self _csi_X:vpar]
#define csi_at(foo, vpar) [self _csi_at:vpar]
#define csi_m(foo) [self _csi_m]

- (void)_csi_J:(int)vpar;
- (void)_csi_K:(int)vpar;
- (void)_csi_L:(unsigned int)vpar;
- (void)_csi_M:(unsigned int)vpar;
- (void)_csi_P:(unsigned int)vpar;
- (void)_csi_X:(int)vpar;
- (void)_csi_at:(unsigned int)vpar;
- (void)_csi_m;

- (void)_default_attr;
- (void)_update_attr;

- (void)_putCodePoint:(uint32_t)cp attributes:(screen_char_t)ch;
- (void)_putChar:(screen_char_t)ch width:(int)char_width;
- (void)_eraseWideCharacterOverlapping:(int)column;
- (void)_combineMark:(uint32_t)mark;

@end

#define SCREEN(x, y) ((x) + (y) * width)

@implementation TerminalParser_Linux

#define gotoxy(foo, new_x, new_y) \
  do {                            \
    int min_y, max_y;             \
    int _x, _y;                   \
                                  \
    if (new_x < 0)                \
      _x = 0;                     \
    else if (new_x >= width)      \
      _x = width - 1;             \
    else                          \
      _x = new_x;                 \
    if (decom) {                  \
      min_y = top;                \
      max_y = bottom;             \
    } else {                      \
      min_y = 0;                  \
      max_y = height;             \
    }                             \
    if (new_y < min_y)            \
      _y = min_y;                 \
    else if (new_y >= max_y)      \
      _y = max_y - 1;             \
    else                          \
      _y = new_y;                 \
    x = _x;                       \
    y = _y;                       \
    [ts ts_gotoX:x Y:y];          \
  } while (0)

#define gotoxay(foo, nx, ny) gotoxy(foo, nx, decom ? top + ny : ny)

#define save_cur(foo)        \
  do {                       \
    saved_x = x;             \
    saved_y = y;             \
    s_intensity = intensity; \
    s_underline = underline; \
    s_blink = blink;         \
    s_reverse = reverse;     \
    s_charset = charset;     \
    s_color = color;         \
    saved_G0 = G0_charset;   \
    saved_G1 = G1_charset;   \
  } while (0)

#define restore_cur(foo)                                                    \
  do {                                                                      \
    gotoxy(currcons, saved_x, saved_y);                                     \
    intensity = s_intensity;                                                \
    underline = s_underline;                                                \
    blink = s_blink;                                                        \
    reverse = s_reverse;                                                    \
    charset = s_charset;                                                    \
    color = s_color;                                                        \
    G0_charset = saved_G0;                                                  \
    G1_charset = saved_G1;                                                  \
    translate = set_translate(charset ? G1_charset : G0_charset, currcons); \
  } while (0)

/* Called when an OSC non-title sequence terminates. osc_num holds the
   numeric command; osc_buf/osc_buf_len holds the ';'-delimited payload. */
- (void)_handle_osc
{
  /* OSC 11 ; ? ST : query window background color. Reply with
     ESC ] 11 ; rgb:RRRR/GGGG/BBBB ESC \ */
  if (osc_num == 11 && osc_buf_len >= 1 && osc_buf[0] == '?') {
    double r = 0.0, g = 0.0, b = 0.0;
    if ([(id)ts respondsToSelector:@selector(ts_getBackgroundRGBR:G:B:)]) {
      [ts ts_getBackgroundRGBR:&r G:&g B:&b];
    }
    unsigned int R = (unsigned int)(r * 65535.0);
    unsigned int G = (unsigned int)(g * 65535.0);
    unsigned int B = (unsigned int)(b * 65535.0);
    if (R > 0xffff) R = 0xffff;
    if (G > 0xffff) G = 0xffff;
    if (B > 0xffff) B = 0xffff;
    char reply[64];
    snprintf(reply, sizeof(reply),
             "\033]11;rgb:%04x/%04x/%04x\033\\", R, G, B);
    [ts ts_sendCString:reply];
  }
  /* All other OSC (4,8,10,12,52,104,110-119,etc.) silently consumed. */
}

- (void)_reset_terminal
{
  top = 0;
  bottom = height;
  vc_state = ESnormal;
  ques = 0;
  priv_intro = 0;
  saw_space = 0;
  osc_num = 0;
  osc_buf_len = 0;
  title_len = 0;

  translate = set_translate(LAT1_MAP, currcons);
  G0_charset = LAT1_MAP;
  G1_charset = GRAF_MAP;

  charset = 0;
  //	report_mouse	= 0;
  utf = 0;
  utf_count = 0;

  disp_ctrl = 0;
  toggle_meta = 0;
  kbd_flags = 0;

  decscnm = 0;
  decom = 0;
  decawm = 1;
  deccm = 1;
  decim = 0;

  if ([(NSObject *)ts respondsToSelector:@selector(ts_setCursorVisible:)]) {
    [(id)ts ts_setCursorVisible:YES];
  }

#if 0
  set_kbd(decarm);
  clr_kbd(decckm);
  clr_kbd(kbdapplic);
  clr_kbd(lnm);
  kbd_table[currcons].lockstate = 0;
  kbd_table[currcons].slockstate = 0;
  kbd_table[currcons].ledmode = LED_SHOW_FLAGS;
  kbd_table[currcons].ledflagstate = kbd_table[currcons].default_ledflagstate;
  set_leds();

  cursor_type = CUR_DEFAULT;
  complement_mask = s_complement_mask;
#endif

  [self _default_attr];
  [self _update_attr];
  last_drawn_char = video_erase_char;
  last_drawn_width = 1;

  tab_stop[0] = 0x01010100;
  tab_stop[1] = tab_stop[2] = tab_stop[3] = tab_stop[4] = tab_stop[5] = tab_stop[6] = tab_stop[7] =
      0x01010101;

  gotoxy(currcons, 0, 0);
  save_cur(currcons);
  [self _csi_J:2];
}

//-------------------------------------------------------------------------------
// ECMA-48 CSI sequences: CSI (or ESC [) is followed by a sequence of parameters,
// at most NPAR(16), that are decimal numbers separated by semicolons.
// The action of a CSI sequence is determined by its final character.
//-------------------------------------------------------------------------------

// ESC [ J	ED	Erase display (default: from cursor to end of display).
// 			ESC [ 1 J: erase from start to cursor.
//			ESC [ 2 J: erase whole display.
// 			ESC [ 3 J: erase whole display including scroll-back
//			buffer (since Linux 3.0).
- (void)_csi_J:(int)vpar
{
  unsigned int count;
  int start;

  switch (vpar) {
    case 0: /* erase from cursor to end of display */
      count = width * height - (x + y * width);
      start = SCREEN(x, y);
      break;
    case 1: /* erase from start to cursor */
      count = x + y * width + 1;
      start = SCREEN(0, 0);
      break;
    case 2: /* erase whole display */
      count = width * height;
      start = SCREEN(0, 0);
      break;
    default:
      return;
  }
  [ts ts_putChar:video_erase_char count:count offset:start];
}

// ESC [ K	EL	Erase line (default: from cursor to end of line).
// 			ESC [ 1 K: erase from start of line to cursor.
// 			ESC [ 2 K: erase whole line.
- (void)_csi_K:(int)vpar
{
  unsigned int count;
  int start;

  switch (vpar) {
    case 0: /* erase from cursor to end of line */
      count = width - x;
      start = SCREEN(x, y);
      break;
    case 1: /* erase from start of line to cursor */
      count = x + 1;
      start = SCREEN(0, y);
      break;
    case 2: /* erase whole line */
      count = width;
      start = SCREEN(0, y);
      break;
    default:
      return;
  }
  [ts ts_putChar:video_erase_char count:count offset:start];
}

// ESC [ X	ECH	Erase the indicated # of characters on current line.
- (void)_csi_X:(int)vpar /* erase the following vpar positions */
{                        /* not vt100? */
  int count;

  if (!vpar) {
    vpar++;
  }
  count = (vpar > width - x) ? (width - x) : vpar;

  [ts ts_putChar:video_erase_char count:count offset:SCREEN(x, y)];
}

//-------------------------------------------------------------------------------
// ESC [ m	SGR	Set attributes
//			(see console_codes(4), ECMA-48 Set Graphics Rendition).
- (void)_default_attr
{
  intensity = 1;
  underline = 0;
  reverse = 0;
  blink = 0;
  color = def_color;
  rgb_flags = 0;
  fg_rgb = 0;
  bg_rgb = 0;
}

- (void)_update_attr
{
  video_erase_char.ch = ' ';
  video_erase_char.color = color;
  video_erase_char.attr = (intensity) | (underline << 2) | (reverse << 3) | (blink << 4);
  video_erase_char.rgb_flags = rgb_flags;
  video_erase_char.fg_rgb = fg_rgb;
  video_erase_char.bg_rgb = bg_rgb;
  video_erase_char._pad = 0;
}

/* Standard xterm 256-color palette -> 0x00RRGGBB. */
static unsigned int _xterm_256_to_rgb(int idx)
{
  static const unsigned char basic16[16][3] = {
    {  0,  0,  0}, {205,  0,  0}, {  0,205,  0}, {205,205,  0},
    {  0,  0,238}, {205,  0,205}, {  0,205,205}, {229,229,229},
    {127,127,127}, {255,  0,  0}, {  0,255,  0}, {255,255,  0},
    { 92, 92,255}, {255,  0,255}, {  0,255,255}, {255,255,255},
  };
  if (idx < 0) idx = 0;
  if (idx > 255) idx = 255;
  if (idx < 16) {
    return (basic16[idx][0] << 16) | (basic16[idx][1] << 8) | basic16[idx][2];
  }
  if (idx < 232) {
    int n = idx - 16;
    static const unsigned char cube[6] = {0, 95, 135, 175, 215, 255};
    int r = cube[(n / 36) % 6];
    int g = cube[(n / 6) % 6];
    int b = cube[n % 6];
    return (r << 16) | (g << 8) | b;
  }
  int v = 8 + (idx - 232) * 10;
  return (v << 16) | (v << 8) | v;
}

static unsigned char color_table[] = {0, 4, 2, 6, 1, 5, 3, 7, 8, 12, 10, 14, 9, 13, 11, 15};

- (void)_csi_m
{
  int i;

  for (i = 0; i <= npar; i++)
    switch (par[i]) {
      case 0:  // reset all attributes to their defaults
        [self _default_attr];
        break;
      case 1:  // set bold
        intensity = 2;
        break;
      case 2:  // set half-bright (simulated with color on a color display)
        intensity = 0;
        break;
      case 4:  // set  underscore (simulated with color on a color display)
        underline = 1;
        break;
      case 5:  // set blink
        blink = 1;
        break;
      case 7:  // set reverse video
        reverse = 1;
        break;
      case 10: /* reset  selected mapping, display control flag, and toggle
                * meta flag (ECMA-48 says "primary font"). */
        translate = set_translate(charset == 0 ? G0_charset : G1_charset, currcons);
        disp_ctrl = 0;
        toggle_meta = 0;
        break;
      case 11: /* select null mapping, set display control flag, reset toggle
                  meta flag (ECMA-48 says "first alternate font"). */
        translate = set_translate(IBMPC_MAP, currcons);
        disp_ctrl = 1;
        toggle_meta = 0;
        break;
      case 12: /* select null mapping, set display control flag, set toggle
                  meta flag (ECMA-48 says "second  alternate  font"). The
                  toggle meta flag causes the high bit of a byte to be toggled
                  before the mapping table translation is done. */
        translate = set_translate(IBMPC_MAP, currcons);
        disp_ctrl = 1;
        toggle_meta = 1;
        break;
      case 21:  // set normal intensity
      case 22:  // set normal intensity
        intensity = 1;
        break;
      case 24:  // underline off
        // fprintf(stderr, "TParser: underline off\n");
        underline = 0;
        break;
      case 25:  // blink off
        blink = 0;
        break;
      case 27:  // reverse video off
        reverse = 0;
        break;
      case 38: /* extended foreground: 38;5;N or 38;2;R;G;B */
        if (i + 2 <= npar && par[i + 1] == 5) {
          int idx = par[i + 2];
          fg_rgb = _xterm_256_to_rgb(idx);
          rgb_flags |= SC_FG_RGB;
          if (idx < 16) {
            color = (color & 0xf0) | color_table[idx & 0x0f];
          }
          i += 2;
        } else if (i + 4 <= npar && par[i + 1] == 2) {
          int r = par[i + 2] & 0xff;
          int g = par[i + 3] & 0xff;
          int b = par[i + 4] & 0xff;
          fg_rgb = (r << 16) | (g << 8) | b;
          rgb_flags |= SC_FG_RGB;
          i += 4;
        } else {
          /* Legacy Linux console behavior. */
          color = (def_color & 0x0f) | background;
          underline = 1;
        }
        break;
      case 39:  // set underscore off, set default foreground color
        color = (def_color & 0x0f) | background;
        underline = 0;
        rgb_flags &= ~SC_FG_RGB;
        fg_rgb = 0;
        break;
      case 48: /* extended background: 48;5;N or 48;2;R;G;B */
        if (i + 2 <= npar && par[i + 1] == 5) {
          int idx = par[i + 2];
          bg_rgb = _xterm_256_to_rgb(idx);
          rgb_flags |= SC_BG_RGB;
          if (idx < 16) {
            color = (color & 0x0f) | (color_table[idx & 0x0f] << 4);
          }
          i += 2;
        } else if (i + 4 <= npar && par[i + 1] == 2) {
          int r = par[i + 2] & 0xff;
          int g = par[i + 3] & 0xff;
          int b = par[i + 4] & 0xff;
          bg_rgb = (r << 16) | (g << 8) | b;
          rgb_flags |= SC_BG_RGB;
          i += 4;
        }
        break;
      case 49:  // set default background color
        color = (def_color & 0xf0) | foreground;
        rgb_flags &= ~SC_BG_RGB;
        bg_rgb = 0;
        break;
      default:
        if ((par[i] >= 30 && par[i] <= 37)) {
          color = color_table[par[i] - 30] | background;
          rgb_flags &= ~SC_FG_RGB;
        } else if (par[i] >= 40 && par[i] <= 47) {
          color = (color_table[par[i] - 40] << 4) | foreground;
          rgb_flags &= ~SC_BG_RGB;
        } else if (par[i] >= 90 && par[i] <= 97) {
          /* bright foreground */
          color = (color_table[par[i] - 90] | 0x08) | background;
          rgb_flags &= ~SC_FG_RGB;
        } else if (par[i] >= 100 && par[i] <= 107) {
          /* bright background */
          color = ((color_table[par[i] - 100] | 0x08) << 4) | foreground;
          rgb_flags &= ~SC_BG_RGB;
        }
        break;
    }

  [self _update_attr];
}

//-------------------------------------------------------------------------------
// ESC [ @	ICH	Insert the indicated # of blank characters.
#define scrup(foo, t, b, nr, indirect_scroll)                                              \
  do {                                                                                     \
    int scrup_nr = nr;                                                                     \
                                                                                           \
    if (t + scrup_nr >= b)                                                                 \
      scrup_nr = b - t - 1;                                                                \
    if (b > height || t >= b || scrup_nr < 1)                                              \
      return;                                                                              \
    [ts ts_scrollUpTop:t bottom:b rows:scrup_nr save:indirect_scroll];                     \
    [ts ts_putChar:video_erase_char count:width * scrup_nr offset:width * (b - scrup_nr)]; \
  } while (0)

#define scrdown(foo, t, b, nr)                                    \
  do {                                                            \
    unsigned int step;                                            \
    int scrdown_nr = nr;                                          \
                                                                  \
    if ((t + scrdown_nr) >= b)                                    \
      scrdown_nr = b - t - 1;                                     \
    if (b > height || t >= b || scrdown_nr < 1)                   \
      return;                                                     \
    step = width * scrdown_nr;                                    \
    [ts ts_scrollDownTop:t bottom:b rows:scrdown_nr];             \
    [ts ts_putChar:video_erase_char count:step offset:t * width]; \
  } while (0)

#define insert_char(foo, nr)                             \
  do {                                                   \
    [ts ts_shiftRow:y at:x delta:nr];                    \
    [ts ts_putChar:video_erase_char count:nr atX:x Y:y]; \
  } while (0)

#define delete_char(foo, nr)                                      \
  do {                                                            \
    [ts ts_shiftRow:y at:x + nr delta:-nr];                       \
    [ts ts_putChar:video_erase_char count:nr atX:width - nr Y:y]; \
  } while (0)

- (void)_csi_at:(unsigned int)nr
{
  if (nr > width - x) {
    nr = width - x;
  } else if (!nr) {
    nr = 1;
  }
  insert_char(currcons, nr);
}

//-------------------------------------------------------------------------------
// ESC [ L	IL	Insert the indicated # of blank lines.
- (void)_csi_L:(unsigned int)nr
{
  if (nr > height - y) {
    nr = height - y;
  } else if (!nr) {
    nr = 1;
  }
  scrdown(foo, y, bottom, nr);
}

//-------------------------------------------------------------------------------
// ESC [ P	DCH	Delete the indicated # of characters on current line.
- (void)_csi_P:(unsigned int)nr
{
  if (nr > width - x) {
    nr = width - x;
  } else if (!nr) {
    nr = 1;
  }
  delete_char(currcons, nr);
}

// ESC [ M	DL	Delete the indicated # of lines.
- (void)_csi_M:(unsigned int)nr
{
  if (nr > height - y) {
    nr = height - y;
  } else if (!nr) {
    nr = 1;
  }
  scrup(foo, y, bottom, nr, NO);
}

#define decckm 0x01
#define kbdapplic 0x02
#define lnm 0x04
#define decarm 0x08
#define set_kbd(foo) (kbd_flags |= (foo))
#define clr_kbd(foo) (kbd_flags &= ~(foo))
#define is_kbd(foo) (kbd_flags & (foo))

#define set_mode(foo, on_off) [self _set_mode:on_off]
- (void)_set_mode:(int)on_off
{
  int i;

  for (i = 0; i <= npar; i++)
    if (ques)
      switch (par[i]) { /* DEC private modes set/reset */
        case 1:         /* Cursor keys send ^[Ox/^[[x */
          if (on_off) {
            set_kbd(decckm);
          } else {
            clr_kbd(decckm);
          }
          break;
        case 3: /* 80/132 mode switch unimplemented */
          NSDebugLLog(@"term", @"ignore _set_mode 3");
#if 0
        deccolm = on_off;
        (void) vc_resize(height, deccolm ? 132 : 80);
        /* this alone does not suffice; some user mode
           utility has to change the hardware regs */
#endif
          break;
        case 5: /* Inverted screen on/off */
          if (decscnm != on_off) {
            decscnm = on_off;
            [self _update_attr]; /* TODO? */
          }
          break;
        case 6: /* Origin relative/absolute */
          decom = on_off;
          gotoxay(currcons, 0, 0);
          break;
        case 7: /* Autowrap on/off */
          decawm = on_off;
          break;
        case 8: /* Autorepeat on/off */
          NSDebugLLog(@"term", @"ignore _set_mode 8");
#if 0
        if (on_off)
          set_kbd(decarm);
        else
          clr_kbd(decarm);
#endif
          break;
        case 9:
          NSDebugLLog(@"term", @"ignore _set_mode 9");
#if 0
        report_mouse = on_off ? 1 : 0;
#endif
          break;
        case 25: /* Cursor on/off */
          deccm = on_off;
          if ([(NSObject *)ts respondsToSelector:@selector(ts_setCursorVisible:)]) {
            [(id)ts ts_setCursorVisible:!!on_off];
          }
          break;
        case 1000: /* X11 mouse: button press/release */
          mouse_mode = on_off ? 1000 : 0;
          break;
        case 1002: /* button-event mouse (with drag) */
          mouse_mode = on_off ? 1002 : 0;
          break;
        case 1003: /* any-event mouse */
          mouse_mode = on_off ? 1003 : 0;
          break;
        case 1004: /* focus in/out events */
          focus_events = on_off ? YES : NO;
          break;
        case 1005: /* UTF-8 mouse encoding - accept, no-op */
          break;
        case 1006: /* SGR mouse encoding */
          mouse_sgr = on_off ? YES : NO;
          break;
        case 1015: /* urxvt mouse encoding - accept, no-op */
          break;
        case 1047: /* use alternate screen buffer */
        case 1049: /* save cursor & use alternate screen buffer */
          if (on_off && !on_alt_screen) {
            if (par[i] == 1049) {
              alt_saved_x = x;
              alt_saved_y = y;
            }
            if ([(NSObject *)ts respondsToSelector:@selector(ts_setAlternateScreen:clearOnEnter:)]) {
              [ts ts_setAlternateScreen:YES clearOnEnter:YES];
            }
            on_alt_screen = YES;
          } else if (!on_off && on_alt_screen) {
            if ([(NSObject *)ts respondsToSelector:@selector(ts_setAlternateScreen:clearOnEnter:)]) {
              [ts ts_setAlternateScreen:NO clearOnEnter:NO];
            }
            on_alt_screen = NO;
            if (par[i] == 1049) {
              x = alt_saved_x;
              y = alt_saved_y;
              [ts ts_gotoX:x Y:y];
            }
          }
          break;
        case 1048: /* save/restore cursor */
          if (on_off) {
            alt_saved_x = x;
            alt_saved_y = y;
          } else {
            x = alt_saved_x;
            y = alt_saved_y;
            [ts ts_gotoX:x Y:y];
          }
          break;
        case 2004: /* bracketed paste */
          bracketed_paste = on_off ? YES : NO;
          break;
      }
    else
      switch (par[i]) { /* ANSI modes set/reset */
        case 3:         /* Monitor (display ctrls) */
          disp_ctrl = on_off;
          break;
        case 4: /* Insert Mode on/off */
          decim = on_off;
          break;
        case 20: /* Lf, Enter == CrLf/Lf */
          NSDebugLLog(@"term", @"ignore _set_mode 20");
#if 0
        if (on_off)
          set_kbd(lnm);
        else
          clr_kbd(lnm);
#endif
          break;
      }
}

#define setterm_command(foo) [self _setterm_command]
- (void)_setterm_command
{
  NSDebugLLog(@"term", @"ignore _setterm_command %i\n", par[0]);
  /* TODO: will need _update_attr */
  switch (par[0]) {
#if 0
  case 1:	/* set color for underline mode */
    if (can_do_color && par[1] < 16) {
      ulcolor = color_table[par[1]];
      if (underline)
        update_attr(currcons);
    }
    break;
  case 2:	/* set color for half intensity mode */
    if (can_do_color && par[1] < 16) {
      halfcolor = color_table[par[1]];
      if (intensity == 0)
        update_attr(currcons);
    }
    break;
#endif
    case 8: /* store colors as defaults */
      def_color = color;
      /*			if (hi_font_mask == 0x100)
                          def_color >>= 1;*/
      [self _default_attr];
      [self _update_attr];
      break;
#if 0
  case 9:	/* set blanking interval */
    blankinterval = ((par[1] < 60) ? par[1] : 60) * 60 * HZ;
    poke_blanked_console();
    break;
  case 10: /* set bell frequency in Hz */
    if (npar >= 1)
      bell_pitch = par[1];
    else
      bell_pitch = DEFAULT_BELL_PITCH;
    break;
  case 11: /* set bell duration in msec */
    if (npar >= 1)
      bell_duration = (par[1] < 2000) ?
        par[1]*HZ/1000 : 0;
    else
      bell_duration = DEFAULT_BELL_DURATION;
        break;
  case 12: /* bring specified console to the front */
    if (par[1] >= 1 && vc_cons_allocated(par[1]-1))
      set_console(par[1] - 1);
    break;
  case 13: /* unblank the screen */
    poke_blanked_console();
    break;
  case 14: /* set vesa powerdown interval */
    vesa_off_interval = ((par[1] < 60) ? par[1] : 60) * 60 * HZ;
    break;
#endif
  }
}

- (void)processByte:(unsigned char)c
{
#define lf()                                                                 \
  do {                                                                       \
    if ((y + 1) == bottom) {                                                 \
      scrup(foo, top, bottom, 1, (top == 0 && bottom == height) ? YES : NO); \
    } else if (y < (height - 1)) {                                           \
      y++;                                                                   \
      [ts ts_gotoX:x Y:y];                                                   \
    }                                                                        \
  } while (0)

#define ri()                        \
  do {                              \
    if (y == top) {                 \
      scrdown(foo, top, bottom, 1); \
    } else if (y > 0) {             \
      y--;                          \
      [ts ts_gotoX:x Y:y];          \
    }                               \
  } while (0)

#define cr()             \
  do {                   \
    x = 0;               \
    [ts ts_gotoX:x Y:y]; \
  } while (0)

#define cursor_report(foo, bar)                                    \
  do {                                                             \
    char buf[40];                                                  \
                                                                   \
    sprintf(buf, "\033[%d;%dR", y + (decom ? top + 1 : 1), x + 1); \
    [ts ts_sendCString:buf];                                       \
  } while (0)

#define status_report(foo)         \
  do {                             \
    [ts ts_sendCString:"\033[0n"]; \
  } while (0)

#define VT102ID "\033[?6c"
#define respond_ID(foo)          \
  do {                           \
    [ts ts_sendCString:VT102ID]; \
  } while (0)

  switch (c) {
    case 0:
      return;
    case 7:
      if (vc_state == EStitle_buf) {
        NSString *new_title;
        title_buf[title_len] = 0;
        new_title = [NSString stringWithCString:title_buf];
        [ts ts_setTitle:new_title type:title_type];
        vc_state = ESnormal;

        return;
      }
      if (vc_state == ESosc_drain || vc_state == ESosc_num ||
          vc_state == ESnonstd) {
        if (vc_state == ESosc_drain) {
          osc_buf[osc_buf_len < sizeof(osc_buf) ? osc_buf_len
                                                : sizeof(osc_buf) - 1] = 0;
          [self _handle_osc];
        }
        vc_state = ESnormal;
        return;
      }
      NSBeep();
      return;
    case 8:
      if (x > 0) {
        x--;
        [ts ts_gotoX:x Y:y];
      }
      return;
    case 9:
      while (x < width - 1) {
        x++;
        if (tab_stop[x >> 5] & (1 << (x & 31))) {
          break;
        }
      }
      [ts ts_gotoX:x Y:y];
      return;
    case 10:
    case 11:
    case 12:
      lf();
      /*		if (!is_kbd(lnm))*/
      return;
    case 13:
      cr();
      return;
    case 14:
      charset = 1;
      translate = set_translate(G1_charset, currcons);
      disp_ctrl = 1;
      return;
    case 15:
      charset = 0;
      translate = set_translate(G0_charset, currcons);
      disp_ctrl = 0;
      return;
    case 24:
    case 26:
      vc_state = ESnormal;
      return;
    case 27:
      if (vc_state == ESosc_drain || vc_state == ESosc_num ||
          vc_state == ESnonstd || vc_state == EStitle_buf ||
          vc_state == EStitle_semi) {
        if (vc_state == ESosc_drain) {
          osc_buf[osc_buf_len < sizeof(osc_buf) ? osc_buf_len
                                                : sizeof(osc_buf) - 1] = 0;
          [self _handle_osc];
        }
        vc_state = ESosc_drain_esc;
        return;
      }
      vc_state = ESesc;
      return;
    case 127:
      //		del(currcons);
      return;
    case 128 + 27:
      // In UTF-8 (and the other iconv charsets) 0x9B is part of a
      // character, e.g. the continuation byte of U+259B, not the 8-bit CSI;
      // only plain Latin-1 mode may treat it as a control.
      if (utf || iconv_state)
        break;
      vc_state = ESsquare;
      return;
  }
  switch (vc_state) {
    case ESesc:
      vc_state = ESnormal;
      switch (c) {
        case '[':
          vc_state = ESsquare;
          return;
        case ']':
          vc_state = ESnonstd;
          return;
        case '%':
          vc_state = ESpercent;
          return;
        case 'E':
          cr();
          lf();
          return;
        case 'M':
          ri();
          return;
        case 'D':
          lf();
          return;
        case 'H':
          tab_stop[x >> 5] |= (1 << (x & 31));
          return;
        case 'Z':
          respond_ID(foo);
          return;
        case '7':
          save_cur(currcons);
          return;
        case '8':
          restore_cur(currcons);
          return;
        case '(':
          vc_state = ESsetG0;
          return;
        case ')':
          vc_state = ESsetG1;
          return;
        case '#':
          vc_state = EShash;
          return;
        case 'c':
          [self _reset_terminal];
          return;
        case '>': /* Numeric keypad */
          NSDebugLLog(@"term", @"ESesc >  keypad");
          clr_kbd(kbdapplic);
          return;
        case '=': /* Appl. keypad */
          NSDebugLLog(@"term", @"ESesc =  keypad");
          set_kbd(kbdapplic);
          return;
      }
      return;
    case ESnonstd:
      /* OSC: ESC ] <num> ; <payload> (BEL | ESC \) */
      if (c >= '0' && c <= '9') {
        osc_num = c - '0';
        osc_buf_len = 0;
        vc_state = ESosc_num;
        return;
      }
      switch (c) {
        case 'P':
          NSDebugLLog(@"term", @"ignore ESnonstd P");
          vc_state = ESpalette;
          return;
        case 'R':
          NSDebugLLog(@"term", @"ignore ESnonstd R");
          vc_state = ESnormal;
          return;
        case 7:
          vc_state = ESnormal;
          return;
        case 27:
          vc_state = ESosc_drain_esc;
          return;
      }
      vc_state = ESnormal;
      return;
    case ESosc_num:
      if (c >= '0' && c <= '9') {
        osc_num = osc_num * 10 + (c - '0');
        return;
      }
      if (c == ';') {
        if (osc_num == 0 || osc_num == 1 || osc_num == 2) {
          title_type = osc_num;
          title_len = 0;
          vc_state = EStitle_buf;
        } else {
          /* Buffer OSC payload (for OSC 11 ? reply), else drain silently. */
          osc_buf_len = 0;
          vc_state = ESosc_drain;
        }
        return;
      }
      if (c == 7 || c == 27) {
        /* terminator right after number */
        vc_state = (c == 27) ? ESosc_drain_esc : ESnormal;
        return;
      }
      vc_state = ESnormal;
      return;
    case ESosc_drain:
      if (c == 7) {
        osc_buf[osc_buf_len < sizeof(osc_buf) ? osc_buf_len : sizeof(osc_buf) - 1] = 0;
        [self _handle_osc];
        vc_state = ESnormal;
        return;
      }
      if (c == 27) {
        osc_buf[osc_buf_len < sizeof(osc_buf) ? osc_buf_len : sizeof(osc_buf) - 1] = 0;
        [self _handle_osc];
        vc_state = ESosc_drain_esc;
        return;
      }
      if (osc_buf_len < sizeof(osc_buf) - 1) {
        osc_buf[osc_buf_len++] = c;
      }
      return;
    case ESosc_drain_esc:
      /* Consume the '\' of ST, or anything else; then back to normal. */
      vc_state = ESnormal;
      return;
    case EStitle_semi:
      if (c == ';') {
        vc_state = EStitle_buf;
        title_len = 0;
      } else {
        vc_state = ESnormal;
      }
      return;
    case EStitle_buf:
      if (title_len == TITLE_BUF_SIZE) {
        vc_state = ESnormal;
      } else {
        title_buf[title_len++] = c;
      }
      return;
    case ESpalette:
      NSDebugLLog(@"term", @"ignore palette sequence (2)");
#if 0
    if ( (c>='0'&&c<='9') || (c>='A'&&c<='F') || (c>='a'&&c<='f') ) {
      par[npar++] = (c>'9' ? (c&0xDF)-'A'+10 : c-'0') ;
      if (npar==7) {
        int i = par[0]*3, j = 1;
        palette[i] = 16*par[j++];
        palette[i++] += par[j++];
        palette[i] = 16*par[j++];
        palette[i++] += par[j++];
        palette[i] = 16*par[j++];
        palette[i] += par[j];
        set_palette(currcons);
        vc_state = ESnormal;
      }
    } else
#endif
      vc_state = ESnormal;
      return;
    case ESsquare:
      for (npar = 0; npar < NPAR; npar++) {
        par[npar] = 0;
      }
      npar = 0;
      priv_intro = 0;
      saw_space = 0;
      vc_state = ESgetpars;
      if (c == '[') { /* Function key */
        vc_state = ESfunckey;
        return;
      }
      ques = (c == '?');
      if (ques) {
        return;
      }
      if (c == '>' || c == '=' || c == '<') {
        priv_intro = c;
        return;
      }
    case ESgetpars:
      if (c == ';' && npar < NPAR - 1) {
        npar++;
        return;
      } else if (c >= '0' && c <= '9') {
        par[npar] *= 10;
        par[npar] += c - '0';
        return;
      } else if (c == ':') {
        /* ITU-T T.416 / ECMA-48 sub-parameter separator (e.g.
           CSI 38 : 2 : : R : G : B m).  Swallow all colon-delimited
           sub-params for the current parameter position — we don't
           implement them, but must not leak them as printable text. */
        return;
      } else if (c == ' ') {
        /* SP intermediate (e.g. DECSCUSR: CSI n SP q) */
        saw_space = 1;
        return;
      } else {
        vc_state = ESgotpars;
      }
    case ESgotpars:
      vc_state = ESnormal;
      /* DECSCUSR: CSI n SP q — cursor shape. Swallow silently. */
      if (saw_space) {
        saw_space = 0;
        priv_intro = 0;
        ques = 0;
        if (c == 'q' && [(id)ts respondsToSelector:@selector(ts_setCursorShape:)]) {
          [ts ts_setCursorShape:par[0]];
        }
        return;
      }
      /* Private CSI intro ('>' or '=' or '<'): xterm modifyOtherKeys,
         version query, kitty keyboard protocol, etc. We do not implement
         any of these — consume the final byte silently so its tail is not
         leaked as printable text. */
      if (priv_intro) {
        priv_intro = 0;
        ques = 0;
        saw_space = 0;
        return;
      }
      switch (c) {
        case 'h':
          set_mode(currcons, 1);
          return;
        case 'l':
          set_mode(currcons, 0);
          return;
        case 'c':
          NSDebugLLog(@"term", @"ignore ESgotpars c");
#if 0
      if (ques) {
        if (par[0])
          cursor_type = par[0] | (par[1]<<8) | (par[2]<<16);
        else
          cursor_type = CUR_DEFAULT;
        return;
      }
#endif
          break;
        case 'n':
          if (!ques) {
            if (par[0] == 5) {
              status_report(tty);
            } else if (par[0] == 6) {
              cursor_report(currcons, tty);
            }
          }
          return;
      }
      if (ques) {
        ques = 0;
        return;
      }
      switch (c) {
        case 'G':
        case '`':
          if (par[0]) {
            par[0]--;
          }
          gotoxy(currcons, par[0], y);
          return;
        case 'A':
          if (!par[0]) {
            par[0]++;
          }
          gotoxy(currcons, x, y - par[0]);
          return;
        case 'B':
        case 'e':
          if (!par[0]) {
            par[0]++;
          }
          gotoxy(currcons, x, y + par[0]);
          return;
        case 'C':
        case 'a':
          if (!par[0]) {
            par[0]++;
          }
          gotoxy(currcons, x + par[0], y);
          return;
        case 'D':
          if (!par[0]) {
            par[0]++;
          }
          gotoxy(currcons, x - par[0], y);
          return;
        case 'E':
          if (!par[0]) {
            par[0]++;
          }
          gotoxy(currcons, 0, y + par[0]);
          return;
        case 'F':
          if (!par[0]) {
            par[0]++;
          }
          gotoxy(currcons, 0, y - par[0]);
          return;
        case 'd':
          if (par[0]) {
            par[0]--;
          }
          gotoxay(currcons, x, par[0]);
          return;
        case 'H':
        case 'f':
          if (par[0]) {
            par[0]--;
          }
          if (par[1]) {
            par[1]--;
          }
          gotoxay(currcons, par[1], par[0]);
          return;
        case 'J':
          csi_J(currcons, par[0]);
          return;
        case 'K':
          csi_K(currcons, par[0]);
          return;
        case 'L':
          csi_L(currcons, par[0]);
          return;
        case 'M':
          csi_M(currcons, par[0]);
          return;
        case 'P':
          csi_P(currcons, par[0]);
          return;
        case 'c':
          if (!par[0]) {
            respond_ID(tty);
          }
          return;
        case 'g':
          if (!par[0]) {
            tab_stop[x >> 5] &= ~(1 << (x & 31));
          } else if (par[0] == 3) {
            tab_stop[0] = tab_stop[1] = tab_stop[2] = tab_stop[3] = tab_stop[4] = 0;
          }
          return;
        case 'm':
          csi_m(currcons);
          return;
        case 'q': /* DECLL - but only 3 leds */
          /* map 0,1,2,3 to 0,1,2,4 */
          NSDebugLLog(@"term", @"ignore ESgotpars q");
#if 0
      if (par[0] < 4)
        setledstate(kbd_table + currcons,
                    (par[0] < 3) ? par[0] : 4);
#endif
          return;
        case 'r':
          if (!par[0]) {
            par[0]++;
          }
          if (!par[1]) {
            par[1] = height;
          } /* Minimum allowed region is 2 lines */
          if (par[0] < par[1] && par[1] <= height) {
            top = par[0] - 1;
            bottom = par[1];
            gotoxay(currcons, 0, 0);
          }
          return;
        case 's':
          save_cur(currcons);
          return;
        case 'u':
          restore_cur(currcons);
          return;
        case 'X':
          csi_X(currcons, par[0]);
          return;
        case '@':
          csi_at(currcons, par[0]);
          return;
        case 'b': /* REP - ECMA-48 Repeat preceding character */
          if (!par[0])
            par[0] = 1;
          {
            int _rep_i;
            for (_rep_i = 0; _rep_i < par[0]; _rep_i++) {
              [self _putChar:last_drawn_char width:last_drawn_width];
            }
          }
          return;
        case ']': /* setterm functions */
          setterm_command(currcons);
          return;
      }
      return;
    case ESpercent:
      vc_state = ESnormal;
      switch (c) {
        case '@': /* defined in ISO 2022 */
          utf = 0;
          return;
        case 'G': /* prelim official escape code */
        case '8': /* retained for compatibility */
          utf = 1;
          return;
      }
      return;
    case ESfunckey:
      vc_state = ESnormal;
      return;
    case EShash:
      vc_state = ESnormal;
      NSDebugLLog(@"term", @"ignore EShash");
#if 0
    if (c == '8') {
      /* DEC screen alignment test. kludge :-) */
      video_erase_char =
        (video_erase_char & 0xff00) | 'E';
      csi_J(currcons, 2);
      video_erase_char =
        (video_erase_char & 0xff00) | ' ';
      do_update_region(currcons, origin, screenbuf_size/2);
    }
#endif
      return;
    case ESsetG0:
      if (c == '0') {
        G0_charset = GRAF_MAP;
      } else if (c == 'B') {
        G0_charset = LAT1_MAP;
      } else if (c == 'U') {
        G0_charset = IBMPC_MAP;
      } else if (c == 'K') {
        G0_charset = USER_MAP;
      }
      if (charset == 0) {
        translate = set_translate(G0_charset, currcons);
      }
      vc_state = ESnormal;
      return;
    case ESsetG1:
      if (c == '0') {
        G1_charset = GRAF_MAP;
      } else if (c == 'B') {
        G1_charset = LAT1_MAP;
      } else if (c == 'U') {
        G1_charset = IBMPC_MAP;
      } else if (c == 'K') {
        G1_charset = USER_MAP;
      }
      if (charset == 1) {
        translate = set_translate(G1_charset, currcons);
      }
      vc_state = ESnormal;
      return;
    default:
      vc_state = ESnormal;

      if (utf && c > 0x7f) {
        if (utf_count && (c & 0xc0) == 0x80) {
          unich = (unich << 6) | (c & 0x3f);
          utf_count--;
          if (utf_count)
            return;
        } else {
          if ((c & 0xe0) == 0xc0) {
            utf_count = 1;
            unich = (c & 0x1f);
          } else if ((c & 0xf0) == 0xe0) {
            utf_count = 2;
            unich = (c & 0x0f);
          } else if ((c & 0xf8) == 0xf0) {
            utf_count = 3;
            unich = (c & 0x07);
          } else if ((c & 0xfc) == 0xf8) {
            utf_count = 4;
            unich = (c & 0x03);
          } else if ((c & 0xfe) == 0xfc) {
            utf_count = 5;
            unich = (c & 0x01);
          } else {
            utf_count = 0;
          }
          return;
        }
      } else if (!iconv_state || translate != translate_maps[0]) {
        if (toggle_meta) {
          c |= 0x80;
        }
        /* When 'display control' mode is active (set via ANSI
           mode 3, SGR 11/12, or SO), map control characters to
           their visible caret representation (^@, ^A, …, ^_) so
           they appear as printable glyphs instead of being
           silently rendered as invisible control codepoints. */
        if (disp_ctrl) {
          if (c < 32 && c != 0) {
            c += '@';  /* 0x01 → 'A', 0x02 → 'B', …, 0x1F → '_' */
          } else if (c == 0) {
            c = '@';   /* NUL → '@' (display as ^@) */
          } else if (c == 127) {
            c = '?';   /* DEL → '?' (display as ^?) */
          }
        }
        unich = translate[c];
      } else
      {
        screen_char_t ch;

        char *inp;
        size_t in_size;
        char *outp;
        size_t out_size;
        int ret;

        if (toggle_meta)
          c |= 0x80;

        /* TODO: there might be other cases where we should clear the
           buffer */
        if (input_buf_len == sizeof(input_buf)) {
          NSDebugLLog(@"term", @"Warning: iconv() input buffer overrun!");
          input_buf_len = 0;
        }
        input_buf[input_buf_len++] = c;

        ch.color = color;
        ch.attr = (intensity) | (underline << 2) | (reverse << 3) | (blink << 4);
        ch.rgb_flags = rgb_flags;
        ch._pad = 0;
        ch.fg_rgb = fg_rgb;
        ch.bg_rgb = bg_rgb;

        inp = (char *)input_buf;
        in_size = input_buf_len;

        do {
          outp = (char *)&unich;
          out_size = 4;

          ret = iconv(iconv_state, &inp, &in_size, &outp, &out_size);

          if (out_size == 0) {
            [self _putCodePoint:ntohl(unich) attributes:ch];
          }
          if (ret >= 0) {
            break;
          }
          if (errno == EILSEQ) { /* illegal input sequence. skip one byte and try again. */
            [self _putCodePoint:0xfffd attributes:ch];
            in_size--;
            inp++;
          }

          if (errno == EINVAL) { /* incomplete input sequence. wait for more input. */
            break;
          }

          /* keep going while there's more input and the error was lack
             of output space */
        } while (in_size > 0 && errno == E2BIG);

        /* adjust the buffer */
        if (in_size != input_buf_len) {
          if (in_size) {
            memmove(input_buf, inp, in_size);
          }
          input_buf_len = in_size;
        }
        return;
      }

      {
        screen_char_t ch;
        ch.color = color;
        ch.attr = (intensity) | (underline << 2) | (reverse << 3) | (blink << 4);
        ch.rgb_flags = rgb_flags;
        ch._pad = 0;
        ch.fg_rgb = fg_rgb;
        ch.bg_rgb = bg_rgb;
        [self _putCodePoint:unich attributes:ch];
      }
      return;
  }
}

- (void)_putCodePoint:(uint32_t)cp attributes:(screen_char_t)ch
{
  int char_width = TerminalCharacterWidth(cp);

  if (char_width == 0) {
    [self _combineMark:cp];
    return;
  }
  // Cells hold UTF-16 code units; characters beyond the BMP keep their
  // width but are shown as the replacement character.
  ch.ch = (cp > 0xFFFF) ? 0xFFFD : cp;
  [self _putChar:ch width:char_width];
}

- (void)_putChar:(screen_char_t)ch width:(int)char_width
{
  last_drawn_char = ch;
  last_drawn_width = char_width;

  // A wide character that does not fit into the last column is wrapped as
  // a whole, like xterm does, instead of being cut in half.
  if (decawm && (x >= width || (char_width > 1 && x + char_width > width))) {
    cr();
    lf();
  }
  if (decim) {
    [ts ts_shiftRow:y at:x delta:char_width];
  }
  [self _eraseWideCharacterOverlapping:x];
  [self _eraseWideCharacterOverlapping:MIN(x + char_width, width) - 1];
  [ts ts_putChar:ch count:1 atX:x Y:y];
  if (x < width) {
    x++;
    char_width--;
    if ((char_width + x) > width)
      char_width = width - x;
    if (char_width > 0) {
      ch.ch = MULTI_CELL_GLYPH;
      [ts ts_putChar:ch count:char_width atX:x Y:y];
      x += char_width;
    }
    [ts ts_gotoX:x Y:y];
  }
}

// Overwriting one half of a wide character must blank its other half, or
// that half would keep showing (or hiding) part of the old glyph.
- (void)_eraseWideCharacterOverlapping:(int)column
{
  screen_char_t cell;

  if (column < 0 || column >= width)
    return;
  cell = [ts ts_getCharAtX:column Y:y];
  if (cell.ch == MULTI_CELL_GLYPH && column > 0) {
    screen_char_t owner = [ts ts_getCharAtX:column - 1 Y:y];

    owner.ch = ' ';
    [ts ts_putChar:owner count:1 atX:column - 1 Y:y];
  }
  if (column + 1 < width && [ts ts_getCharAtX:column + 1 Y:y].ch == MULTI_CELL_GLYPH) {
    screen_char_t half = [ts ts_getCharAtX:column + 1 Y:y];

    half.ch = ' ';
    [ts ts_putChar:half count:1 atX:column + 1 Y:y];
  }
}

// Cells hold a single character, so a combining mark is merged into the
// character before it where Unicode has a precomposed form (e + U+0301 is
// U+00E9). Marks without one are dropped: that keeps the line aligned with
// the zero width the program expects, which matters more than the mark.
- (void)_combineMark:(uint32_t)mark
{
  int column = x - 1;
  screen_char_t base;
  uint32_t units[2];
  NSString *combined;

  if (column < 0)
    return;
  base = [ts ts_getCharAtX:column Y:y];
  if (base.ch == MULTI_CELL_GLYPH && column > 0) {
    column--;
    base = [ts ts_getCharAtX:column Y:y];
  }
  if (base.ch == 0 || base.ch == MULTI_CELL_GLYPH)
    return;

  units[0] = NSSwapHostIntToLittle(base.ch);
  units[1] = NSSwapHostIntToLittle(mark);
  combined = [[[NSString alloc] initWithBytes:units
                                       length:sizeof(units)
                                     encoding:NSUTF32LittleEndianStringEncoding] autorelease];
  combined = [combined precomposedStringWithCanonicalMapping];
  if ([combined length] != 1)
    return;

  base.ch = [combined characterAtIndex:0];
  [ts ts_putChar:base count:1 atX:column Y:y];
  last_drawn_char = base;
}

- (void)pasteString:(NSString *)s
{
  if (bracketed_paste)
    [ts ts_sendCString:"\033[200~"];
  [self sendString:s];
  if (bracketed_paste)
    [ts ts_sendCString:"\033[201~"];
}

- (void)sendString:(NSString *)s
{
  int l = [s length];
  unsigned int ucs;
  int i;

  if (iconv_input_state) {
    char *inp;
    size_t insize;
    char *outp;
    char buf[16 + 1];
    size_t outsize;

    for (i = 0; i < l; i++) {
      ucs = [s characterAtIndex:i];
      /* A surrogate pair is one character outside the BMP (an emoji, CJK
         Extension B): converted one half at a time, iconv refused both. */
      if (ucs >= 0xD800 && ucs <= 0xDBFF && i + 1 < l) {
        unichar low = [s characterAtIndex:i + 1];
        if (low >= 0xDC00 && low <= 0xDFFF) {
          ucs = 0x10000 + ((ucs - 0xD800) << 10) + (low - 0xDC00);
          i++;
        }
      }
      ucs = htonl(ucs);

      inp = (char *)&ucs;
      insize = 4;
      outsize = sizeof(buf);
      outp = buf;
      iconv(iconv_input_state, (char **)&inp, &insize, &outp, &outsize);
      if (outsize != sizeof(buf)) {
        [ts ts_sendCString:buf length:sizeof(buf) - outsize];
      } else {
        NSBeep();
      }
    }
  } else {
    unsigned char buf;
    for (i = 0; i < l; i++) {
      ucs = [s characterAtIndex:i];
      /* Only Latin-1 can be sent without iconv: a surrogate pair is one
         character that cannot, so one beep. */
      if (ucs >= 0xD800 && ucs <= 0xDBFF && i + 1 < l) {
        unichar low = [s characterAtIndex:i + 1];
        if (low >= 0xDC00 && low <= 0xDFFF) {
          i++;
        }
      }
      if (ucs < 256) {
        buf = ucs;
        [ts ts_sendCString:(const char *)&buf length:1];
      } else {
        NSBeep();
      }
    }
  }
}

- (void)handleKeyEvent:(NSEvent *)e
{
  NSString *s = [e charactersIgnoringModifiers];
  unsigned int mask = [e modifierFlags];
  unichar ch, ch2;
  const char *str;
  NSString *nstr;

  if ([s length] > 1) {
    s = [e characters];
    NSDebugLLog(@"key", @" writing '%@'\n", s);
    [self sendString:s];
    return;
  }

  ch = [s characterAtIndex:0];
  str = NULL;
  nstr = nil;
  ch2 = 0;
  BOOL appCursor = is_kbd(decckm);
  BOOL appKeypad = is_kbd(kbdapplic);
  BOOL handled = NO;
  if (appKeypad && (mask & NSNumericPadKeyMask)) {
    switch (ch) {
      case '0':
        str = "\eOp";
        handled = YES;
        break;
      case '1':
        str = "\eOq";
        handled = YES;
        break;
      case '2':
        str = "\eOr";
        handled = YES;
        break;
      case '3':
        str = "\eOs";
        handled = YES;
        break;
      case '4':
        str = "\eOt";
        handled = YES;
        break;
      case '5':
        str = "\eOu";
        handled = YES;
        break;
      case '6':
        str = "\eOv";
        handled = YES;
        break;
      case '7':
        str = "\eOw";
        handled = YES;
        break;
      case '8':
        str = "\eOx";
        handled = YES;
        break;
      case '9':
        str = "\eOy";
        handled = YES;
        break;
      case '.':
        str = "\eOn";
        handled = YES;
        break;
      case '-':
        str = "\eOm";
        handled = YES;
        break;
      case '+':
        str = "\eOk";
        handled = YES;
        break;
      case '*':
        str = "\eOj";
        handled = YES;
        break;
      case '/':
        str = "\eOo";
        handled = YES;
        break;
      case '\r':
        str = "\eOM";
        handled = YES;
        break;
      case '=':
        str = "\eOX";
        handled = YES;
        break;
    }
  }
  if (!handled) {
    switch (ch) {
    case '\e':
      if (sendDoubleEscape)
        str = "\e\e";
      else
        str = "\e";
      break;

    case NSUpArrowFunctionKey:
      // if (mask & NSShiftKeyMask)
      //   str = "\e[1;2A"; // xterm
      // else
      str = appCursor ? "\eOA" : "\e[A";
      break;
    case NSDownArrowFunctionKey:
      // if (mask & NSShiftKeyMask)
      //   str ="\e[1;2B"; // xterm
      // else
      str = appCursor ? "\eOB" : "\e[B";
      break;
    case NSLeftArrowFunctionKey:
      // if (mask & NSShiftKeyMask)
      //   str = "\e[1;2D"; // xterm
      // else
      str = appCursor ? "\eOD" : "\e[D";
      break;
    case NSRightArrowFunctionKey:
      // if (mask & NSShiftKeyMask)
      //   str="\e[1;2C"; //xterm
      // else
      str = appCursor ? "\eOC" : "\e[C";
      break;

    case NSF1FunctionKey:
      str = "\e[[A";
      break;
    case NSF2FunctionKey:
      str = "\e[[B";
      break;
    case NSF3FunctionKey:
      str = "\e[[C";
      break;
    case NSF4FunctionKey:
      str = "\e[[D";
      break;
    case NSF5FunctionKey:
      str = "\e[[E";
      break;

    case NSF6FunctionKey:
      str = "\e[17~";
      break;
    case NSF7FunctionKey:
      str = "\e[18~";
      break;
    case NSF8FunctionKey:
      str = "\e[19~";
      break;
    case NSF9FunctionKey:
      str = "\e[20~";
      break;
    case NSF10FunctionKey:
      str = "\e[21~";
      break;
    case NSF11FunctionKey:
      str = "\e[23~";
      break;
    case NSF12FunctionKey:
      str = "\e[24~";
      break;

    case NSF13FunctionKey:
      str = "\e[25~";
      break;
    case NSF14FunctionKey:
      str = "\e[26~";
      break;
    case NSF15FunctionKey:
      str = "\e[28~";
      break;
    case NSF16FunctionKey:
      str = "\e[29~";
      break;
    case NSF17FunctionKey:
      str = "\e[31~";
      break;
    case NSF18FunctionKey:
      str = "\e[32~";
      break;
    case NSF19FunctionKey:
      str = "\e[33~";
      break;
    case NSF20FunctionKey:
      str = "\e[34~";
      break;

    case NSHomeFunctionKey:
      str = appCursor ? "\eOH" : "\e[1~";
      break;
    case NSInsertFunctionKey:
      str = "\e[2~";
      break;
    case NSDeleteFunctionKey:
      str = "\e[3~";
      break;
    case NSEndFunctionKey:
      str = appCursor ? "\eOF" : "\e[4~";
      break;
    case NSPageUpFunctionKey:
      str = "\e[5~";
      break;
    case NSPageDownFunctionKey:
      str = "\e[6~";
      break;

    case 9:  // tab
      if (mask & NSShiftKeyMask)
        str = "\e[Z";
      else
        nstr = [e characters];
      break;

    case 8:
      ch2 = 0x7f;
      break;

    case 3:
      ch2 = 0x03;
      break;

    case '\r':
      if (mask & NSShiftKeyMask)
        ch2 = '\n';
      else
        nstr = [e characters];
      break;

    default:
      nstr = [e characters];
      break;
    }
  }

  /*
    Thanks to different keyboard layouts and dumb default key handling
    in GNUstep, this is a bit complex. There seem to be two main cases:

    a. GNUstep has been correctly configured. Command is really command,
    Alternate is really Alternate, and is used as meta. AltGr isn't
    anything at all. No special options necessary.

    b. GNUstep is using the default settings. Left alt is command, right
    alt (which might be AltGr) is alternate. Users seem to actually want
    left alt to be meta, and, if right alt is AltGr, right alt not to be
    meta. Thus, when command-as-meta option is active, we intercept
    command presses and treat them as meta, and we ignore alternate.
  */
  /*
     Here we're assuming that Alternate == Super.
     Command == Alt and is used for GNUstep shorcuts.
     This is a cae 'a' from the comment above. This is right thing.
  */
  if ((mask & NSAlternateKeyMask) && alternateAsMeta) {
    NSDebugLLog(@"key", @"  meta");
    [ts ts_sendCString:"\e"];
  }

  if (nstr) {
    NSDebugLLog(@"key", @"  send NSString '%@'", nstr);
    [self sendString:nstr];
  } else if (str) {
    NSDebugLLog(@"key", @"  send '%s'", str);
    [ts ts_sendCString:str];
  } else if (ch2 > 256) {
    NSDebugLLog(@"key", @"  couldn't send %04x", ch2);
    NSBeep();
  } else if (ch2 > 0) {
    unsigned char tmp = ch2;
    NSDebugLLog(@"key", @"  send %02x", ch2);
    [ts ts_sendCString:(const char *)&tmp length:1];
  }
}

- (void)setCharset:(NSString *)charsetName
{
  const char *iconv_charset = [charsetName cString];

  if (strcmp(iconv_charset, "ISO-8859-1")) {
    iconv_state = iconv_open("UCS-4", iconv_charset);
    if (iconv_state == (iconv_t)-1) {
      iconv_state = NULL;
      NSDebugLLog(@"term", @"Warning: unable to create iconv handle for conversion from '%s'!", iconv_charset);
      NSDebugLLog(@"term", @"Falling back to ISO-8859-1 (Latin1).");
    }

    iconv_input_state = iconv_open(iconv_charset, "UCS-4");
    if (iconv_input_state == (iconv_t)-1) {
      iconv_input_state = NULL;
      NSDebugLLog(@"term", @"Warning: unable to create iconv handle for conversion to '%s'!", iconv_charset);
      NSDebugLLog(@"term", @"Falling back to ISO-8859-1 (Latin1).");
    }
  } else {
    if (iconv_state) {
      iconv_close(iconv_state);
    }
    iconv_state = NULL;

    if (iconv_input_state) {
      iconv_close(iconv_input_state);
    }
    iconv_input_state = NULL;
  }
}
- (void)setDoubleEscape:(BOOL)doubleEscape
{
  sendDoubleEscape = doubleEscape;
}
- (void)setAlternateAsMeta:(BOOL)altAsMeta
{
  alternateAsMeta = altAsMeta;
}

- initWithTerminalScreen:(id<TerminalScreen>)ats width:(int)w height:(int)h
{
  if (!(self = [super init])) {
    return nil;
  }
  ts = ats;

  width = w;
  height = h;

  // color=def_color=0x07;
  color = def_color = 0xff;
  [self _reset_terminal];

  [self setCharset:[[ts preferences] characterSet]];
  sendDoubleEscape = [[ts preferences] doubleEscape];
  alternateAsMeta = [[ts preferences] alternateAsMeta];

  return self;
}

- (void)dealloc
{
  if (iconv_state) {
    iconv_close(iconv_state);
  }
  if (iconv_input_state) {
    iconv_close(iconv_input_state);
  }
  [super dealloc];
}

- (void)setTerminalScreenWidth:(int)w height:(int)h cursorY:(int)cursor_y
{
  // y+=h-height;
  y = cursor_y;

  width = w;
  height = h;
  top = 0;
  bottom = height;

  if (x >= width) {
    x = width - 1;
  }
  if (x < 0) {
    x = 0;
  }
  if (y >= height) {
    y = height - 1;
  }
  if (y < 0) {
    y = 0;
  }
}

@end
