include KS999Build.mk
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = KS999
KS999_FILES = $(wildcard Hooks/*.xm Sources/*.m)
KS999_CFLAGS = -fobjc-arc -I./Headers -I./Sources -DKS999_PACKAGE_VERSION=$(THEOS_PACKAGE_BASE_VERSION)
KS999_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore Photos AVFoundation ImageIO UniformTypeIdentifiers CoreMedia
KS999_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
