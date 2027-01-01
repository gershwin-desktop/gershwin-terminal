/* TMLocalize: translate the text of objects loaded from a gorm.
 *
 * The gorms exist only in English.lproj; after one is loaded, its menus,
 * windows and controls are passed to TMLocalize, which replaces each
 * title, label and tooltip by its entry in Localizable.strings. Text that
 * has no entry is left as it is.
 */

#import <AppKit/AppKit.h>

void TMLocalize (id object);

/* Load the gorm NAME for OWNER, as +[NSBundle loadNibNamed:owner:] does,
   then pass its top-level objects to TMLocalize. */
BOOL TMLoadNib (NSString *name, id owner);
