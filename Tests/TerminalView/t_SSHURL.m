/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only
 */

#import "Testing.h"
#import <Foundation/Foundation.h>

#include "../../SSHURL.m"

static NSURL *U(NSString *text)
{
  return [NSURL URLWithString:text];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  PASS_EQUAL(TerminalSSHCommandForURL(U(@"ssh://mini.local"), nil, nil), @"exec ssh mini.local",
             "a plain host");
  PASS_EQUAL(TerminalSSHCommandForURL(U(@"ssh://mini.local:2222"), nil, nil),
             @"exec ssh -p 2222 mini.local", "a port other than 22");
  PASS_EQUAL(TerminalSSHCommandForURL(U(@"ssh://mini.local:22"), nil, nil), @"exec ssh mini.local",
             "the default port is left out");
  PASS_EQUAL(TerminalSSHCommandForURL(U(@"ssh://bob@mini.local"), nil, nil),
             @"exec ssh bob@mini.local", "the user of the URL");
  PASS_EQUAL(TerminalSSHCommandForURL(U(@"ssh://bob@mini.local"), @"alice", nil),
             @"exec ssh alice@mini.local", "a typed user name wins");
  PASS_EQUAL(TerminalSSHCommandForURL(U(@"ssh://bob:secret@mini.local"), nil, nil),
             @"exec ssh bob@mini.local", "a password in the URL is never typed");
  PASS_EQUAL(TerminalSSHCommandForURL(U(@"ssh://[2a02:908::1]:2200"), nil, nil),
             @"exec ssh -p 2200 2a02:908::1", "an IPv6 address");
  PASS_EQUAL(TerminalSSHUserOfURL(U(@"ssh://bob@h")), @"bob", "user of a URL");
  PASS(TerminalSSHUserOfURL(U(@"ssh://h")) == nil, "no user in the URL");

  PASS(TerminalSSHCommandForURL(U(@"sftp://mini.local"), nil, nil) == nil, "another scheme");
  PASS(TerminalSSHCommandForURL(U(@"ssh://"), nil, nil) == nil, "no host");
  PASS(TerminalSSHCommandForURL(U(@"ssh://a;rm%20-rf%20x"), nil, nil) == nil,
       "a host with shell characters");
  PASS(TerminalSSHCommandForURL(U(@"ssh://mini.local"), @"a b; ls", nil) == nil,
       "a user name with shell characters");
  PASS(TerminalSSHCommandForURL(U(@"ssh://mini.local"), @"-oProxyCommand", nil) == nil,
       "a user name that is an option");
  PASS(TerminalSSHCommandForURL(nil, nil, nil) == nil, "no URL");

  PASS_EQUAL(TerminalSSHCommandForURL(U(@"ssh://bob@mini.local:2222"), nil, @"/Apps/Terminal.app/Resources/terminal-ssh"),
             @"exec '/Apps/Terminal.app/Resources/terminal-ssh' -p 2222 bob@mini.local",
             "run through the launcher");
  PASS(TerminalSSHCommandForURL(U(@"ssh://mini.local"), nil, @"relative/terminal-ssh") == nil,
       "a launcher must be an absolute path");
  PASS(TerminalSSHCommandForURL(U(@"ssh://mini.local"), nil, @"/a'b/terminal-ssh") == nil,
       "a launcher path with a quote is refused");

  [pool release];
  return 0;
}
