/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only
 */

#import "Testing.h"
#import <Foundation/Foundation.h>

#include "../../FolderPath.m"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                              [NSString stringWithFormat:@"t_FolderPath-%d", getpid()]];
  NSString *file = [dir stringByAppendingPathComponent:@"file.txt"];

  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"x" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];

  PASS_EQUAL(TerminalDirectoryForOpenPath(dir), dir, "an existing directory is accepted");
  PASS_EQUAL(TerminalDirectoryForOpenPath([dir stringByAppendingString:@"/"]), dir,
             "a trailing slash is dropped");
  PASS(TerminalDirectoryForOpenPath(file) == nil, "a file is refused");
  PASS(TerminalDirectoryForOpenPath([dir stringByAppendingPathComponent:@"missing"]) == nil,
       "a missing path is refused");
  PASS(TerminalDirectoryForOpenPath(@"relative/dir") == nil, "a relative path is refused");
  PASS(TerminalDirectoryForOpenPath(@"") == nil, "an empty path is refused");
  PASS(TerminalDirectoryForOpenPath(nil) == nil, "a missing path argument is refused");

  [fm removeItemAtPath:dir error:NULL];
  [pool release];
  return 0;
}
