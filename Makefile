.PHONY: build release run stop clean test dmg appcast publish version

build:
	./scripts/bundle.sh debug

release:
	./scripts/bundle.sh release

run: build stop
	open build/Mochi.app

test:
	swift test

dmg:
	./scripts/make_dmg.sh

# make appcast NOTES=notes.md   (the update feed for the DMG above)
appcast:
	./scripts/make_appcast.sh $(NOTES)

# make publish NOTES=notes.md   (GitHub release with the DMG and appcast)
publish:
	./scripts/publish_release.sh $(NOTES)

# make version V=0.2.0
version:
	./scripts/set_version.sh $(V)

stop:
	-pkill -x Mochi

clean:
	rm -rf .build build
