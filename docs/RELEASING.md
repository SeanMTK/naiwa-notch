# 发布奶蛙

1. 在 `App/Info.plist` 中更新 `CFBundleShortVersionString`，例如从 0.2.1 改到 0.2.2。同时把整数 `CFBundleVersion` 从 3 加到 4。Windows 版本从同一个文件读取。
2. 可选，在 `docs/releases/v0.2.2.md` 中写中英文说明。省略时由 GitHub 生成。把改动合并到 main。
3. 确认 main 指向待发布提交。可在 Actions → Build and test → Run workflow 先试构建。发布时执行下面两行，版本与第一步一致。

```bash
git tag v0.2.2
git push origin v0.2.2
```

在 Actions → Release Naifrog 检查 validate、build、release 和 pages。工作流校验版本、编译两端、测试、签名、发布 Release，最后部署 Pages。README 的 latest 链接会跟随最新正式版。部署成功后核对下载文件与 SHA256SUMS，确认 [Mac 更新源](https://xuyanggao81-gif.github.io/naiwa-notch/appcast.xml) 和 [Windows 更新源](https://xuyanggao81-gif.github.io/naiwa-notch/windows.json) 已刷新。在保留上一版的测试机上检查更新并验证升级后的待办。

如果已发布 Release 但 Pages 失败，只重跑失败的部署任务。若发布前的代码需要修改，保留原标签，增加版本和构建号，提交修复后使用新标签。GitHub Pages 使用 Actions 部署，github-pages 环境允许 v*.*.* 标签。更新签名私钥存放在仓库 Secret `SPARKLE_PRIVATE_KEY` 和发布机钥匙串账户 `naiwa-notch-release`。只在受信任的发布提交上签名。勿把私钥提交到仓库或发到聊天中。换机前离线加密备份密钥，勿直接替换已发布的公钥。

## 本地构建

Mac 运行 `bash Scripts/mac-package.sh`。首次构建下载并校验固定版本 Sparkle。Windows 美术素材在 Mac 执行 `bash Scripts/windows-art.sh` 生成，将 `build/Scenes` 放到 Windows 同一路径。Windows 使用 .NET 10 SDK 和 Inno Setup 6，运行 `dotnet publish Windows/Naifrog.csproj -c Release -p:Version=0.2.1 -o build/win` 后运行 `ISCC /DAppVersion=0.2.1 Windows/Setup.iss`。日常开发可直接在 Actions 使用 Build and test 获取两端测试包。
