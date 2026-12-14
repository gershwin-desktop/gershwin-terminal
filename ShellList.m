/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only
 */

#import "ShellList.h"

NSArray *TerminalShellsFromList(NSString *text)
{
  NSMutableArray *shells = [NSMutableArray array];
  NSMutableSet *names = [NSMutableSet set];
  NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];

  for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
    NSString *path = [line stringByTrimmingCharactersInSet:space];

    if ([path length] == 0 || [path hasPrefix:@"#"] ||
        [path rangeOfString:@"nologin"].location != NSNotFound) {
      continue;
    }
    // The first path wins when a system lists the same shell twice
    if ([names containsObject:[path lastPathComponent]]) {
      continue;
    }
    [names addObject:[path lastPathComponent]];
    [shells addObject:path];
  }
  return shells;
}
