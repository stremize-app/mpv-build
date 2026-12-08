# LGPL libmpv + FFmpeg for Apple (ios / tvos / macos / macos-intel)
#
#   make                  show targets
#   make from-scratch     fetch + FORCE rebuild all platforms + package + verify
#   make all              fetch + incremental build (stamps skip done steps)
#
# Override examples:
#   make from-scratch DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
#   make ios FORCE=1
#   make all MPV_SRC=/path/to/mpv FFMPEG_SRC=/path/to/ffmpeg JOBS=8

SHELL := /bin/bash
.DEFAULT_GOAL := help
# Platform builds share src/; never run ios/tvos/macos in parallel.
.NOTPARALLEL:

export PATH := $(HOME)/.cargo/bin:/opt/homebrew/bin:$(PATH)

# Set if Xcode is not the default toolchain, e.g.:
#   make all DEVELOPER_DIR=/path/to/Xcode.app/Contents/Developer
ifdef DEVELOPER_DIR
export DEVELOPER_DIR
endif

# Forwarded into env.sh / build scripts.
ifdef MPV_SRC
export MPV_SRC
endif
ifdef FFMPEG_SRC
export FFMPEG_SRC
endif
ifdef JOBS
export JOBS
endif

# 1 = clear $PREFIX/.stamp-* and rebuild 01→14 for that platform.
FORCE ?= 0
export FORCE

# Do not set SKIP_LIBDOVI=1 for a full rebuild (needs cargo + cargo-c).
ifdef SKIP_LIBDOVI
export SKIP_LIBDOVI
endif

SCRIPTS := scripts

.PHONY: help all from-scratch fetch platforms \
	ios tvos macos macos-intel \
	package verify verify-macos \
	clean distclean

help:
	@echo "mpv-build — LGPL libmpv + FFmpeg (Apple)"
	@echo
	@echo "Build from scratch:"
	@echo "  make from-scratch     fetch sources, FORCE rebuild ios/tvos/macos/macos-intel,"
	@echo "                        then package XCFrameworks and verify"
	@echo
	@echo "Incremental (stamps skip completed steps):"
	@echo "  make all              fetch + build all platforms + package + verify"
	@echo "  make fetch            clone/update pinned deps into src/"
	@echo "  make ios              build 01→14 for iphoneos arm64"
	@echo "  make tvos             build 01→14 for appletvos arm64"
	@echo "  make macos            build 01→14 for macosx arm64"
	@echo "  make macos-intel      build 01→14 for macosx x86_64"
	@echo "  make platforms        build all four platforms"
	@echo "  make package          dist/xcframeworks from ios+tvos+macos slices"
	@echo "  make verify           verify ios, tvos, macos"
	@echo
	@echo "Clean:"
	@echo "  make clean            remove dist/ and build/"
	@echo "  make distclean        also remove src/"
	@echo
	@echo "Variables: FORCE=1  JOBS=N  DEVELOPER_DIR=...  MPV_SRC=...  FFMPEG_SRC=..."
	@echo "Example:    make ios FORCE=1"
	@echo "            make from-scratch DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer"

# Full pipeline, reuse stamps. Sequential so `make -j` cannot race src/.
all:
	$(MAKE) fetch
	$(MAKE) platforms
	$(MAKE) package
	$(MAKE) verify

# Build from scratch: clear stamps and run every step 01→14, including libdovi.
from-scratch:
	$(MAKE) FORCE=1 all

fetch:
	$(SCRIPTS)/fetch-sources.sh

platforms:
	$(MAKE) ios
	$(MAKE) tvos
	$(MAKE) macos
	$(MAKE) macos-intel

ios:
	FORCE=$(FORCE) $(SCRIPTS)/build-all.sh ios

tvos:
	FORCE=$(FORCE) $(SCRIPTS)/build-all.sh tvos

macos:
	FORCE=$(FORCE) $(SCRIPTS)/build-all.sh macos

macos-intel:
	FORCE=$(FORCE) $(SCRIPTS)/build-all.sh macos-intel

package:
	$(SCRIPTS)/15-package-xcframework.sh

verify:
	$(SCRIPTS)/verify-all.sh

verify-macos:
	$(SCRIPTS)/verify.sh macos

clean:
	rm -rf dist build

distclean: clean
	rm -rf src
