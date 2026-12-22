/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only
 */

#import "Testing.h"
#import <Foundation/Foundation.h>

// Runs Resources/terminal-ssh against a stand-in ssh that behaves like an old
// server: it refuses to negotiate until the options name what it offers.

static NSString *RunLauncher(NSString *dir, NSArray *args)
{
  NSTask *task = [[NSTask alloc] init];
  NSPipe *out = [NSPipe pipe];
  NSMutableDictionary *env = [NSMutableDictionary dictionaryWithDictionary:[[NSProcessInfo processInfo] environment]];
  NSData *data;

  [env setObject:[dir stringByAppendingFormat:@":%@", [env objectForKey:@"PATH"]] forKey:@"PATH"];
  [task setLaunchPath:@"/bin/sh"];
  [task setArguments:[[NSArray arrayWithObject:@"../../Resources/terminal-ssh"] arrayByAddingObjectsFromArray:args]];
  [task setEnvironment:env];
  [task setStandardOutput:out];
  [task setStandardError:out];
  [task launch];
  data = [[out fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  [task release];
  return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                              [NSString stringWithFormat:@"t_TerminalSSH-%d", getpid()]];
  NSString *fake = [dir stringByAppendingPathComponent:@"ssh"];
  NSString *script =
      @"#!/bin/sh\n"
      @"case \"$1\" in -Q) case \"$2\" in HostKeyAlgorithms) echo ssh-ed25519; echo ssh-rsa;; kex) echo curve25519-sha256;; esac; exit 0;; esac\n"
      @"all=\"$*\"\n"
      @"case \"$all\" in *HostKeyAlgorithms=+ssh-rsa*) echo \"CONNECTED $all\"; exit 0;; esac\n"
      @"printf 'Unable to negotiate with 10.0.0.2 port 22: no matching host key type found. Their offer: ssh-rsa,ssh-dss\\r\\n' >&2\n"
      @"exit 255\n";
  NSString *reply;

  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [script writeToFile:fake atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  [fm setAttributes:[NSDictionary dictionaryWithObject:[NSNumber numberWithInt:0755] forKey:NSFilePosixPermissions]
       ofItemAtPath:fake error:NULL];

  reply = RunLauncher(dir, [NSArray arrayWithObjects:@"-p", @"2222", @"bob@old.local", nil]);
  PASS([reply rangeOfString:@"allowing them for this connection"].location != NSNotFound,
       "the user is told an older algorithm is allowed");
  PASS([reply rangeOfString:@"HostKeyAlgorithms=+ssh-rsa"].location != NSNotFound,
       "the offered host key type is allowed, only the part this ssh knows");
  PASS([reply rangeOfString:@"ssh-dss"].location == NSNotFound ||
           [reply rangeOfString:@"HostKeyAlgorithms=+ssh-rsa,ssh-dss"].location == NSNotFound,
       "an algorithm this ssh does not know is left out");
  PASS([reply rangeOfString:@"PubkeyAcceptedAlgorithms=+ssh-rsa"].location != NSNotFound,
       "an RSA host key also allows an RSA login");
  PASS([reply rangeOfString:@"-p 2222 bob@old.local"].location != NSNotFound,
       "the port and the destination reach ssh");

  [fm removeItemAtPath:dir error:NULL];
  [pool release];
  return 0;
}
