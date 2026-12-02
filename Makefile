PROJECT := OhMyTodo.xcodeproj
SCHEME := OhMyTodo
IOS_SCHEME := OhMyTodoIOS
IOS_DESTINATION ?= platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0
DERIVED := build
DIST := dist
VERSION ?= 1.0.0

.PHONY: icon generate build test run install package ios-build ios-test clean

icon:
	swift scripts/generate_icon.swift

generate: icon
	xcodegen generate

build: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -derivedDataPath $(DERIVED) -allowProvisioningUpdates build

test: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -derivedDataPath $(DERIVED) -allowProvisioningUpdates test

run: build
	open $(DERIVED)/Build/Products/Debug/OhMyTodo.app

install: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -derivedDataPath $(DERIVED) -allowProvisioningUpdates build
	pkill -x OhMyTodo || true
	rm -rf /Applications/OhMyTodo.app
	cp -R $(DERIVED)/Build/Products/Release/OhMyTodo.app /Applications/OhMyTodo.app
	/System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister -f /Applications/OhMyTodo.app
	@echo "已安装到 /Applications/OhMyTodo.app"

package: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -derivedDataPath $(DERIVED) -allowProvisioningUpdates build
	mkdir -p $(DIST)
	rm -f $(DIST)/OhMyTodo-v$(VERSION)-macOS.zip
	ditto -c -k --sequesterRsrc --keepParent $(DERIVED)/Build/Products/Release/OhMyTodo.app $(DIST)/OhMyTodo-v$(VERSION)-macOS.zip
	@echo "已生成分发包: $(DIST)/OhMyTodo-v$(VERSION)-macOS.zip"
	@shasum -a 256 $(DIST)/OhMyTodo-v$(VERSION)-macOS.zip

ios-build: generate
	xcodebuild -project $(PROJECT) -scheme $(IOS_SCHEME) -destination "$(IOS_DESTINATION)" -configuration Debug -derivedDataPath $(DERIVED) build

ios-test: generate
	xcodebuild -project $(PROJECT) -scheme $(IOS_SCHEME) -destination "$(IOS_DESTINATION)" -configuration Debug -derivedDataPath $(DERIVED) test

clean:
	rm -rf $(DERIVED) $(DIST) $(PROJECT)
