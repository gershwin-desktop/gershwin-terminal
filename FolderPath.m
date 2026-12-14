/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only
 */

#import "FolderPath.h"

NSString *TerminalDirectoryForOpenPath(NSString *path)
{
  BOOL isDirectory = NO;

  // A relative path would resolve against the launch directory of Terminal,
  // not against the one of the caller, so it cannot be honored.
  if ([path length] == 0 || ![path isAbsolutePath]) {
    return nil;
  }
  if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDirectory] ||
      !isDirectory) {
    return nil;
  }
  return [path stringByStandardizingPath];
}
