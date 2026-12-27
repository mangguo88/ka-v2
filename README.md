<p align="center"><img src="./README_assets/img/kav2-logo.png" width="420" alt="KA-V2"></p>

# KA-V2

基于 Flutter 的 sing-box 图形用户界面，基于 karing / v2ray 代理软件二次开发。

- 兼容 Clash、V2ray / V2fly、Sing-box、Shadowsocks、Sub、GitHub 订阅
- 完全支持 Clash 配置，部分支持 Clash.Meta 配置
- 两套路由规则（v2 规则 / ka 规则），任意设置、随意切换使用
- 支持创建多种协议节点：VMess、VLESS、Shadowsocks、SOCKS、HTTP、Trojan、Hysteria2、TUIC、WireGuard、Anytls、Naive
- 支持创建节点功能
- 支持对节点进行编辑功能
- 策略组、链式代理、自动选择（最低延迟 / 故障转移）
- 导入链接识别：kav2://、clash://、sing-box:// 一键导入链接默认全开
- 支持Windows / Android 双平台

## 界面与使用说明

### 首页节点面板（表格）

![首页节点面板](./README_assets/img/kav2-home-table.png)

节点面板表格列出数列、类型、别名、地址、端口、协议、TLS、分组和延迟。双击节点启动服务；点表头绿色测速表图标测当前组延迟；金色箭头按延迟排序。右侧信息栏看连接时长和流量。

### 首页节点面板（九宫格）

![九宫格视图](./README_assets/img/kav2-home-grid.png)

表格和九宫格两种视图一键切换。

### 创建节点

![创建节点菜单](./README_assets/img/kav2-add-node.png)

点分组旁的绿色 + 创建：从剪贴板导入分享链接、扫描屏幕上的二维码、添加自定义配置服务器，或直接添加 VMess、VLESS、Shadowsocks、SOCKS、HTTP、Trojan、Hysteria2、TUIC、WireGuard、Anytls、Naive 各协议服务器。订阅分组在创建分组时粘贴订阅链接、输名称按回车直接创建。

### 编辑节点（VMess）

![编辑节点 VMess](./README_assets/img/kav2-edit-vmess.png)

创建和编辑共用同一个面板。分服务器、底层传输方式（transport）、Finalmask、传输层安全（TLS）。

### 节点右键菜单

![节点右键菜单](./README_assets/img/kav2-context-menu.png)

右键节点：启动节点、编辑节点、复制节点（分享链接到剪贴板）、克隆节点、测延迟、重启服务、删除节点。

### 编辑节点（VLESS）

![编辑节点 VLESS](./README_assets/img/kav2-edit-vless.png)

各协议字段按 v2rayN 一比一补齐：VLESS 有用户 ID 生成按钮、流控、加密、开启 Mux 多路复用，传输段有伪装域名、路径、Finalmask，TLS 段有 SNI 等。节点改动重连后生效。

### 代理模式

![代理模式](./README_assets/img/kav2-mode-menu.png)

四种模式：全局代理（全部流量走当前节点）、绕过大陆（大陆直连、其余走节点）、规则（按分流规则走）、直连（全部直连）。全局模式才自动打开电脑系统代理；规则 / 绕过大陆 / 直连模式下测延迟、启动服务都不会自动打开系统代理。TUN 是虚拟网卡抓全部流量，和模式是两个维度，可以叠加。

### 分流规则配置

![分流规则配置](./README_assets/img/kav2-diversion.png)

两套路由规则：v2 规则（使用V2ray规则模式）和 ka 规则（使用karing的规则模式），开谁用谁，随意切换。生效规则预览放在最前，一眼看清当前实际生效的规则。私有网络直连、禁用 [VPN 服务商（机场）] 分流规则是独立开关，始终生效。分流规则只在规则 / 绕过大陆模式下生效。

### v2 路由方案

![路由设置](./README_assets/img/kav2-routing-schemes.png)

v2 规则带四套预设方案：完美分流、V4-绕过大陆、V4-黑名单、V4-全局，点一行进规则集设置并设为当前方案，长按方案可改名或删除，改完下次重连生效。域名解析策略和 sing-box 域名解析策略在这里选，DNS 仍按设置里的 DNS 选项走。

### 规则集设置

![规则集设置](./README_assets/img/kav2-rule-set.png)

每套方案就是一个规则集：别名、排序、域名解析策略、可选地址（Url）、自定义图标、自定义 sing-box rule-set 都能改。规则列表逐条列出：谷歌邮箱、阻断 udp443、代理 Google、绕过局域网 IP / 域名、绕过中国公共 DNS 等，每条可指定出站节点或直连 / 阻断，可添加规则、从文件导入、从剪贴板导入、从订阅 Url 导入。

### ka 规则配置

![ka 规则配置](./README_assets/img/kav2-ka-rules.png)

ka 规则是自定义分流组：苹果服务、Google Play、Google、哔哩哔哩、国内直连、国外穿墙等分组，每组选直连或当前选择，也可指定节点；下面 GeoSite、GeoIP、final 兜底。规则从上到下依次尝试匹配，都没匹配上就用 final。

### 链式代理配置

![链式代理配置](./README_assets/img/kav2-chain-proxy.png)

单条设置链式代理、链式代理组设置：把节点串成链，前一个节点的出口再走下一个节点，适合需要多跳出口的场景。

### 策略组

![策略组](./README_assets/img/kav2-policy-group.png)

策略组配置在设置页单独成项。Core 类型 sing_box，策略组类型可选最低延迟 / 故障转移 / 最稳定，自动挑健康节点。子配置项一从订阅分组中自动添加（别名正则过滤），子配置项二从自建节点选择，子配置项预览实时看生效节点。策略组会创建成功会自动在节点面板显示，可以当当前出站使用。

### tsubasa 节点（Windows）

tsubasa 是一种自建隧道协议，特点是多端口、多路径并行传输，配合 FEC 前向纠错补包，在丢包线路上也能保持速度。KAV2 已支持导入和使用 tsubasa 节点，目前第一期只支持 Windows，安卓暂未支持。

官方项目地址：

- 官方桌面客户端 yamabiko：https://github.com/AFK-in-RL/yamabiko
- 第三方安卓客户端 tsuxray（服务端一键部署脚本也出自这里）：https://github.com/bigcow666/tsuxray

**部署服务端**（需要一台支持 TUN 的 VPS，root 登录后执行 tsuxray 一键脚本，菜单里选安装、只装服务端）：

```bash
curl -fsSL https://raw.githubusercontent.com/bigcow666/tsuxray/main/s.sh | bash
```

部署时注意：

- 选多端口（默认 8 个），多路径是它的速度来源，只开单端口会慢很多
- 伪装 look 保持默认 QUIC，不要关成裸连
- 在 VPS 服务商后台的安全组 / 防火墙里放行整个 UDP 端口范围和首端口的 TCP，只放第一个端口会连不上或只剩一条路
- 装完脚本会打印一条 `tsubasa://` 开头的节点链接，整条复制保存；以后看链接、换密码、换端口、看状态，再跑一遍脚本进菜单选对应项即可，不用重装

**在 KAV2 里使用：**

1. 从剪贴板导入上面那条 `tsubasa://` 链接，节点会出现在节点面板里
2. 选中 tsubasa 节点会自动切到 tsubasa 规则；切回普通节点会自动切回上次用的 ka / v2 规则
3. 点盾牌启动即可，不需要管理员权限；国内网站走直连、国外网站进隧道，分流由 ka / v2 规则决定
4. 测延迟走隧道真往返，显示的是真实延迟；只打开软件或只测延迟不会抢其他代理软件的流量
5. Windows 包里已带官方隧道核心 yamabiko.exe 和 wintun.dll，覆盖解压新版时不要删这两个文件

说明：tsubasa 核心采用 PolyForm Noncommercial 非商业许可（source-available，不是开源许可证），仅供个人学习交流使用，不得用于商业用途。

## 下载与构建

- 下载：到仓库 Actions 页下载最新一次全绿构建的 Windows / Android 包
- 源码构建：Flutter 项目，`flutter pub get` 后按平台构建；Windows 服务核心 sing-box 由构建流程打包

## 隐私政策
本项目不收集、存储或传输任何用户信息，不获取任何个人数据，不进行任何数据上报，也不会向任何第三方分享或出售任何数据

## 法律声明
一、项目来源与知识产权声明
本项目基于开源项目 karing 与 v2rayN 等多款代理软件借鉴修改后进行二次开发而来。karing 与 v2rayN 及其他代理软件的相关知识产权（包括但不限于商标权、著作权）归其各自权利人所有。本项目尊重并承认上述权利，不主张对 karing、v2rayN 及它代理软件原有知识产权的任何权利。

二、使用范围
本项目仅供技术交流与学习研究使用，不设置任何收费规则，不开展任何商业活动，不以营利为目的。

三、政策更新与停止分享
本项目可能因法律法规、行业标准或业务变化等原因，不定期更新本声明，或停止分享本项目，恕不另行通知。请定期查阅本声明，以了解最新内容。

## 常见问题

**支持切换内核吗？**

目前 KAV2 是单 sing-box 内核，暂时不支持切换内核。Clash 订阅会自动转换后使用，绝大多数节点都能正常跑；只有 Xray 独有的 Finalmask、KCP 等写法目前只能保存、不能生效。v2rayN 是把 v2fly、Xray、sing_box 三个内核都打包了，所以能按协议切换。KAV2 后续如果加多内核，会优先考虑 Xray，v2fly 已基本被 Xray 替代，不计划加。

## 来源与许可证

本项目基于 [KaringX/karing](https://github.com/KaringX/karing) 二次开发，节点面板版式参考 [2dust/v2rayN](https://github.com/2dust/v2rayN)，代理核心为 [SagerNet/sing-box](https://github.com/SagerNet/sing-box)。遵循 GPL-3.0 许可证开源，保留原项目许可证与来源说明。

本软件仅供学习交流使用，请遵守当地法律法规。
