/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only
 */

#import "SSHURL.h"

static BOOL IsPlainName(NSString *name, NSString *allowed)
{
  NSCharacterSet *letters = [NSCharacterSet characterSetWithCharactersInString:
    [@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789" stringByAppendingString:allowed]];

  return [name length] > 0 && [name rangeOfCharacterFromSet:[letters invertedSet]].location == NSNotFound;
}

NSString *TerminalSSHUserOfURL(NSURL *url)
{
  NSString *user = [url user];

  return [user length] > 0 ? user : nil;
}

NSString *TerminalSSHCommandForURL(NSURL *url, NSString *username, NSString *launcher)
{
  NSString *host = [url host];
  NSString *user = [username length] > 0 ? username : TerminalSSHUserOfURL(url);
  NSMutableString *command;

  if (![[[url scheme] lowercaseString] isEqualToString:@"ssh"]) {
    return nil;
  }
  // An IPv6 address comes with brackets or a zone, a name with dots and dashes.
  if ([host hasPrefix:@"["] && [host hasSuffix:@"]"]) {
    host = [host substringWithRange:NSMakeRange(1, [host length] - 2)];
  }
  // A name starting with a dash would be read as an option
  if (!IsPlainName(host, @".-:_%") || [host hasPrefix:@"-"]) {
    return nil;
  }
  if (user != nil && (!IsPlainName(user, @".-_") || [user hasPrefix:@"-"])) {
    return nil;
  }

  if (launcher != nil) {
    if (![launcher isAbsolutePath] ||
        [launcher rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"'\n"]].location !=
            NSNotFound) {
      return nil;
    }
    command = [NSMutableString stringWithFormat:@"exec '%@'", launcher];
  } else {
    command = [NSMutableString stringWithString:@"exec ssh"];
  }
  if ([[url port] intValue] > 0 && [[url port] intValue] != 22) {
    [command appendFormat:@" -p %d", [[url port] intValue]];
  }
  [command appendFormat:@" %@%@", user ? [user stringByAppendingString:@"@"] : @"", host];
  return command;
}
