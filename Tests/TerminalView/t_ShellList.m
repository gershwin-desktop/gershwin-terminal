/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only
 */

#import "Testing.h"
#import <Foundation/Foundation.h>

#include "../../ShellList.m"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSArray *expected = @[ @"/bin/sh", @"/bin/bash", @"/usr/bin/zsh" ];

  PASS_EQUAL(TerminalShellsFromList(@"# /etc/shells: valid login shells\n"
                                    @"/bin/sh\n"
                                    @"\n"
                                    @"/bin/bash\n"
                                    @"  # indented comment\n"
                                    @"/usr/sbin/nologin\n"
                                    @"/usr/bin/sh\n"
                                    @"/usr/bin/zsh\n"),
             expected, "comments, blank lines, nologin and duplicates are left out");
  PASS_EQUAL(TerminalShellsFromList(@"/bin/sh\n/bin/bash\n/usr/bin/zsh"), expected,
             "the last line keeps its last character without a final newline");
  PASS_EQUAL(TerminalShellsFromList(@"/bin/sh\r\n /bin/bash \r\n/usr/bin/zsh\r\n"), expected,
             "spaces and carriage returns around a path are dropped");
  PASS_EQUAL(TerminalShellsFromList(@""), @[], "an empty file lists no shell");
  PASS_EQUAL(TerminalShellsFromList(nil), @[], "a missing file lists no shell");

  [pool release];
  return 0;
}
