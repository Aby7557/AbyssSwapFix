# 仅 RootHide；两个目标共享SDK，不能用rootless包冒充。
DEBUG ?= 0
FINALPACKAGE ?= 1
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME ?= roothide
ifneq ($(THEOS_PACKAGE_SCHEME),roothide)
$(error AbyssSwapFix only supports roothide)
endif
TARGET = iphone:clang:16.5:16.0
