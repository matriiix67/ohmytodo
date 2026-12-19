#!/usr/bin/env python3
"""Check the signed Mac archive before uploading it to App Store Connect."""
import plistlib
import re
import subprocess
import sys
from pathlib import Path


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def read_strings(path):
    return plistlib.loads(subprocess.check_output(["plutil", "-convert", "xml1", "-o", "-", path]))


def check_languages(resources):
    zh = read_strings(resources / "zh-Hans.lproj/Localizable.strings")
    en = read_strings(resources / "en.lproj/Localizable.strings")
    require(zh and zh.keys() == en.keys(), "中英文语言资源的键不一致")
    for key, value in en.items():
        require(value and not re.search(r"[\u4e00-\u9fff]", value), f"英文翻译缺失 {key}")
        require(re.findall(r"%lld|%@", value) == re.findall(r"%lld|%@", zh[key]),
                f"格式参数不一致 {key}")
    for language in ["zh-Hans", "en"]:
        info = read_strings(resources / f"{language}.lproj/InfoPlist.strings")
        require(info.get("NSDocumentsFolderUsageDescription"), f"缺少权限说明 {language}")
    print(f"中英文语言包检查通过，共 {len(en)} 条文案")


def main(archive):
    app = archive / "Products/Applications/OhMyTodo.app"
    contents = app / "Contents"
    resources = contents / "Resources"
    subprocess.run(["codesign", "--verify", "--strict", "--deep", app], check=True)
    signed = plistlib.loads(subprocess.check_output(
        ["codesign", "-d", "--entitlements", "-", "--xml", app]
    ))
    require(signed.get("com.apple.security.app-sandbox") is True, "未启用 App Sandbox")
    require(not signed.get("com.apple.security.get-task-allow"), "归档允许调试")
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    require(info["CFBundleIdentifier"] == "com.ohmytodo.app", "套装 ID 与已发布版本不匹配")
    require(info.get("LSApplicationCategoryType") == "public.app-category.productivity", "请核对 Mac 类别")
    require(info.get("ITSAppUsesNonExemptEncryption") is False, "请核对出口合规声明")
    require((resources / "AppIcon.icns").is_file(), "归档缺少 Mac 图标")
    require((contents / "embedded.provisionprofile").is_file(), "归档缺少描述文件")
    check_languages(resources)
    require("CloudDocuments" in signed.get("com.apple.developer.icloud-services", []), "缺少 iCloud 文稿权限")
    for service in ("icloud", "ubiquity"):
        key = f"com.apple.developer.{service}-container-identifiers"
        require(signed.get(key) == ["iCloud.com.ohmytodo.app"], f"共享容器不匹配 {key}")
    migration = plistlib.loads((resources / "container-migration.plist").read_bytes())
    require(migration == {"Move": ["${ApplicationSupport}/OhMyTodo"]}, "请核对旧版本地数据迁移范围")
    privacy = plistlib.loads((resources / "PrivacyInfo.xcprivacy").read_bytes())
    require(privacy["NSPrivacyTracking"] is False and not privacy["NSPrivacyCollectedDataTypes"],
            "请核对隐私清单与商店隐私标签")
    binary = contents / "MacOS" / info["CFBundleExecutable"]
    archs = subprocess.check_output(["lipo", "-archs", binary], text=True).split()
    require({"arm64", "x86_64"}.issubset(archs), "归档未同时包含 Apple Silicon 和 Intel 版本")
    print(f"Mac 本地归档检查通过 {info['CFBundleShortVersionString']} ({info['CFBundleVersion']})")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
