.PHONY: all test c-lib c-test c-demo cpp-test java-test ts-test c-resources web-sample swift-test clean

all: c-lib

c-lib:
	$(MAKE) -C c all

c-test:
	$(MAKE) -C c test

c-demo:
	$(MAKE) -C c demo
	cd c && ./build/prism_demo

cpp-test:
	$(MAKE) -C cpp test

java-test:
	$(MAKE) -C java test

ts-test:
	cd ts && node --test test/dynamics.test.ts

c-resources:
	python3 c/tools/generate_resources.py

web-sample:
	python3 web/compose.py -o web/out.html buttons selection fields
	@echo "Built web/out.html"

swift-test:
	cd swift && swift test

test: c-test cpp-test java-test ts-test web-sample
	@echo "All C, C++, Java, TypeScript, and Web checks passed."

clean:
	$(MAKE) -C c clean
	$(MAKE) -C cpp clean
	$(MAKE) -C java clean
	rm -f web/out.html
