include ../AbyssSwapFixBuild.mk
include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AbyssSwapFixPrefs
AbyssSwapFixPrefs_FILES = AbyssSwapFixPrefs.m
AbyssSwapFixPrefs_CFLAGS = -fobjc-arc -I../Shared
AbyssSwapFixPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation
AbyssSwapFixPrefs_PRIVATE_FRAMEWORKS = Preferences
AbyssSwapFixPrefs_LIBRARIES = roothide
AbyssSwapFixPrefs_INSTALL_PATH = /Library/PreferenceBundles
include $(THEOS_MAKE_PATH)/bundle.mk
