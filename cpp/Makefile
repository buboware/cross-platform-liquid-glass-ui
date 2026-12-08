CXX ?= c++
CXXFLAGS ?= -O2 -g -Wall -Wextra -std=c++17
CPPFLAGS += -Iinclude -I../c/include

.PHONY: all test clean

all: build/test_cpp

build:
	mkdir -p build

build/test_cpp: tests/test_cpp.cpp include/prismglass.hpp | build
	$(MAKE) -C ../c all
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) tests/test_cpp.cpp ../c/build/libprismglass.a -lm -o $@

test: build/test_cpp
	./build/test_cpp

clean:
	rm -rf build
