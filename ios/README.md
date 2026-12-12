# 云笺 iOS 预览版

面向 iOS 16 及以上的 iPhone。支持中国大陆手机号登录、手动安全验证、扫码登录、已有会话、历史分页和文字收发。图片与表情暂以文字占位。

- 前台约每 6 秒刷新，打开会话后会清除对应未读。没有后台推送。
- 登录会话保存在本机钥匙串，退出登录时删除。消息只在内存中展示。发送未确认时先刷新核对。
- 账号仅在手机上登录。扫码需要另一台运行米游社的设备。

## Windows 安装

在 GitHub Actions 的 **iOS preview** 成功构建中下载 `yunjian-ios-unsigned`，解压得到 `Yunjian.ipa`。该包需要自行签名，无法直接点击安装。

按 [AltStore Classic Windows 指引](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) 配置 AltServer，再从 iPhone 的 AltStore → My Apps → + 选择 IPA。免费账号需要在 7 天内刷新签名。不要将 Apple 账号、签名证书或米游社登录信息提交到仓库。

## macOS 构建

安装 Xcode、XcodeGen，在本目录运行以下命令。

```sh
swift test
bash build.sh
bash smoke.sh
```

构建读取仓库根目录的公开协议参数和安卓图标。产物在 `build/Yunjian.ipa`。模拟器检查仅启动登录页，不请求短信、不登录、不发送消息。
