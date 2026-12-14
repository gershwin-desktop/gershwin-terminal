/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only
 */

#import <Foundation/Foundation.h>

// The shells listed in the text of /etc/shells, in their order, without
// comments, blank lines, nologin and a second path to a shell already
// listed (/bin/sh and /usr/bin/sh).
NSArray *TerminalShellsFromList(NSString *text);
