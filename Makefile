.PHONY: build release run stop clean

build:
	./scripts/bundle.sh debug

release:
	./scripts/bundle.sh release

run: build stop
	open build/Notch.app

stop:
	-pkill -x Notch

clean:
	rm -rf .build build
