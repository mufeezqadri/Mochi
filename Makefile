.PHONY: build release run stop clean test dmg version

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

# make version V=0.2.0
version:
	./scripts/set_version.sh $(V)

stop:
	-pkill -x Notch

clean:
	rm -rf .build build
