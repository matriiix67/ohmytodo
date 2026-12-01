PROJECT := OhMyTodo.xcodeproj
SCHEME := OhMyTodo
DERIVED := build
DIST := dist
VERSION ?= 1.0.0

.PHONY: icon generate build test run install package clean

icon:
	swift scripts/generate_icon.swift

generate: icon
	xcodegen generate

build: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -derivedDataPath $(DERIVED) CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO build

test: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -derivedDataPath $(DERIVED) CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO test

run: build
	open $(DERIVED)/Build/Products/Debug/OhMyTodo.app

install: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -derivedDataPath $(DERIVED) CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO build
	pkill -x OhMyTodo || true
	rm -rf /Applications/OhMyTodo.app
	cp -R $(DERIVED)/Build/Products/Release/OhMyTodo.app /Applications/OhMyTodo.app
	/System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister -f /Applications/OhMyTodo.app
	@echo "已安装到 /Applications/OhMyTodo.app"

package: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -derivedDataPath $(DERIVED) CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO build
	mkdir -p $(DIST)
	rm -f $(DIST)/OhMyTodo-v$(VERSION)-macOS.zip
	ditto -c -k --sequesterRsrc --keepParent $(DERIVED)/Build/Products/Release/OhMyTodo.app $(DIST)/OhMyTodo-v$(VERSION)-macOS.zip
	@echo "已生成分发包: $(DIST)/OhMyTodo-v$(VERSION)-macOS.zip"
	@shasum -a 256 $(DIST)/OhMyTodo-v$(VERSION)-macOS.zip

clean:
	rm -rf $(DERIVED) $(DIST) $(PROJECT)
