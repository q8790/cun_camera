#!/bin/bash
# build_ipa.sh - macOS 一键打包巨魔(TrollStore)可安装的免签名 IPA
# 用法：macOS + 已安装 Flutter 与 Xcode，在仓库根目录执行 bash build_ipa.sh
set -e

cd "$(dirname "$0")"

echo "[1/6] 生成 iOS 脚手架（不覆盖已有代码）..."
if [ ! -d ios ]; then
  flutter create scaffold_tmp --platforms=ios --org com.cununion --project-name cun_camera
  cp -R scaffold_tmp/ios ./ios
  rm -rf scaffold_tmp
  bash ios_patch.sh
fi

echo "[2/6] 安装依赖..."
flutter pub get

echo "[3/6] 安装 CocoaPods..."
cd ios && pod install && cd ..

echo "[4/6] 编译 Release（AOT、arm64、免签名）..."
flutter build ios --release --no-codesign

echo "[5/6] 组装 IPA..."
cd build/ios/Release-iphoneos
rm -rf Payload CUNCamera.ipa
mkdir Payload
cp -R Runner.app Payload/
zip -qry CUNCamera.ipa Payload
cp CUNCamera.ipa "$(dirname "$0")/CUNCamera.ipa"
cd "$(dirname "$0")"

echo "[6/6] 完成！产物: $(pwd)/CUNCamera.ipa"
echo "把 CUNCamera.ipa 传到 iPhone，用 TrollStore 安装即可。"
