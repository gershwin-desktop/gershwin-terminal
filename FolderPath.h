/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only
 */

#import <Foundation/Foundation.h>

// The path to start a shell in when asked to open path, or nil when path is
// not an absolute path of an existing directory. A file or a missing path
// gives nil so that the open request can report failure to its caller.
NSString *TerminalDirectoryForOpenPath(NSString *path);
