# AGC Connect API 能力调研

> 调研时间：2026-11-10
> 目的：判断「新版本 / 测试版本能否纯 API 创建与提交」「能否做 AGC 控制台第三方客户端」
> 性质：只调研，不实现。文中标注了证据等级，未验证的点明确标出。

---

## 0. 结论摘要

| 问题 | 结论 |
|---|---|
| 新版本（正式发布）能否纯 API 创建与提交 | **能**。8 步全链路有公开接口，其中 5 步本项目已实测跑通 |
| 测试版本能否纯 API 创建与提交 | **能**。testing API 共 16 个接口，版本全生命周期闭环 |
| 管理功能是否"充足" | **主链路充足，边缘有缺口**。发布 / 素材 / 测试 / 证书 / 报表 / 评论都有 API；团队管理、ACL 申请、数据看板等只有部分或没有 |
| 能否做第三方客户端 | **技术上完全可行，已有多个开源实现**。但准入门槛是「平台类开发者」，普通开发者拿不到 OAuth 资格 |

---

## 1. 八类 API 总览

官方把 Connect API 分为 8 类（来源：AGC 业务介绍 / Connect API 使用入门）。

| 类别 | 能做什么 | 对 HarmonyOS 的支持 |
|---|---|---|
| **Publishing API** | 应用信息、语言、素材绑定、软件包绑定、上架时间、分阶段发布、版本列表、资质、用户协议、隐私政策、年龄分级、提交发布、撤销审核、下架 | ✅ 完整（29 个接口） |
| **Upload Management API** | 软件包 / 图标 / 截图 / 视频 / PDF / 资质包上传，支持分片上传 | ✅ |
| **Testing API** | 测试版本新建 / 更新 / 提交 / 停止 / 删除、添加软件包、测试群组、邀请码、自检报告、通知 | ✅ 仅 HarmonyOS（16 个接口） |
| **Provisioning API** | 申请证书（调试 / 发布 / In-house / 二进制）、申请 Profile、设备管理、ACL 引用 | ✅ |
| **Reports API** | 导出运营报表 CSV / Excel（16 种），时间跨度上限 180 天 | ✅ 含鸿蒙专属报表 |
| **Comments API** | 评论列表、单条详情、回复评论、查询评分 | ✅ 有专门鸿蒙版指南 |
| **Project Management API** | 团队列表、应用简略信息、SDK 配置文件 | ⚠️ 仅 OAuth 客户端可用 |
| **Domain Management API** | 元服务域名配置 | ✅ 元服务专属 |
| **PMS API** | 应用内商品管理 | ⚠️ 仅 API 客户端可用 |

### Publishing API 完整接口清单（29 个）

创建 APP ID、查询包名对应 appId、查询团队成员角色列表、查询应用信息、更新应用基本信息、更新应用语言信息、删除应用语言信息、更新应用文件信息、更新应用软件包信息、更新版本上架时间、更新分阶段发布、查询应用软件包信息、查询软件包编译状态、查询应用所有版本类型的版本列表、查询未处理问题工单、查询需要上传的资质文件、查询资质审核任务详情、修改资质审核任务、撤销资质审核任务、删除资质审核任务、新建用户协议、查询用户协议列表、提交隐私政策协议、查询隐私政策协议列表、更新隐私政策协议、申请年龄分级、提交发布、撤销审核、下架应用

### Testing API 接口（16 个）

新建测试版本、查询上架自检报告、添加软件包、更新测试版本、更新测试生效版本、更新有效期内的测试版本时间和额度、提交测试版本、新增测试群组、查询测试群组列表、删除测试群组、生成邀请码、查询测试组邀请码、停止测试版本、删除测试版本、发送邀请测试通知、批量增删测试用户

---

## 2. 两条完整调用链

### 2.1 正式发布（8 步）

| # | 接口 | 状态 |
|---|---|---|
| 1 | `POST /api/oauth2/v1/token`（JSON body） | ✅ 已实测 |
| 2 | `GET /api/publish/v2/upload-url/for-obs` | ✅ 已实测 |
| 3 | `PUT <OBS 预签名 URL>` | ✅ 已实测（需 HttpClient 绕过 header 校验） |
| 4 | `PUT /api/publish/v3/app-package-info` → packageId | ✅ 已实测 |
| 5 | `GET /api/publish/v3/package/compile/status?pkgIds=` | ✅ 已实测 |
| 6 | `POST /api/publish/v3/app-submit` | ⏳ 未实测（会进审核队列） |
| 7 | `POST /api/publish/v3/app-submit` + releaseTime / 分阶段参数 | ⏳ 未实测 |
| 8 | 审核通过后 `PUT` 更新分阶段发布 / 上架时间 | ⏳ 未实测 |

### 2.2 测试发布（6 步）

| # | 接口 | 状态 |
|---|---|---|
| 1 | `GET /api/publish/v2/upload-url/for-obs`（releaseType=6） | ⏳ |
| 2 | `PUT <OBS 预签名 URL>` | ⏳ |
| 3 | `POST /api/publish/v2/test/app/version` → versionId | ⏳ |
| 4 | `POST /api/publish/v2/test/version/pkg` 绑定软件包 | ⏳ |
| 5 | `PUT /api/publish/v2/test/app/version` 绑定测试群组 | ⏳ |
| 6 | `POST /api/publish/v2/test/app/version/submit` 提交测试审核 | ⏳ |

补充接口：`POST /api/publish/v2/test/version/stop`（停止）、`DELETE /api/publish/v2/test/app/version`（删除）

> ⚠️ 注意：`app-package-info` 的 `releaseType` 只接受 1（全网）/ 7（企业非公开），**没有 6**。测试版本必须走上面这套独立的 testing 接口，不能沿用正式发布链路。

---

## 3. 三种认证方式

| 方式 | 适用场景 | 官方定位 | 本项目现状 |
|---|---|---|---|
| **Service Account** | 服务器对服务器 | 官方推荐，**即将替代 API 客户端** | 已创建，但调发布 API 实测 401（`205524993 client token auth failed`） |
| **API 客户端** | 自有 IT 系统对接 | 适合自己系统 | ✅ 已实测可用 |
| **OAuth 客户端** | 第三方 IDE / 工具 | **仅面向平台类开发者**，普通应用开发者不可用 | 未申请 |

### 官方原话（中文文档）

> OAuth 客户端方式…此方式**适合第三方 IDE、工具对接 AppGallery Connect 时使用**。
> 说明：**OAuth 客户端方式仅面向平台类的开发者开放，普通应用开发者暂无法使用。**

### 一条必须记录的矛盾

官方公告说「Service Account 即将替代 API 客户端」，但实测（2026-11）Service Account 的 JWT 调 `/api/publish/*` 恒返回 `205524993 client token auth failed`，换成 API 客户端立即可用。

判断：**存在迁移窗口期，HarmonyOS 发布 API 侧尚未完成适配**。现阶段发布链路只能用 API 客户端。

### 认证方式的接口兼容矩阵

（来源：社区 MCP 项目按官方文档逐接口整理的表格，二手证据）

| 接口 | Service Account | API 客户端 |
|---|---|---|
| HarmonyOS 发布 / 上传 / 测试 / 证书 Profile / 域名 | ✅ | ✅ |
| 大部分报表、包名查 appId、项目与应用列表 | ✅ | ✅ |
| 评论与评分、PMS 商品、Android 发布（v2） | ❌ | ✅ |
| 团队列表、应用简略信息、证书指纹 | ❌ | ❌（仅 OAuth） |

---

## 4. 第三方客户端可行性

### 4.1 已有实现（强证据：不是理论可行）

| 项目 | 形态 | 能力覆盖 |
|---|---|---|
| `@byterm/agc-cli` | npm CLI | app / upload / provision / test / report / auth 全套 |
| `agc-api-cli` | npm CLI | **支持 OAuth 浏览器授权登录**，provision 覆盖证书 / 设备 / Profile / ACL / 域名 / 指纹 |
| `connect-api-cli` | npm CLI | 三种认证模式可切换 |
| `agc-connect-mcp` | MCP server | 发布 / 测试 / 报表 / 评论 / 商品 |
| `agc-analytics-mcp` | MCP server | 16 种报表 + 崩溃指标 + 评论洞察 |
| `Harmony AppGallery MCP` | MCP server | 正式发布 + 测试发布双流程 |

### 4.2 三种产品形态

| 形态 | 认证 | 门槛 | 现实性 |
|---|---|---|---|
| **个人 / 团队自用 CLI** | API 客户端凭据 | 无 | ✅ 现在就能做，本项目已具备 |
| **团队内部 Web 控制台** | 后端持 API 客户端凭据，多人共用 | 无 | ⚠️ 可行但所有操作都算同一个身份，审计失真 |
| **对外公开发布的客户端** | OAuth 客户端 + 用户华为账号登录 | **需"平台类开发者"资质 + 敏感 scope 邮件审核** | ❌ 个人开发者基本拿不到 |

### 4.3 做第三方客户端的四个硬约束

1. **OAuth 资格拿不到** —— 官方明说只对平台开发者开放。没有它就无法让用户「用自己的华为账号登录」。
2. **只能让用户粘 API 密钥** —— 退而求其次的形态：用户自己到 AGC 建 API 客户端，把 client_id / secret 填进你的客户端。安全边界在用户侧，体验差，且用户凭据会落到第三方程序里。
3. **能力缺口补不齐** —— 见第 5 节，有些东西没有 API。
4. **多站点** —— 中国 / 德国 / 新加坡 / 俄罗斯是四个独立域名（`connect-api.cloud.huawei.com` / `-dre` / `-dra` / `-dru`），跨站点应用要分别配。

---

## 5. 能力缺口（必须回控制台）

| 功能 | 有无 API | 说明 |
|---|---|---|
| 团队成员增删改 | ❌ 只有「查询成员角色列表」 | 加人、改角色只能控制台 |
| 受限 ACL 权限申请 | ❌ | 控制台「项目设置 → ACL 权限」提交，审批 3 个工作日，仅企业开发者可见 |
| 内容分级问卷 | ⚠️ 有「申请年龄分级」接口，但问卷是动态题目 | 历史上 contentRating 缺失会导致提交失败（`204144660`）。能否纯 API 完成问卷未验证 |
| 证书指纹（开放能力绑定） | ❌ 仅 OAuth 客户端 | 普通凭据调不到 |
| 实时数据看板 | ❌ 只能导报表 | Reports API 只出 CSV / Excel 文件，T+1，无实时指标 |
| 崩溃 / APM 明细 | ⚠️ 社区实测有接口 | `POST /api/apm/api/v1/hap/query/{kind}/metric`，非公开文档 |
| 应用内商品（PMS） | ✅ 但仅 API 客户端 | Service Account 调不到 |
| 华为分析 / Push / 云函数 / 云数据库 | 各自独立体系 | 不属 Connect API 范畴 |

### 另一个隐性缺口

**Testing API 没有「查询测试版本列表 / 详情」接口。** 只有按 versionId 操作。CI 是干净环境，拿不到上一轮的 versionId，就无法自动清理。

绕法：`POST /api/publish/v3/version/brief-info/list` 可以拉全量版本（含 `releaseType=6` 的测试版本和 state 字段），但要自己维护 versionId。

后果：失败重试会累积 `state=0` 的僵尸版本，累积到 8 个左右再提交会稳定报 `204144692 the count of harmony test in audit is up to the limit`。

---

## 6. 对本项目的启示

1. **当前脚本的路线是对的** —— 已实测的 5 步正好是正式发布链路的前 5 步，剩余 3 步都有公开接口。
2. **beta 通道必须重写成 testing 链路** —— 现在 `-Channel beta` 只是改了文件名和图标，包其实进了正式草稿。要名副其实，得接 6 步 testing 流程。
3. **首次申请证书也能纯 API 做** —— Provisioning API 有 `POST /api/publish/v3/cert` 和 `/api/publish/v3/provision`，证书类型 1=调试 / 2=发布，Profile 类型 1=调试 / 2=发布 / 3=In-house / 6=指定设备。这套是公开文档，不是逆向。
4. **不需要做第三方客户端** —— 自己的发布流水线用 API 客户端足够，成本远低于申请平台开发者资质。
5. **CI 里要做 versionId 持久化** —— 否则测试版本会堆积。

---

## 7. 证据等级说明

| 等级 | 内容 |
|---|---|
| **已实测** | 本项目用真实凭据调通并核对过响应（第 2.1 节 1–5 步） |
| **官方文档** | 华为开发者文档明确写出（接口清单、认证方式、OAuth 限制、Provisioning 接口） |
| **二手但可靠** | 开发者论坛反馈、开源项目按官方文档整理的兼容矩阵 |
| **未验证** | 标 ⏳ 或 ⚠️ 的部分，需真跑一次才能确认 |

---

## 8. 发版信息 ↔ API 字段对照（2026-11-11 核实）

> 背景：决定把「提交版本」留在 AGC 网页做，脚本只负责传包。本节回答
> 「网页上那些表单项，有哪些能提前用 API 填掉、哪些只能在网页填」。
>
> 证据：`GET /api/publish/v2/app-info` 的**真实响应**（本次实跑）+ 官方数据模型文档
> + 各更新接口文档。凡标「仅查询」的都是官方明确写出的只读字段。

### 8.1 四层模型：别把它们当成一个表单

AGC 的发版信息分四层，各有独立的更新接口，**互不覆盖**：

| 层 | 内容 | 更新接口 | 变更频率 |
|---|---|---|---|
| 应用级 | 分类、隐私政策、发布国家、年龄分级、付费、设备类型、备案、审核联系人 | `PUT /api/publish/v3/app-info` | 极少 |
| 语言级 | 应用名称、描述、一句话简介、**版本说明** | `PUT /api/publish/v3/app-language-info` | **每次发版（版本说明）** |
| 素材级 | 图标、截图、宣传图、视频、敏感权限说明 | `PUT /api/publish/v3/app-file-info` | 很少 |
| 版本级 | 软件包、上架时间、分阶段、提审备注 | `PUT app-package-info` / `app-submit` | 每次发版 |

**关键：`app-submit` 本身不携带任何发版信息**，它提交的是「当前草稿」。
草稿里的内容靠上面四个接口提前写进去。所以「API 预填 + 网页点提交」这个分工是天然成立的。

### 8.2 应用级字段（`PUT /api/publish/v3/app-info`）

实测响应里出现的字段，以及文档标注的必选性：

| 字段 | 含义 | 备注 |
|---|---|---|
| `defaultLang` | 默认语言 | 实测 `zh-CN` |
| `parentType` | 一级分类（M） | 固定 ID，实测 `13` |
| `harmonyChildType` | 二级分类 | 固定 ID，实测 `10000000` |
| `kindMainTag` / `kindSubTags` | 主标签 / 附属标签（≤4） | 实测 `15000005` / `[]` |
| `privacyPolicy` | 隐私政策 URL（M） | |
| `publishCountry` | 发布国家/地区 | 逗号分隔；`OTHER` 不能单独用 |
| `contentRate` | 年龄分级 | JSON 字符串，实测 `{"HW":"3+","ClassInd":"L"}` |
| `isFree` / `price` / `priceDetail` | 付费类型与价格 | 鸿蒙当前只支持 `isFree=1` |
| `isAppForcedUpdate` | 强制更新 | 0/1 |
| `hispaceAutoDown` | 允许应用市场抓包 | 0/1 |
| `appTariffType` | 应用内付费道具类型 | `1`–`8`，可逗号分隔多值 |
| `publicationNumber` | 版号 | 仅游戏类 |
| `cultureRecordNumber` | 文化部备案编号 | 仅游戏类 |
| `developerWebsite` | 开发者官网 | |
| `familyShareTag` | 是否家庭共享 | 0/1，仅分发给中国大陆时返回 1 |
| `deviceTypes` | 设备类型（M，≤6） | 实测 `[{deviceType:4, appAdapters:"5"}]` |
| `privacyRightsUrl` | 隐私权利网址 | |
| `registeredDclType` | APP 类型 | -1 / 0 / 1 / 2 |
| `registeredIdType` / `registeredIdNumber` / `registeredEntity` / `registeredEntityName` | 备案主体信息 | |
| `userAgreementUrl` / `userAgreementIds` | 用户协议 | 同时传以 ids 为准，≤5 |
| `encrypted` | 包是否加密 | 0/1 |
| `releasePhase` | 分阶段发布 | 0 全网 / 3 分阶段 / 4 分阶段转全网 |
| `isAiGenerate` / `aiTypes` | 是否 AI 生成合成 | -1 其他 / 1 文本 / 2 图片 / 3 音频 / 4 视频 / 5 虚拟场景 |
| `testUserName` / `testUserPassword` / `appRemark` | 审核用测试账号 / 备注 | `appRemark` ≤300 |
| `appReviewPhoneInfo` / `appReviewEmailInfo` / `appReviewName` | 审核联系人（手机/邮箱/姓名） | 实测已填 |

**只读字段（文档明确，传了也没用）**：

| 字段 | 原因 |
|---|---|
| `sensitivePermissionDesc` | 「此字段仅用于查询」；写入走 `app-file-info` |
| `restrictedPermissionVideo` | 「此字段仅用于查询」 |
| `developerNameCn` / `developerNameEn` | 「HarmonyOS 应用和元服务此字段不支持修改」 |
| `versionNumber` / `versionCode` / `versionId` / `buildVersion` | 从包解析 |
| `releaseState` / `reviewState` / `shareLink` / `updateTime` / 下载安装量 | 状态类 |

### 8.3 语言级字段（`PUT /api/publish/v3/app-language-info`）

| 字段 | 含义 | 长度上限 |
|---|---|---|
| `lang` | 语言（M） | |
| `appName` | 应用名称 | 64 |
| `appDesc` | 应用描述 | 8000 |
| `briefInfo` | 一句话简介 | 80 |
| **`newFeatures`** | **版本说明** | 1000 |

⚠️ 文档明确：`appDesc`、`briefInfo`、`newFeatures` **三者取值不能相同**。

**「版本说明」就这一个入口**——没有独立的「版本说明接口」，也不按 versionId 区分，
它挂在当前草稿的语言信息上，每次发版前 PUT 一次覆盖。按语言各存一份，多语言要循环。

### 8.4 素材级（`PUT /api/publish/v3/app-file-info`）

**⚠️ v3 鸿蒙版是「结构化列表」，不是 v2 的 `fileType + files`。** 网上大量资料还停在
v2，照抄会 400。

| Body 字段 | 内容 | 数组上限 |
|---|---|---|
| `appIconList` | 应用图标 | 20 |
| `screenShotList` | 应用介绍截图 | 20 |
| `introVideoList` | 应用介绍视频 | 20 |
| `rcmdVideoList` / `rcmdPicList` | 推荐视频 / 推荐图片 | 20 |
| `elecCertificate` | 电子版本证书 objectId | — |
| `certificateList` | 应用版权证书 / 代理证书 | 10 |
| `publicationList` | 版号证明 | 10 |
| **`packagePermissionIntroVideoList`** | **包权限使用场景说明视频** | **100** |
| `otherCertificatesURL` | 授权书等材料 zip 的 objectId | — |

**`PackagePermissionIntroVideo` 元素，4 个字段全部必填**：

| 字段 | 类型 | 说明 |
|---|---|---|
| `lang` | String(8) | 语言，如 `zh-CN` |
| `permissionName` | String(512) | 权限标记，如 `ohos.permission.CUSTOMIZE_SAVE_BUTTON` |
| `deviceType` | Integer | 4 手机 / 5 平板 / 8 智慧屏 / 12 智能手表 / 14 运动手表 / 19 PC/2in1 |
| `objectId` | String(512) | 视频在 OBS 上的 objectId |

**官方原文**：「隐私权限说明的『权限描述』、『权限使用设备范围』和『权限使用理由』
从上传的软件包体中读取，无需通过接口更新。」

——所以这三项不归 API 管，代码里把 `module.json5` 的 `reason` 写对即可；只有视频要单独给。

> 旧 v2 的 `fileType` 枚举（0 图标 / 1 介绍视频 / 2 截图 / 5 软件包 / 17 受限权限视频…）
> 只适用于 Android 和老接口。鸿蒙 v3 一律走上面这套结构。

### 8.9 受限权限的「使用场景视频」（2026-11-11 实测通过）

**查询**：`GET /api/publish/v2/app-info` → `appInfo.aclPermission[]`，每项含
`id` / `reason` / `videoObjectId`。没有独立的权限查询接口（试过 6 个候选路径全 404）。

**写入**：

```json
PUT /api/publish/v3/app-file-info?appId=<appId>
{
  "packagePermissionIntroVideoList": [
    {
      "lang": "zh-CN",
      "permissionName": "ohos.permission.CUSTOMIZE_SAVE_BUTTON",
      "deviceType": 4,
      "objectId": "CN/2026110917/1794245664814-xxx.mp4"
    }
  ]
}
```

2026-11-11 用**现值**做幂等写入（同一 objectId、同一权限），返回 `ret.code=0`，
写入前后 `aclPermission` 完全一致 —— 接口可用，且不做多余改动。

**三条实用结论**：

1. **不需要每次发版重新上传视频文件。** `objectId` 可以复用，只要 OBS 对象还在。
   实测 11-09 上传的视频，11-10 换包（versionCode 3）后仍挂在草稿上。
2. **「权限使用理由」不用接口写**，AGC 从包内 `module.json5` 的 `reason` 读取并自动填充。
3. 视频规格（官方）：`.mov` / `.mp4`，编码 H.264，≤500MB。

> 测试发布链路同样支持该字段，走 `PUT /api/publish/v2/test/app/version`。

**当前实例状态（2026-11-11 复核，草稿 versionCode=3 / 0.1.1）**：

| 权限 | videoObjectId |
|---|---|
| `ohos.permission.MICROPHONE` | 空（敏感权限，不需要视频） |
| `ohos.permission.CUSTOMIZE_SAVE_BUTTON` | `CN/2026110917/1794245664814-d8c366c8-d080-4b17-a47c-b814484aadf8.mp4` |
| `ohos.permission.KEEP_BACKGROUND_RUNNING` | 空 |

这个 objectId 值得记下来——视频丢了也能直接回填，不用重新上传。

### 8.5 版本级与提交（`POST /api/publish/v3/app-submit`）

| 参数 | 含义 | 备注 |
|---|---|---|
| `releaseType`（Query） | 1 全网 / 7 企业非公开 | |
| `releasePhase`（Query） | 0 全网 / 3 分阶段 | |
| `releaseTime` | 定时上架 | `yyyy-MM-ddTHH:mm:ssZZ`，不带则审核通过立即上架 |
| `remark` | 提审备注 | 10–300 字 |
| `phased` | 分阶段发布设置 | 对象 |

**`app-submit` 不能指定 packageId**——只能提交当前草稿。这一点很重要：
草稿里的包是「最近一次绑定的那个」，不是「你手上这个文件」。

### 8.6 只能在网页做的

| 项 | 原因 |
|---|---|
| 团队成员增删改 | 只有查询角色接口 |
| 受限 ACL 权限申请 | 无接口，需 3 工作日审批 |
| 内容分级问卷 | 有「申请年龄分级」接口，但问卷是动态题目，纯 API 未验证 |
| 证书指纹绑定（开放能力） | 仅 OAuth 客户端可调 |
| 实时数据看板 | 只有 T+1 报表导出 |

### 8.7 对这个项目的结论

1. **「包文件名唯一」是给人核对的，不是给 API 用的。** `app-submit` 提交当前草稿，
   AGC 不认你传的文件名。它的价值是：网页上肉眼确认「草稿里是不是我刚传的那个包」。
   所以文件名必须带时间戳（现在已满足：`app-lr-beta-261110-012725-signed.app`）。
2. **API 上传不会碰版本说明。** 传完包、网页上忘了改 `newFeatures`，就会带着上一次的
   说明提交。这是纯人工流程下最容易犯的错，值得写进检查清单。
3. **如果要把版本说明也自动化**，唯一需要的就是 `PUT app-language-info`
   带 `{lang, newFeatures}` 两个字段，改动极小、可幂等重跑，适合塞进传包脚本的可选参数。
   但要注意它会**立刻覆盖草稿**，没有草稿态。
4. **其余应用级字段一次配好长期不动**，没必要进流水线；年龄分级、备案信息这类还得人工过审。

### 8.8 未验证

- `POST /api/publish/v3/version/brief-info/list`：接口存在（不再 404），但报
  `204144641 one of packageName and appId must be not empty`，说明参数要放 body / 用
  `packageName`，本次传 `{appId}` 未被接受。要拉版本列表需再试。
- `PUT /api/publish/v3/app-info` 未实跑（会真改线上应用信息，只在必要时做）。
  字段可写性来自官方文档标注，不是实测。
