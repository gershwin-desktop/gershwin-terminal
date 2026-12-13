/* TMLocalize: translate the text of objects loaded from a gorm. */

#import "TMLocalize.h"

static NSString *
TMString (NSString *s)
{
  if ([s length] == 0)
    {
      return s;
    }
  return [[NSBundle mainBundle] localizedStringForKey: s value: s table: nil];
}

static void
TMLocalizeCell (NSCell *cell)
{
  if ([cell isKindOfClass: [NSButtonCell class]])
    {
      NSButtonCell *b = (NSButtonCell *)cell;
      [b setTitle: TMString ([b title])];
      if ([[b alternateTitle] length] > 0)
        {
          [b setAlternateTitle: TMString ([b alternateTitle])];
        }
    }
  else if ([cell isKindOfClass: [NSTextFieldCell class]]
           && ![cell isEditable] && [cell type] == NSTextCellType)
    {
      [cell setStringValue: TMString ([cell stringValue])];
    }
}

static void
TMLocalizeMenu (NSMenu *menu)
{
  NSEnumerator *e = [[menu itemArray] objectEnumerator];
  NSMenuItem *item;

  [menu setTitle: TMString ([menu title])];
  while ((item = [e nextObject]) != nil)
    {
      if ([item isSeparatorItem])
        {
          continue;
        }
      [item setTitle: TMString ([item title])];
      if ([item hasSubmenu])
        {
          TMLocalizeMenu ([item submenu]);
        }
    }
}

static void
TMLocalizeView (NSView *view)
{
  NSEnumerator *e;
  id sub;

  if ([[view toolTip] length] > 0)
    {
      [view setToolTip: TMString ([view toolTip])];
    }

  if ([view isKindOfClass: [NSPopUpButton class]])
    {
      NSPopUpButton *p = (NSPopUpButton *)view;
      NSInteger i;

      for (i = 0; i < [p numberOfItems]; i++)
        {
          [[p itemAtIndex: i] setTitle: TMString ([[p itemAtIndex: i] title])];
        }
      [p synchronizeTitleAndSelectedItem];
    }
  else if ([view isKindOfClass: [NSMatrix class]])
    {
      e = [[(NSMatrix *)view cells] objectEnumerator];
      while ((sub = [e nextObject]) != nil)
        {
          TMLocalizeCell (sub);
        }
    }
  else if ([view isKindOfClass: [NSControl class]])
    {
      if ([(NSControl *)view cell] != nil)
        {
          TMLocalizeCell ([(NSControl *)view cell]);
        }
    }
  else if ([view isKindOfClass: [NSBox class]])
    {
      [(NSBox *)view setTitle: TMString ([(NSBox *)view title])];
    }
  else if ([view isKindOfClass: [NSTabView class]])
    {
      e = [[(NSTabView *)view tabViewItems] objectEnumerator];
      while ((sub = [e nextObject]) != nil)
        {
          [sub setLabel: TMString ([sub label])];
          TMLocalizeView ([sub view]);
        }
    }

  if ([view isKindOfClass: [NSTableView class]])
    {
      e = [[(NSTableView *)view tableColumns] objectEnumerator];
      while ((sub = [e nextObject]) != nil)
        {
          NSCell *h = [sub headerCell];
          [h setStringValue: TMString ([h stringValue])];
        }
    }

  e = [[view subviews] objectEnumerator];
  while ((sub = [e nextObject]) != nil)
    {
      TMLocalizeView (sub);
    }
}

void
TMLocalize (id object)
{
  if (object == nil)
    {
      return;
    }
  if ([object isKindOfClass: [NSMenu class]])
    {
      TMLocalizeMenu (object);
    }
  else if ([object isKindOfClass: [NSWindow class]])
    {
      [object setTitle: TMString ([object title])];
      TMLocalizeView ([object contentView]);
    }
  else if ([object isKindOfClass: [NSView class]])
    {
      TMLocalizeView (object);
    }
}

BOOL
TMLoadNib (NSString *name, id owner)
{
  NSBundle *bundle = [NSBundle bundleForClass: [owner class]];
  NSString *path = [bundle pathForResource: name ofType: @"gorm"];
  NSMutableArray *top = [NSMutableArray array];
  NSDictionary *table;
  NSEnumerator *e;
  id object;

  if (path == nil)
    {
      path = [[NSBundle mainBundle] pathForResource: name ofType: @"gorm"];
    }
  if (path == nil)
    {
      return [NSBundle loadNibNamed: name owner: owner];
    }

  table = [NSDictionary dictionaryWithObjectsAndKeys:
                          owner, NSNibOwner,
                          top, NSNibTopLevelObjects, nil];
  NSArray *before = [NSArray arrayWithArray: [NSApp windows]];

  if (![bundle loadNibFile: path externalNameTable: table withZone: [owner zone]])
    {
      return NO;
    }

  /* The top-level objects, and every window the gorm created, in case
     the loader does not fill NSNibTopLevelObjects. */
  e = [top objectEnumerator];
  while ((object = [e nextObject]) != nil)
    {
      TMLocalize (object);
    }
  e = [[NSApp windows] objectEnumerator];
  while ((object = [e nextObject]) != nil)
    {
      if (![before containsObject: object] && ![top containsObject: object])
        {
          TMLocalize (object);
        }
    }
  return YES;
}
