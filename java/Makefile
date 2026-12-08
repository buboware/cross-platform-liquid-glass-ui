JAVAC ?= javac
JAVA ?= java
BUILD = build

UNAME_S := $(shell uname -s 2>/dev/null)
ifeq ($(UNAME_S),Darwin)
LIB_EXT = dylib
else
LIB_EXT = so
endif

.PHONY: all test clean

all: $(BUILD)/classes

$(BUILD)/classes: src/dev/prismglass/PrismNative.java src/dev/prismglass/PrismScene.java test/PrismTest.java
	mkdir -p $(BUILD)/classes
	$(JAVAC) -d $(BUILD)/classes src/dev/prismglass/PrismNative.java src/dev/prismglass/PrismScene.java test/PrismTest.java

test: all
	$(MAKE) -C ../c all
	$(JAVA) -ea --enable-native-access=ALL-UNNAMED -Dprismglass.lib=../c/build/libprismglass.$(LIB_EXT) -cp $(BUILD)/classes PrismTest

clean:
	rm -rf $(BUILD)
