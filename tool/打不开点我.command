#!/bin/zsh
set -eu
app=/Applications/RengarMusic.app
source_app="${0:A:h}/RengarMusic.app"

if [[ ! -d "$app" || -L "$app" ]]; then
  echo '请先将 RengarMusic.app 拖到 Applications，再双击此脚本。'
  exit 1
fi

signature() {
  /usr/bin/codesign -dv --verbose=4 "$1" 2>&1 | /usr/bin/grep '^CDHash='
}

if ! expected=$(signature "$source_app") || [[ "$(signature "$app")" != "$expected" ]] ||
   ! /usr/bin/codesign --verify --deep --strict "$app"; then
  echo '已安装的应用与安装包不一致或签名无效，请重新拖入 Applications 并替换旧版。'
  exit 1
fi

if /usr/bin/xattr -p com.apple.quarantine "$app" >/dev/null 2>&1; then
  echo '正在移除已安装的 RengarMusic 的下载隔离标记…'
  /usr/bin/xattr -d com.apple.quarantine "$app" || {
    echo '无法移除标记，请在系统设置的「隐私与安全性」中选择「仍要打开」。'
    exit 1
  }
fi
/usr/bin/open "$app"
