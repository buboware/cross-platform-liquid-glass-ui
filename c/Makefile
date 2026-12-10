CC ?= cc
AR ?= ar
CFLAGS ?= -O2 -g
CPPFLAGS += -Iinclude -Isrc -Igenerated
WARN = -Wall -Wextra -Wpedantic -Wno-misleading-indentation -Wno-overlength-strings
BUILD = build
SOURCES = src/prismglass.c src/prismglass_gl.c
OBJECTS = $(SOURCES:src/%.c=$(BUILD)/%.o)
UNAME_S := $(shell uname -s 2>/dev/null)
ifeq ($(UNAME_S),Darwin)
SHARED_FLAGS = -dynamiclib
SHARED_NAME = libprismglass.dylib
else
SHARED_FLAGS = -shared
SHARED_NAME = libprismglass.so
endif

.PHONY: all clean test resources demo
all: $(BUILD)/libprismglass.a $(BUILD)/$(SHARED_NAME) $(BUILD)/test_core $(BUILD)/test_edges $(BUILD)/libsg_glass_adapter.a
$(BUILD):
	mkdir -p $(BUILD)
$(BUILD)/%.o: src/%.c src/pg_internal.h include/prismglass.h include/pg_dynamics.h generated/prism_resources.h generated/prism_material_defaults.h | $(BUILD)
	$(CC) $(CPPFLAGS) $(CFLAGS) $(WARN) -std=c11 -fPIC -c $< -o $@
$(BUILD)/libprismglass.a: $(OBJECTS)
	$(AR) rcs $@ $^
$(BUILD)/$(SHARED_NAME): $(OBJECTS)
	$(CC) $(SHARED_FLAGS) -o $@ $^ -lm
$(BUILD)/test_core: tests/test_core.c $(BUILD)/libprismglass.a
	$(CC) $(CPPFLAGS) $(CFLAGS) $(WARN) -std=c11 $< $(BUILD)/libprismglass.a -lm -o $@
$(BUILD)/sg_host_adapter.o: examples/sg_host_adapter.c examples/sg_host_adapter.h include/prismglass.h | $(BUILD)
	$(CC) $(CPPFLAGS) $(CFLAGS) $(WARN) -std=c11 -fPIC -c $< -o $@
$(BUILD)/libsg_glass_adapter.a: $(BUILD)/sg_host_adapter.o
	$(AR) rcs $@ $^
$(BUILD)/libsg_glass_adapter.so: $(BUILD)/sg_host_adapter.o $(BUILD)/libprismglass.a
	$(CC) -shared -o $@ $^ -lm
$(BUILD)/test_edges: tests/test_edges.c $(BUILD)/libprismglass.a
	$(CC) $(CPPFLAGS) $(CFLAGS) $(WARN) -std=c11 $< $(BUILD)/libprismglass.a -lm -o $@
test: $(BUILD)/test_core $(BUILD)/test_edges
	$(BUILD)/test_core
	$(BUILD)/test_edges
resources:
	python3 tools/generate_resources.py
SDL_CFLAGS ?= $(shell sdl2-config --cflags)
SDL_LIBS ?= $(shell sdl2-config --libs)
demo: $(BUILD)/prism_demo
$(BUILD)/prism_demo: examples/demo_sdl.c examples/demo_font.c examples/demo_scene.c examples/assets/font_data.h $(BUILD)/libprismglass.a
	$(CC) $(CPPFLAGS) $(CFLAGS) $(WARN) -std=c11 $(SDL_CFLAGS) examples/demo_sdl.c examples/demo_font.c examples/demo_scene.c $(BUILD)/libprismglass.a $(SDL_LIBS) -lm -o $@
clean:
	rm -rf $(BUILD)
