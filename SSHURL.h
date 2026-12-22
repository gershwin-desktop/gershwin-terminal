/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only
 */

#import <Foundation/Foundation.h>

// The user name written in an ssh:// URL, or nil.
NSString *TerminalSSHUserOfURL(NSURL *url);

// The text to type into a shell to connect to the server an ssh:// URL names,
// for example "exec ssh -p 2222 user@host". username overrides the one in the
// URL; without any, ssh uses the account's own name. nil when the URL is not
// an ssh URL or its host or user name has characters a shell could read as
// more than a name, because the text is typed into a terminal. A password in
// the URL is ignored: ssh asks for it itself, in the terminal. launcher is
// the program to run instead of plain ssh (an absolute path, which must not
// contain a quote), or nil for ssh.
NSString *TerminalSSHCommandForURL(NSURL *url, NSString *username, NSString *launcher);
