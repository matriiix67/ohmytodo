-include Config/Local.mk

PROJECT := OhMyTodo.xcodeproj
SCHEME := OhMyTodo
IOS_SCHEME := OhMyTodoIOS
DETECTED_IOS_DESTINATION = $(shell python3 -c "import json,subprocess; data=json.loads(subprocess.check_output(['xcrun','simctl','list','devices','available','-j'])); cands=[(d.get('state')=='Booted', rt, d['udid']) for rt,devs in data.get('devices',{}).items() if 'iOS' in rt for d in devs if 'iPhone' in d.get('name','')]; cands.sort(key=lambda x:(x[0], x[1]), reverse=True); print(f'platform=iOS Simulator,id={cands[0][2]}' if cands else 'generic/platform=iOS Simulator')" 2>/dev/null || echo "generic/platform=iOS Simulator")
IOS_DESTINATION ?= $(DETECTED_IOS_DESTINATION)
DERIVED := build
DIST := dist
VERSION ?= 1.1.0
INSTALL_DIR ?= /Applications
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister

.PHONY: icon generate build test test-unsigned run install install-unsigned package mac-archive mac-validate mac-testflight ios-build ios-test ios-install ios-archive ios-testflight clean

icon:
	swift scripts/generate_icon.swift

generate: icon
	xcodegen generate

build: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -derivedDataPath $(DERIVED) -allowProvisioningUpdates build

test: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -derivedDataPath $(DERIVED) -allowProvisioningUpdates test

test-unsigned: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -derivedDataPath $(DERIVED) CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO CODE_SIGN_ENTITLEMENTS="" test

run: build
	open $(DERIVED)/Build/Products/Debug/OhMyTodo.app

install: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -derivedDataPath $(DERIVED) -allowProvisioningUpdates build
	pkill -x OhMyTodo || true
	rm -rf /Applications/OhMyTodo.app
	cp -R $(DERIVED)/Build/Products/Release/OhMyTodo.app /Applications/OhMyTodo.app
	$(LSREGISTER) -f /Applications/OhMyTodo.app
	@echo "已安装到 /Applications/OhMyTodo.app"

# No Apple Developer account needed: ad-hoc signed, no iCloud entitlements (local storage only).
install-unsigned: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -derivedDataPath $(DERIVED) DEVELOPMENT_TEAM="" CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO CODE_SIGN_ENTITLEMENTS="" ENABLE_APP_SANDBOX=NO ENABLE_HARDENED_RUNTIME=NO EXCLUDED_SOURCE_FILE_NAMES=container-migration.plist build
	pkill -x OhMyTodo || true
	mkdir -p "$(INSTALL_DIR)"
	rm -rf "$(INSTALL_DIR)/OhMyTodo.app"
	cp -R $(DERIVED)/Build/Products/Release/OhMyTodo.app "$(INSTALL_DIR)/OhMyTodo.app"
	$(LSREGISTER) -f "$(INSTALL_DIR)/OhMyTodo.app"
	@echo "已安装到 $(INSTALL_DIR)/OhMyTodo.app（无签名本地版）"

# Note: Public distribution with iCloud entitlements requires Developer ID signing and notarization.
package: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -derivedDataPath $(DERIVED) -allowProvisioningUpdates build
	mkdir -p $(DIST)
	rm -f $(DIST)/OhMyTodo-v$(VERSION)-macOS.zip
	ditto -c -k --sequesterRsrc --keepParent $(DERIVED)/Build/Products/Release/OhMyTodo.app $(DIST)/OhMyTodo-v$(VERSION)-macOS.zip
	@echo "已生成分发包: $(DIST)/OhMyTodo-v$(VERSION)-macOS.zip"
	@shasum -a 256 $(DIST)/OhMyTodo-v$(VERSION)-macOS.zip

MAC_ARCHIVE := $(DERIVED)/OhMyTodo.xcarchive

mac-archive: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -destination "generic/platform=macOS" -derivedDataPath $(DERIVED) -archivePath $(MAC_ARCHIVE) -allowProvisioningUpdates archive

mac-validate: mac-archive
	python3 scripts/validate_mac_archive.py "$(MAC_ARCHIVE)"

# Upload the verified Mac build, leaving version selection and review to App Store Connect.
mac-testflight: mac-validate
	xcodebuild -exportArchive -archivePath $(MAC_ARCHIVE) -exportOptionsPlist Config/ExportOptions-AppStore.plist -exportPath $(DIST)/macos -allowProvisioningUpdates

ios-build: generate
	xcodebuild -project $(PROJECT) -scheme $(IOS_SCHEME) -destination "$(IOS_DESTINATION)" -configuration Debug -derivedDataPath $(DERIVED) build

ios-test: generate
	xcodebuild -project $(PROJECT) -scheme $(IOS_SCHEME) -destination "$(IOS_DESTINATION)" -configuration Debug -derivedDataPath $(DERIVED) test

ios-install: generate
	@test -n "$(IOS_DEVICE_ID)" || (echo "请先在 Config/Local.mk 配置 IOS_DEVICE_ID，或执行 make ios-install IOS_DEVICE_ID=<UDID>" && exit 1)
	xcodebuild -project $(PROJECT) -scheme $(IOS_SCHEME) -destination "id=$(IOS_DEVICE_ID)" -configuration Release -derivedDataPath $(DERIVED) -allowProvisioningUpdates build
	xcrun devicectl device install app --device $(IOS_DEVICE_ID) $(DERIVED)/Build/Products/Release-iphoneos/OhMyTodo.app
	@echo "已安装 Release 版本到 iPhone ($(IOS_DEVICE_ID))"

IOS_ARCHIVE := $(DERIVED)/OhMyTodoIOS.xcarchive

ios-archive: generate
	xcodebuild -project $(PROJECT) -scheme $(IOS_SCHEME) -configuration Release -destination "generic/platform=iOS" -archivePath $(IOS_ARCHIVE) -allowProvisioningUpdates archive
	@echo "已生成归档: $(IOS_ARCHIVE)"

# Uploads the archive to App Store Connect / TestFlight. Requires the App Store Connect app record
# and an Apple Distribution certificate (Xcode creates a cloud-managed one when allowed).
# Bump CFBundleVersion in project.yml before every new upload.
ios-testflight: ios-archive
	xcodebuild -exportArchive -archivePath $(IOS_ARCHIVE) -exportOptionsPlist Config/ExportOptions-AppStore.plist -exportPath $(DIST)/ios -allowProvisioningUpdates
	@echo "已上传到 App Store Connect，处理完成后会出现在 TestFlight 中"

clean:
	rm -rf $(DERIVED) $(DIST) $(PROJECT)
