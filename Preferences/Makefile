BUNDLE_NAME = EnekoPreferences
EnekoPreferences_FILES = $(wildcard Controllers/*.m Cells/*.m)
EnekoPreferences_FRAMEWORKS = UIKit SafariServices
EnekoPreferences_PRIVATE_FRAMEWORKS = Preferences
EnekoPreferences_LIBRARIES = gcuniversal
EnekoPreferences_INSTALL_PATH = /Library/PreferenceBundles
EnekoPreferences_CFLAGS = -fobjc-arc -DTHEOS_LEAN_AND_MEAN -Wno-deprecated-declarations

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/bundle.mk

internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences$(ECHO_END)
	$(ECHO_NOTHING)cp Resources/Icon.png Resources/Icon@2x.png $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/$(ECHO_END)
