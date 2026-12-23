# CoolStat

[English](README.md) · [本机编译](#本机编译) · [开源许可](LICENSE)

CoolStat 把六个实时读数放进 macOS 菜单栏的一个位置。紧凑布局约宽 **106 pt**，三列等宽。即使网速从几 KB 跳到几 MB，其他数字也留在原位。

```text
2450    18%    42K
 56°    62%   3.1M
```

| 示例 | 左列 | 中列 | 右列 |
| --- | --- | --- | --- |
| 上排 | 风扇每分钟转数 | CPU 使用率 | 上传速度 |
| 下排 | CPU 最高温度 | 内存使用率 | 下载速度 |

以上为示例数据。把鼠标停在数字上可以查看名称和单位，点击打开详情面板。VoiceOver 朗读时会带上指标名称。

- **看内存时，数字和颜色各有含义。** 数字表示已使用的内存比例。颜色反映 macOS 内存压力，琥珀色表示警告，红色表示压力严重。
- **双风扇显示平均转速。** 读到零就显示零，暂时读不到数据时显示横线。
- **网速按每秒字节数显示。** 切换网络或电脑唤醒后，需要重新采集两次数据才能计算速度。

## 本机编译

在 Mac 上准备支持 Swift 6 的 Xcode，并在钥匙串中配置有效的 Apple Development 或 Developer ID Application 签名证书。在仓库根目录执行以下命令，输出路径需尚未被占用。

```sh
out="$PWD/dist/CoolStat.app"
FANBAR_APP_OUTPUT="$out" zsh scripts/package-local.sh &&
  zsh scripts/verify-local-monitor.sh "$out"
```

校验脚本检查签名、服务身份和资源，不会启动应用。最低 macOS 版本以脚本输出为准。本机包不含小组件，也不会从上游自动更新。

## 首次启动

1. 如果其他应用正在控扇，先将控制权交还 macOS，再退出旧应用。检查旧登录项，避免下次登录时两个应用同时启动。
2. 将校验通过的应用复制到「应用程序」并从那里打开。检查菜单栏布局和登录启动开关。使用不同应用标识的旧版有独立的偏好设置。
3. 只看数据时，保持系统自动控扇即可。手动指定转速或使用温控曲线需要兼容硬件和经 macOS 授权的后台控制服务。应用与服务必须由同一团队签名。

可用内置命令行工具查询运行状态。工具沿用上游的可执行文件名，下面的命令不会主动启动应用。

```sh
"/Applications/CoolStat.app/Contents/Helpers/fanbar" status --no-launch
```

要确认风扇是否实际响应，请对照目标转速和实测转速。命令执行成功只能说明请求得到了处理。

## 开发与致谢

本仓库提供 macOS 应用、控制服务、命令行工具和测试。请用 `scripts/package-local.sh` 在本机构建。公开源码快照不包含上游发布工作流、网站服务和发行素材。运行 `swift test` 可用模拟硬件验证应用与控制服务。

CoolStat 基于 [helson-lin/FanBar](https://github.com/helson-lin/FanBar) 开发，遵循 [GPL-3.0](LICENSE)，使用独立名称与图标。传感器目录和网络计数器读取方式参考了 [exelban/stats](https://github.com/exelban/stats)（MIT）。另见[第三方许可声明](THIRD_PARTY_NOTICES.md)和 [Sparkle 许可证](ThirdParty/Sparkle-LICENSE.txt)。

<!-- CONTRIBUTORS:START -->
<!-- CONTRIBUTORS:END -->
