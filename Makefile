include AbyssSwapFixBuild.mk
include $(THEOS)/makefiles/common.mk

TOOL_NAME = AbyssSwapFixDaemon
AbyssSwapFixDaemon_FILES = Kernel/AbyssSwapFixKernel.m Daemon/AbyssSwapFixDaemon.m
AbyssSwapFixDaemon_CFLAGS = -fobjc-arc -I./Kernel -I./Shared
AbyssSwapFixDaemon_FRAMEWORKS = Foundation CoreFoundation
AbyssSwapFixDaemon_LIBRARIES = roothide
AbyssSwapFixDaemon_INSTALL_PATH = /usr/libexec
AbyssSwapFixDaemon_CODESIGN_FLAGS = -Sentitlements.plist
include $(THEOS_MAKE_PATH)/tool.mk

SUBPROJECTS += Prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
