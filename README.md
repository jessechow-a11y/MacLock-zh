# MacLock 简体中文版

这是 [MacLock](https://github.com/cpheinrich/MacLock) 的简体中文版。界面默认显示中文，即使系统语言是英文。

原项目是一个本地计时工具：可以在设定时间内锁定 Mac，或者关闭指定应用。它用来给自己增加一点阻力，不是防破解的安全锁。

## 下载

请到本仓库的 [Releases](https://github.com/jessechow-a11y/MacLock-zh/releases) 下载 `MacLock-zh-版本号.dmg`。

支持 Apple 芯片和 Intel Mac，系统需要 macOS 14 或更高版本。

这个中文版没有 Apple 开发者账号，因此使用临时签名，没有公证。第一次打开时：

1. 打开 dmg，把 MacLock 拖进「应用程序」。
2. 如果提示无法打开，到「系统设置 → 隐私与安全性」，点「仍要打开」。
3. 锁定 Mac 前，按提示打开「辅助功能」。
4. 如果系统询问后台项目，到「系统设置 → 通用 → 登录项与扩展」允许 MacLock。
5. 第一次开始计时时，系统会要求管理员密码，用来安装防止卸载的后台辅助程序。

锁定开始后，无法在 MacLock 里提前结束。请先用 1 分钟试用。

指定应用屏蔽开始后，即使退出 MacLock、强制退出，或关掉窗口，被选中的应用仍会继续被关闭，直到结束时间。到点后会自动恢复。计时期间如果点「退出」，会看到「屏蔽进行中，结束前不能退出」。

如果已经在系统设置里打开了辅助功能，回到 MacLock 后提示应会自动消失。这个中文版目前使用临时签名，每次更新后，系统可能要求重新打开一次辅助功能。

计时真正开始后，后台辅助程序会暂时禁止删除 `/Applications/MacLock-zh.app`。计时结束或发现已经过期时，会自动解除。如果辅助程序没能解除，可用下面的紧急方法。

## 紧急解除方法

如果计时已经结束，但应用仍然删不掉，打开「终端」运行：

```sh
sudo chflags noschg /Applications/MacLock-zh.app
```

如果还是删不掉，再运行：

```sh
sudo chflags -R noschg /Applications/MacLock-zh.app
```

如果系统提示路径不存在，先确认应用是否安装在这个位置。这些命令只解除“不可删除”标记，不会删除应用。

## 更新

- 打开 MacLock 后会自动检查一次更新，也可以点「检查更新」。
- 发现新版本时，点「下载」。下载完成后会打开 dmg，请把新的 MacLock 拖进「应用程序」替换旧版。
- 本仓库每天会检查原项目有没有新版本。合并成功且编译通过后，会自动发布新的中文安装包。如果合并冲突或编译失败，不会发布，并会开一个中文 Issue 说明原因。

## 开发

```sh
swift test
./scripts/build-app.sh
./scripts/build-zh-dmg.sh
```

界面文字放在 `Resources/Localizable.xcstrings`，不要把中文直接写进业务代码。

## 许可证

沿用原项目的 [MIT](LICENSE) 许可证。
