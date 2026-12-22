# __GENERATED__ makefile marker
#

include $(GNUSTEP_MAKEFILES)/common.make
-include ../GNUmakefile.super

GNUSTEP_OBJ_DIR=./obj

TEST_TOOL_NAME =  t_FlipSide t_FolderPath t_Selection t_ShellList t_SSHURL t_TerminalSSH t_WindowScale

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework

ifeq ($(gcov),yes)
ADDITIONAL_OBJCFLAGS += -ftest-coverage -fprofile-arcs
ADDITIONAL_OBJCCFLAGS += -ftest-coverage -fprofile-arcs
ADDITIONAL_LDFLAGS += -ftest-coverage -fprofile-arcs
ADDITIONAL_TOOL_LIBS+=-lgcov
endif

ADDITIONAL_OBJCFLAGS += -Wno-deprecated
ADDITIONAL_OBJCCFLAGS += -Wno-deprecated


t_FlipSide_OBJC_FILES=t_FlipSide.m
t_FolderPath_OBJC_FILES=t_FolderPath.m
t_Selection_OBJC_FILES=t_Selection.m
t_ShellList_OBJC_FILES=t_ShellList.m
t_SSHURL_OBJC_FILES=t_SSHURL.m
t_TerminalSSH_OBJC_FILES=t_TerminalSSH.m
t_WindowScale_OBJC_FILES=t_WindowScale.m

-include GNUmakefile.preamble
-include make-check.mak
include $(GNUSTEP_MAKEFILES)/test-tool.make
-include GNUmakefile.postamble

after-clean::
	rm -f core core.* *.core \
	test_*.out test_*.err \
	tests.log tests.sum oldtests.log oldtests.sum

