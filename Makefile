.PHONY: build release run stop clean test dmg

build:
	./scripts/bundle.sh debug

release:
	./scripts/bundle.sh release

run: build stop
	open build/Notch.app

test:
	swift test

dmg:
	./scripts/make_dmg.sh

stop:
	-pkill -x Notch

clean:
	rm -rf .build build
