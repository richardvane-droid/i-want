# I want

面向 macOS 的新品与二手行情监控工具。项目包含共享核心逻辑、`i-want` CLI，以及原生 SwiftUI 菜单栏应用。

当前版本已经实现：

- 11 个默认追踪产品及其别名、防混淆规则和独立型号。
- 产品信息、社群讨论、闲鱼商品/卖家核验三套增量基线。
- 14 个自然日有效挂牌样本、均价、中位数、四分位区间和样本可靠性。
- 闲鱼噪声清洗、跨日去重、低价分段、卖家回复分类和推荐硬门槛。
- 严格简报格式；每个产品标题固定带价格，无更新时严格结束于 `｜无新信息`。
- 北京时间每日调度、手动刷新、菜单栏摘要、完整简报窗口、筛选、设置和通知。
- 原生商品管理界面，可新增、编辑、暂停和删除追踪商品；新增时可用自然描述模糊定位现有商品。
- JSON 配置导入/导出、本地状态原子写入、macOS Keychain 凭据容器。
- Apple、Google Pixel、Meta、VALA、华为、小米全球官网和 Starlink 官方文档的联网采集、来源健康检查与故障恢复。
- Reddit Data API 的可选 OAuth 接入；未配置获批凭据时完全不请求 Reddit。
- 闲鱼官方搜索链接、挂牌手动导入、受监督会话自动化、回复导入和机会门槛闭环。
- 可构建和安装的本地 `.app`，以及登录后自动启动的 LaunchAgent。

## 当前边界

核心引擎不会编造或用搜索摘要补全信息。内置来源只读取公开的官方 RSS、官网文章页或官方文档，并保留原始链接与发布日期。联网失败会写入来源故障，不会用推测内容补位。仍可通过 `inbox/*.json` 接收人工审阅或其他合规适配器生成的结构化批次。

闲鱼没有本项目可用的公开授权检索/会话接口。应用因此只在 `goofish.com` 官方网页中运行一个受监督的本地浏览器助手：自动打开商品/会话、填入核验草稿、识别本人点击发送、轮询当前会话的可见回复并回写本地状态。本人必须完成登录、协议确认、短信/扫码验证和最终发送；助手不会处理验证码、绕过风控、自动议价、下单或付款。卖家队列、24 小时最多首次联系 3 人、最多补问一次、回复分类和推荐硬门槛均保留。

回复自动导入后，四项购买门槛默认仍为未确认，避免从自然语言中误推断型号、整机价格、维修状态或平台保障。用户复核后可在应用里补充确认，只有人工回复和全部硬门槛都满足时才会生成“已核验机会”。

Reddit 只在用户提供获批的 Client ID、Client Secret 和 Refresh Token 后使用官方 OAuth Data API。三项值只进入 macOS Keychain。小米商城和山姆 App 的新品日历以明确的暂停模块保留；在没有可用的官方授权接口时不采集、不生成占位，也不调用隐藏接口或使用 OCR/镜像替代。

新建的任意商品可以立即使用本地导入和闲鱼人工链路，但只有内置匹配规则覆盖的商品会自动收到官方联网更新；新增品牌需要再实现对应的 `SourceModule`。

## 环境要求

- macOS 14 或更高版本。
- Swift 6 / Xcode Command Line Tools。
- Google Chrome；闲鱼助手使用独立的本地 Chrome 配置目录，不读取日常 Chrome 配置。
- Node.js 及 `playwright-core`。`Scripts/setup-automation.sh` 会在缺失时通过 Homebrew 安装 Node，并按锁文件安装浏览器助手依赖。
- Swift 侧没有第三方包依赖。
- 完整 Xcode 仅用于运行 `Tests/` 中的 Swift Testing 套件；日常构建、18 项便携规则检查和应用运行只需 Command Line Tools。

## 构建与检查

```bash
cd "/Users/doushabao/I want"
swift build
./Scripts/test.sh
```

规则检查覆盖默认产品、严格简报格式、价格统计与基线回退、低价分段、回复分类、机会核验、24 小时补问限制、商品清洗、增量去重、官网 RSS/HTML 解析、官方闲鱼域名白名单、来源故障恢复和追踪商品增删改。

构建菜单栏应用：

```bash
./Scripts/build-app.sh
open ".build/I Want.app"
```

安装到 `~/Applications` 并设置登录后启动：

```bash
swift run i-want app install
```

`app install` 会执行本地 ad-hoc 签名，并创建 `~/Library/LaunchAgents/com.iwant.monitor.plist`。不会上传应用或数据。

## CLI

```text
watchlist list
watchlist add --id <id> --name <名称> [--category upcoming|released|discontinued] [--marketplace]
watchlist disable <id>
watchlist import <watchlist.json>
watchlist export [watchlist.json]
run [--product <id>] [--offline]
source list
source check
credential status
credential set <reddit-client-id|reddit-client-secret|reddit-refresh-token>
credential remove <account>
report latest
report export [path]
market baseline <product-id>
market listings <product-id>
market search-links [product-id]
market add --product <id> --title <标题> --price <元> --url <闲鱼链接> [--variant <id>] [--whole-product]
seller queue
seller classify [conversation-id]
seller question <listing-id>
seller follow-up <listing-id> [--record-sent]
seller record <listing-id> --reply <回复> [核验确认参数]
seller automation doctor
seller automation login
seller automation prepare
seller automation status
seller automation enqueue <listing-id>
seller automation run <task-id>
seller automation poll <task-id>
state validate
app build
app install
```

使用方式：

```bash
swift run i-want watchlist list
swift run i-want source list
swift run i-want source check
swift run i-want run
swift run i-want report latest
swift run i-want market baseline mac-pro-2013
```

当前 SwiftPM 会把 `swift run i-want -- ...` 中的 `--` 原样交给应用，因此这里的命令不要添加那一段。

Reddit OAuth 凭据可以在应用设置中保存，也可通过 CLI 逐项写入 Keychain。环境变量只对当前命令生效，避免把值写入配置文件：

```bash
IWANT_CREDENTIAL_VALUE='已获批的值' \
  swift run i-want credential set reddit-client-id
swift run i-want credential status
```

闲鱼会话自动化示例：

```bash
swift run i-want market search-links mac-pro-2013
swift run i-want market add \
  --product mac-pro-2013 \
  --variant 12c-d700 \
  --title 'Mac Pro 12核 64GB 1TB 双D700 整机' \
  --price 3000 \
  --url 'https://www.goofish.com/item?id=...' \
  --whole-product
swift run i-want seller question <导入后输出的挂牌ID>
swift run i-want seller automation doctor
swift run i-want seller automation login
swift run i-want seller automation enqueue <挂牌ID>
swift run i-want seller automation status
swift run i-want seller automation run <任务ID>
```

`login` 会打开独立的闲鱼官方窗口并等待本人登录。`run` 会自动进入对应会话并填入草稿，最长等待 15 分钟识别本人在网页中点击发送；不会替用户点击发送。发送后应用每 15 分钟轮询一个等待中的会话，也可用 `poll` 立即检查。页面改版、商品下架、验证码或风控会把任务标为阻断，不会误记为已发送。

手动记录仍作为回退方式：

```bash
swift run i-want seller record <挂牌ID> \
  --reply '卖家的实际回复' \
  --confirms-exact \
  --confirms-whole-price \
  --confirms-status \
  --supports-protection
```
## 配置

[Config/watchlist.example.json](Config/watchlist.example.json) 是 11 个默认产品的无凭据配置。导入会替换产品目录和应用设置，但保留本地历史：

```bash
swift run i-want watchlist import Config/watchlist.example.json
swift run i-want watchlist export my-watchlist.json
```

新增 `--marketplace` 产品会标记为“首次基线待建立”；首次运行会输出过去 14 日基线，成功后自动清除待建立状态。

默认运行时间是 `Asia/Shanghai` 09:00。菜单栏应用必须保持运行；安装 LaunchAgent 后，用户登录时会自动启动。运行时间、通知、产品开关和本地目录可在设置中修改。

在主窗口工具栏点击“添加商品”即可进入输入界面。可以先输入类似“苹果那台圆筒形的老 Mac Pro，12 核双 D700”的大概描述；应用会综合名称、可信别名、型号和常见描述给出候选。若没有匹配项，也可直接按描述创建，再补充正式名称、分类、别名、独立型号和防混淆规则。标记为“可能是其他项目”的别名不会被当作正向匹配。

模糊定位基于本地产品目录，不会把不确定的网络搜索结果自动写入追踪列表。新建的非内置商品可立即接收写入 `inbox/*.json` 的结构化数据并使用闲鱼人工核验；若要自动采集品牌更新，仍需为该商品接入对应的 `SourceModule`。

## 数据输入与运行

默认数据目录：

```text
~/Library/Application Support/IWant/
├── state.json
├── inbox/
│   └── *.json
├── xianyu-conversation-automation.json
├── xianyu-browser-profile/
├── xianyu-automation-runs/
└── reports/
    └── report-YYYYMMDD-HHMMSS.txt
```

可临时覆盖数据目录：

```bash
IWANT_DATA_DIR=/path/to/local-data swift run i-want run
```

[Config/ingestion.example.json](Config/ingestion.example.json) 展示一个完整 `IngestionBatch`。外部采集适配器可把批次写入 `inbox`，然后运行 `i-want run`；内置官方来源会在同一次运行中联网收集。已处理文件可以保留，稳定指纹会阻止重复输出；生产适配器应使用原始页面链接、原始发布日期和稳定 ID。

来源规则：

- `official`、`regulatory`、`firstPartyDocument` 可保留 A 级。
- `originalMedia`、`independentReport` 最高为 B 级。
- `communityPost`、`sellerClaim` 和 `searchSnippet` 强制为 C 级。
- 只有搜索摘要的更新会被拒绝。
- 苹果折叠手机没有苹果官方证据时会强制标为传闻。
- 社群内容必须在 24 小时内、有可核验证据、能改变购买判断且为新增或显著升温。

## 简报与价格

无更新行严格为：

```text
产品标题｜价格字段｜无新信息
```

有更新时只选择一条最能改变判断的信息：

```text
产品标题｜价格字段
新增事实或行情变化｜来源 日期｜A/B/C级｜实际影响
```

价格统计只使用过去 14 个自然日内通过清洗和跨日去重的有效挂牌。`n < 5` 不计算均价；`n = 5...9` 为有限样本；`n >= 10` 为相对稳定参考。所有文案均称“挂牌价”，不把它写成成交价。

Mac Pro 已内置完成基线：

- 12 核 E5-2697 v2、64GB、1TB、双 D700 整机。
- `n=5`，挂牌均价约 `¥3926`，中位数 `¥4050`，25%～75% 为 `¥3980～¥4200`。
- `¥2999` 候选未获得人工回复，因此不属于已核验机会。

## 数据结构

`IWantCore` 的主要模型包括：

- `TrackedProduct`、`ProductAlias`、`ProductVariant`
- `ProductUpdate`、`SourceEvidence`
- `CommunityDiscussion`、`FeatureSpeculation`
- `MarketplaceListing`、`MarketplacePriceGroup`、`PriceBaseline`
- `SellerConversation`、`SellerReplyClassification`
- `VerifiedOpportunity`、`RiskAlert`
- `RollingReport`、`AppSettings`

`MonitoringState` 使用稳定 ID 保存首次观察、最后观察、来源时间和抓取时间。CLI 与菜单栏应用通过同一个 `StateStore` 读取和原子写入 JSON。

核心代码布局：

```text
Sources/
├── IWantCore/       # 模型、存储、统计、增量、核验、简报和 Keychain
├── IWantCLI/        # CLI
├── IWantMenuBar/    # SwiftUI 菜单栏与主窗口
└── IWantRuleChecks/ # 可执行验收检查
```

## 安全

- 不要把运行数据目录放进仓库；`data/`、`runtime/`、`state.json`、`inbox/` 和数据库文件已加入 `.gitignore`。
- Reddit API 凭据只通过 `KeychainVault` 存入 macOS Keychain。
- 闲鱼登录完全由专用 Chrome 配置管理；应用不读取、导出或记录 Cookie、手机号、验证码和会话令牌。
- 浏览器助手严格校验 `https://goofish.com` 及其子域名，不打开任务传入的第三方地址。
- 配置导出只包含产品目录和应用设置，不包含卖家对话或账号信息。
- 不索取或保存手机号、微信、住址、身份证或完整设备序列号。
- 闲鱼商品链接和卖家核验历史属于本地数据，不应提交 Git。
- 提交前运行 `./Scripts/security-check.sh`。

## 扩展数据源

实现 `SourceModule` 并返回 `IngestionBatch` 即可接入新来源。适配器应：

1. 保存原始链接和原始发布日期。
2. 为同一事实生成稳定内容指纹。
3. 把同源转载映射到同一个 `independentSourceKey`。
4. 失败时生成 `SourceFailure`，不得生成推测数据。
5. 把网站登录状态交给 `KeychainVault`，不要写进 JSON、日志或源码。

内置来源可以用以下命令逐个验证真实连通性；“匹配 0 条”表示连接和解析成功，但最近 7 天没有命中追踪产品，不是故障：

```bash
swift run i-want source check
```

WidgetKit 尚未加入当前目标，但核心状态和简报模型已经与 UI 分离，可作为后续小组件的数据源。
