#!/bin/bash
# ios_patch.sh - 对 flutter create 生成的 iOS 脚手架打补丁：
# 部署目标 16.0 / 相册相机权限 / 仅竖屏 / 显示名称
# 用法：先 flutter create 脚手架并拷贝 ios 目录，再在仓库根目录执行 bash ios_patch.sh
set -e

cd "$(dirname "$0")"
cd ios

echo "[1/4] 设置最低部署版本 iOS 16.0 ..."
sed -i '' 's/IPHONEOS_DEPLOYMENT_TARGET = [0-9]*\.[0-9]*/IPHONEOS_DEPLOYMENT_TARGET = 16.0/g' Runner.xcodeproj/project.pbxproj

echo "[2/4] 设置 Podfile platform 与 pod 部署目标 ..."
sed -i '' "s/^# platform :ios, '12.0'/platform :ios, '16.0'/" Podfile || true
sed -i '' "s/^# platform :ios, '11.0'/platform :ios, '16.0'/" Podfile || true
perl -0pi -e "s/post_install do \|installer\|\n/post_install do |installer|\n  installer.pods_project.targets.each do |t|\n    t.build_configurations.each do |config|\n      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '16.0'\n    end\n  end\n/" Podfile

echo "[3/4] 写入权限与显示名称 ..."
PLIST=Runner/Info.plist
plutil -replace CFBundleDisplayName -string "CUN视觉联盟相机" "$PLIST"
plutil -replace CFBundleName -string "cun_camera" "$PLIST"
plutil -insert NSCameraUsageDescription -string "CUN视觉联盟相机需要使用相机进行拍摄与实时滤镜预览" "$PLIST"
plutil -insert NSPhotoLibraryAddUsageDescription -string "用于将拍摄并处理后的照片保存到您的相册" "$PLIST"

echo "[4/4] 锁定仅竖屏 ..."
plutil -remove UISupportedInterfaceOrientations "$PLIST" || true
plutil -insert UISupportedInterfaceOrientations -xml '<array><string>UIInterfaceOrientationPortrait</string></array>' "$PLIST"

echo "iOS 配置补丁完成。"
