# 一致性证据与口径

本文记录 moonbit-aztec 0.2.4 实际验证了什么、没验证什么，以及如何复现。对拍数字与
`docs/zxing_report.json` 为 2026-12-24 在本仓库上的运行结果（0.2.3 新增 F 组反色外部
读回与 G 组满层容量边界对拍、3 项单元测试；并修复 `from_ascii` 对代理对字符的越界
panic），2026-12-27 在 `moonc v1.0.0-rc3+59b6157b9` 上原样复跑通过、结果逐字节未变。
0.2.4 升级验收要求工具链至 `moonc >= 1.0.0-rc3`（本地与 CI 均为
`moon 0.1.20261218` / `moonc v1.0.0-rc3+59b6157b9`），消除该版本新增的
`pub_struct_all_private` 告警后全目标 `check --deny-warn` 零告警通过；库逻辑与公开 API
未变，单元测试仍为 29 项，CI 执行后端与平台覆盖扩大（见第 6 节）。

## 0. 目标标准与行为覆盖（ISO/IEC 24778:2024）

**目标标准版本：ISO/IEC 24778:2024（第二版，2024-04-09 发布，替代 ISO/IEC 24778:2008
第一版）**。换代变化（前言）：固定模式损伤 FPD 改为连续分级；删除 print growth 独立
分级并引用 ISO/IEC 15415。本库是**模块矩阵层**（sans-IO）的编码器 + 解码器，下表按
2024 版条款 4.2 的「固有（Inherent）/ 可选（Optional）」分类与 4.1 基本特性逐项给出交付范围。

| 条款 / 行为 | 2024 版类别 | 本库状态 | 说明 |
| --- | --- | --- | --- |
| 4.1 a–d、f、g 基本特性、5–7 符号结构与编解码 | 基本 | ✅ | 全部 8 位值（默认 ECI 3）、FNC1/ECI 的 FLG 转义、compact 1–4 / full 1–32（15×15–151×151）、模式消息、数据层、参考网格、RS 纠错、方向无关（4.1 g）。FLG(0)/ECI 的传输协议后处理见第 16 行 |
| 4.1 d) 推荐纠错级下的数据容量 | 基本 | ✅ | 推荐级（`min_ecc_percent(23)`）实测：最小 15×15 容纳 13 数字 / 12 字母 / 6 字节；最大 151×151（full 32 层）自动选层容纳 1914 随机字节并被 zxing-cpp 读回一致（G 组） |
| 4.1 e) 纠错可选 5–95%，最少 3 个校验码字 | 基本 | ✅ | 标准 5–95% 内每个整数比例均可选且校验码字恒 ≥ 3（单测逐值验证）；API 兼容 ZXing 另接受 0..99（0–4 与 96–99 为扩展输入）；`min_ecc_percent` 用 ZXing 目标公式 `高层比特数*pct/100 + 11`（默认 33），非 ISO 推荐式“符号容量 23% + 3 码字”的逐字公式（单测 `enforces ISO minimum of 3 error-correction codewords` 与 `standard 5..95 percent selection...`） |
| 4.2 a) 反射率反转（Reflectance Reversal） | 固有 | ✅ | `decode` 自动尝试正常与逐位反色两种极性；`inverted()` 报告是否反色；单测覆盖 16 种方向组合，**F 组外部对拍 28/28**（zxing-cpp 以 `is_pure=False` 读回反色图字节一致） |
| 4.2 b) 镜像图像（Mirror Image） | 固有 | ✅ | `decode` 自动尝试原图与水平镜像 × 4 个 90° 旋转；`mirrored()` 报告是否镜像；单测覆盖 8 种 dihedral 取向，**D 组外部对拍 2/2** |
| compact / full 自动区分 | 基本 | ✅ | 解码对两种模式消息环都假设并校验尺寸一致性 |
| 4.2 c) Extended Channel Interpretation | 可选 | ⚠️ 部分 | 编解码 ECI 0..999999 设计符（编码器写在载荷前，解码器支持流中任意位置）；文本转换只对默认 / 1 / 3 / 26 做字符集解释，其余 `text()` 逐字节 Latin-1 回退、`bytes()` 保留原始字节 |
| 4.2 d) Structured Append | 可选 | ❌ | 未实现，不在 0.2.x 交付范围 |
| 4.2 e) Reader Initialization Symbols | 可选 | ❌ | 未实现，不在 0.2.x 交付范围 |
| 4.2 f) Aztec Runes（Annex A，规范性附录） | 可选 | ❌ | 未实现，不在 0.2.x 交付范围 |
| 14.4.4 方向与镜像判定、14.4.5 模式消息、14.5 数据消息、14.6 数据字解释 | 参考解码算法（矩阵层） | ✅ | 在模块矩阵边界实现；见正文测试与对拍 |
| 14.2 候选符号发现、14.3 bullseye 图像处理、14.4.1–14.4.3 中心映射/采样/视频符号 | 参考解码算法（图像层） | ❌ | 依赖图像前端，调用方负责采样成方阵；非本库范围 |
| 13.1 人可读文本、15 符号质量（FPD/AN/未用纠错/print growth/grid non-uniformity） | 用户指南 / 质量评定 | ❌ | 非本库范围 |
| 16.2 / 16.3 传输数据中的 FNC1 / ECI 处理 | 输出约定 | ⚠️ 部分 | 返回原始字节（FNC1 保留为 0x1D）、文本、ECI 列表；不按 AIM 协议剥离字节流中的 FNC1，Structured Append 的 +6 修饰符未实现 |
| 16.4 符号标识符 | 输出约定 | ✅ | `symbology_identifier()` 返回 `]z0` 默认、`]z1` 首字节 FNC1（GS1）、`]z2` 1 字母/2 数字 AIM 指示符后的 FNC1；E 组与 zxing-cpp 28/28 一致，`]z2` 由白盒单测覆盖（本库编码器不产生 AIM 情形） |

## 1. 口径

- **标准**：ISO/IEC 24778:2024（Aztec Code，第二版）。仓库不内含标准原文；实现依据
  公开的格式描述、2024 版公开预览（含 4.1、4.2 条款原文）以及 ZXing / zxing-cpp 的
  算法参考（见 NOTICE）。逐项覆盖见第 0 节。
- **外部基准**：zxing-cpp 3.2.2（pip `zxing-cpp`，随附的 Python 绑定）。
- **不存在官方的「Aztec 一致性测试套件」**，因此本仓库的一致性证据分四层：
  同仓库第二实现的 RS 校验、单元测试与黄金向量、与外部实现 zxing-cpp 的双向
  对拍（含镜像、反色与满层容量），以及显式的「未覆盖」清单。

## 2. 第二实现校验：Reed-Solomon

`scripts/rs_reference.py` 是用 Python 另写的一条独立代码路径（同一作者、同一
仓库，不共享 MoonBit 代码），作用只是防止实现与自己的测试互相拟合；它**不是**
第三方独立实现，因此不作为外部权威证据。RS 的外部证据在第 4 节：zxing-cpp 能
读回我方符号，且黄金矩阵与 zxing-cpp 逐模块一致。

`src/aztec/rs_wbtest.mbt` 把编码后的校验字节钉在该脚本的输出上，覆盖全部五个域
（CI 运行 `python3 scripts/rs_reference.py --check`，逐条核对下列向量仍原样出现在
测试文件里）：

```text
w=4  ec=5  -> [1, 2, 3, 13, 11, 15, 12, 11]
w=6  ec=5  -> [1, 2, 3, 54, 31, 27, 22, 42]
w=8  ec=5  -> [1, 2, 3, 53, 46, 95, 0, 75]
w=10 ec=5  -> [1, 2, 3, 781, 14, 843, 606, 302]
w=12 ec=5  -> [1, 2, 3, 3079, 3895, 3865, 2432, 1517]
w=8  ec=10 -> [31, 0, 255, 17, 200, 109, 49, 149, 137, 235, 203, 18, 64, 148, 94]
```

解码正确性用确定性 LCG 注入错误验证：每个域固定一个纠错字数（`w=4/6/8/10/12`
对应 `ec=5/7/10/16/24`），在 `0..floor(ec/2)` 每一档、每档 6 个种子下精确还原并
报告正确纠错数；另有一个 `w=6, ec=5` 的 6 错误样本，超出唯一译码半径，必须抛出
`UncorrectableError`。

## 3. 单元测试（`moon test --target wasm` 与 `--target js`：均为 29/29）

| 文件 | 关注点 |
| --- | --- |
| `rs_wbtest.mbt` | RS 校验向量、纠错半径内恢复、超界拒绝（3 项） |
| `encode_test.mbt` | 黄金矩阵/指纹、选层阶梯、强制层数、参数与容量拒绝、全模式往返、二进制 0x00–0xFF、ECI、GS1（含 `]z1`）、ECC 比例、校验码字至少 3 个（4.1 e，含 ecc 0 边界）、5–95 全区间逐值可选与 `min_ecc_percent(23)` 下 1914 字节满层往返、2200 字节满层往返、静区渲染、SVG 输出（属性引号与静区偏移） |
| `decode_test.mbt` | zxing-cpp 黄金矩阵（含 `]z0`）、四方向旋转、镜像 × 旋转、全部 16 种方向组合（2 极性 × 2 镜像 × 4 旋转）的文本与 `mirrored()` / `inverted()` / `rotations()` 断言、翻模块后的纠错计数、非法矩阵/模式环破坏/11×11 与 13×13 过小奇数矩阵拒绝（不 panic）、矩阵 ASCII 往返与越界、`from_ascii` 对代理对 emoji / 首尾空格 / 未知字符的拒绝（抛 `InvalidSymbolFormat` 不 panic）、极端渲染参数夹取 |
| `decode_wbtest.mbt` | 16.4 符号标识符修饰符规则（`]z0` / `]z1` / `]z2`、非指示符位置 FNC1 与首字节优先） |

其中四个黄金符号：

| 载荷 | 符号 | 元数据 | 锚点 |
| --- | --- | --- | --- |
| `HELLO-123` | 15×15 | compact, 1 层, 9 码字 | 与 zxing-cpp 逐模块一致（内嵌全文） |
| `Hello World! 123 #?` | 19×19 | compact, 2 层, 20 码字 | 与 zxing-cpp 逐模块一致（内嵌全文） |
| `A`×300 | 53×53 | full, 9 层, 150 码字, 10 位码字 | 指纹 47740，与 zxing-cpp 一致 |
| `A`×1600 | 113×113 | full, 23 层, 667 码字, 12 位码字 | 指纹 52816，与 zxing-cpp 一致 |

（指纹 = 对矩阵逐行把 `#`/`.` 视为 1/0 的 `h = (h*131 + bit) mod 65521`。）

此外，仓库内 `examples/quickstart/` 是独立可运行的库消费示例（CI 在 js 与 wasm 两个
目标上实际执行并核对输出）；CLI（`cmd/main`）在 CI 中做 `encode` / `info` / `decode` /
`--format` / 非法参数 / 代理对矩阵文本等冒烟与退出码断言。

## 4. 双向跨实现对拍（`scripts/verify_zxing.py`）

| 检查 | 结果 |
| --- | --- |
| A. 我方编码 → 渲染为图像（静区 3、4 像素/模块，`is_pure=True`）→ zxing-cpp 解码，字节一致 | **28 / 28** |
| B. zxing-cpp `create_barcode(..., Aztec)` → 从其 SVG 解析矩阵 → 我方解码，字节一致 | **28 / 28** |
| 文本载荷的 `text()` 与原文完全一致（含 CRLF、UTF-8、emoji） | **24 / 24** |
| C. 默认选项的 18 条文本语料中矩阵逐模块一致 / 符号尺寸一致 | 7 / 18、15 / 18 |
| D. 水平镜像矩阵（`is_pure=True`）：我方 `decode` 识别（`mirrored=true`）且 zxing-cpp 读回字节一致 | **2 / 2** |
| E. 符号标识符（16.4）：我方 `symbology_identifier()` 与 zxing-cpp 读回值逐条一致 | **28 / 28** |
| F. 反色矩阵（4.2 a 固有行为）：我方 `inverted=true` 且字节一致，且 zxing-cpp `is_pure=False` 读回字节一致 | **28 / 28** |
| G. 满层 32（151×151）容量边界双方读回一致：2200 B（`--ecc 0 --layers 32`）+ 1914 B（`--ecc 23` 自动选层，ISO 4.1 d 参考字节容量） | **2 / 2** |

语料（28 条）：8 条 ASCII 文本（单字符、短句、URL、JSON、全部可打印标点、CRLF、
数字与成对 PUNCT）；3 条 UTF-8（中文、emoji、混合，均自动带 ECI 26）；3 条原始
字节（含全部 0x00–0xFF）；1 条 GS1 `(01)01234567890128`；6 条选项（`--ecc
0/10/50`、`--layers -2/4/23`）；7 条随机 ASCII（6–520 字节）。

补充事实（均为本次运行实测）：

- GS1：我方 `--gs1` 编码 `0101234567890128` 与 zxing-cpp `create_barcode("(01)01234567890128", gs1=True)`
  的矩阵逐模块一致（19×19，compact-2，14 个数据码字）；zxing-cpp 读回我方符号时报告
  `ContentType.GS1`、符号标识 `]z1`、文本 `(01)01234567890128` 与载荷字节 `0101234567890128`。
  GS1 用例带 `--gs1` 选项，因此不计入「默认参数」的 C 组 18 条。
- 非 ASCII 文本：`encode_text("你好，世界")` 的矩阵与 zxing-cpp 逐模块一致（带 ECI 26，
  19×19，compact-2，26 个数据码字），属于 C 组 7 条逐模块一致之一。
- 二进制载荷：zxing-cpp 写原始字节时会自行加 ECI 899；我方不加 ECI 直接编码原始
  0–255 字节流。互相对方可解，但这不是逐位一致的场景（见下节）。
- 大符号与容量上界：G 组在 CI 中固定执行两个 151×151 满层用例——2200 字节（`0x00..0xFF`
  循环 8 次加前 152 字节，`--ecc 0 --layers 32`，1298 个数据码字）和 1914 个确定性随机
  字节（`--ecc 23` 自动选层）。两个符号都被本库 `decode` 与 zxing-cpp（`is_pure=False`）
  逐字节读回。32 层在所有载荷类型与所有纠错百分比组合下的最大容量未做数学上的穷尽搜索。
- 镜像（D 组）与反色（F 组）：镜像矩阵的读取在 `is_pure=True` 下双方均通过。反色方面，
  zxing-cpp 3.2.2 的 `read_barcodes(..., is_pure=True)`（纯符号采样模式）不做极性反转
  自动判别（反色图 0/28 读出），而通用读取模式 `read_barcodes(..., is_pure=False)` 支持
  反色自动判别：在白色静区（4 模块）包裹的 4 像素/模块灰度图上，28 条语料的反色版本被
  zxing-cpp **28/28** 读回且字节完全一致；我方 `decode` 在全部 28 条反色矩阵上报告
  `inverted=true`、`mirrored=false` 且字节一致。因此 4.2 a 与 4.2 b 两项固有行为均具备
  可复现的外部对拍证据，反色对拍已固化进 CI 与 `docs/zxing_report.json`。
- 符号标识符（E 组，标准 16.4）：28 条符号的 `symbology_identifier()` 与 zxing-cpp
  读回值逐条一致（27 条 `]z0`，1 条 GS1 `]z1`）；AIM `]z2` 判定只有白盒单测，因为
  本库编码器的 ECI/FNC1 只写在载荷开头，不生成 AIM 指示符情形。

## 5. 不一致、未覆盖与已知边界

**矩阵并非总是逐位一致。** 18 条默认选项的文本语料里 7 条逐模块一致、15 条尺寸
一致，其余 3 条符号尺寸不同。逐模块一致的 7 条是 `ascii/single`、`ascii/hello`、
`ascii/hello-world`、`ascii/crlf`、`ascii/digit-pairs`、`unicode/cjk`、`random/ascii-6`；
尺寸不同的 3 条是 `random/ascii-55`（我方 27×27，zxing-cpp 31×31）、`random/ascii-120`
（41×41 vs 45×45）、`random/ascii-260`（57×57 vs 61×61）。即使是同尺寸的用例，模式
序列也可以不同：例如 URL 例两边都是 compact-3（23×23），我方 30 个数据码字，
zxing-cpp 31 个。二者都产生合法且可被对方解码的符号，但逐位一致不能作为普遍承诺。

**已知未实现 / 未验证：**

- 图像层：符号定位、旋转角估计、透视 / 光照校正、阈值二值化均不在本库内；对拍脚本
  只把**无噪声、轴对齐的渲染图**交给 zxing-cpp（A/D 用 `is_pure=True`，F/G 用 `is_pure=False`），
  不代表能处理实拍图。
- 标准 4.2 的可选特性中，Structured Append（d）、Reader Initialization Symbols（e）、
  Aztec Runes（f，Annex A；11×11 单字节符号，模式消息做了 XOR 掩码）未实现，
  不在 0.2.x 交付范围；ECI（c）只部分实现（设计符完整，字符集转码限默认/1/3/26）。
- ECI 与 FNC1 传输后处理：解码器接受任意合法 ECI 设计符（`FLG(n)` 的 1–6 位十进制），
  但只有默认（无 ECI）、ECI 1/3（ISO-8859-1）与 ECI 26（UTF-8，lossy）有对应文本转换；
  其余 ECI（包括 27/170）的 `text()` 统一回退为逐字节 Latin-1，`bytes()` 与 `eci_values()`
  保持精确。FNC1 保留为字节 0x1D 留在 `bytes()` / `text()` 中，不按 16.2 协议剥离或区分
  首位/数据位位置（位置修饰符仅用于 `symbology_identifier()`）。编码器不做字符集转码，
  且编码器的 ECI / FNC1 只写在载荷开头（解码器支持流中任意位置的 FLG(n)）。
- 纠错百分比参数：`min_ecc_percent` 是 ZXing 兼容的“最小目标纠错位百分比”参数（相对
  高层比特流计算并加 11 位），接受 0..99（含标准 5–95 全部值，另含 0–4、96–99 扩展值），
  不是按 ISO 4.1 e 推荐式“符号容量百分比 + 3 码字”直接换算；最低 3 个校验码字在所有
  强制/自动选层路径均强制保证。
- 纠错能力只在单元测试里以确定性的单比特/符号翻转抽查；未做大规模随机噪声 / 擦除信道
  统计（审查时另做过临时模糊抽查：1280 个变异矩阵在 js/wasm 上无意外 panic、成功解码的
  1170 例均还原原载荷；该一次性模糊测试未作为固定脚本入库）。
- 极端容量：G 组覆盖 2200 字节（ecc 0）与 1914 字节（ecc 23）两个 32 层点，正式语料还覆盖
  `A`×1600（full 23 层），但 32 层容量上界未做穷尽搜索。
- 方向与矩阵输入：矩阵层覆盖 8 种 dihedral 取向（4 个 90° 旋转 × 原图/镜像）与 2 种极性，
  不处理非 90° 任意角度、透视、局部畸变或非均匀光照；`Matrix::from_ascii` 只接受
  `#`/`1`/`X`/`x` 与 `.`/`0`（空格与其它字符报 `InvalidSymbolFormat`）。

## 6. 复现

```bash
moon fmt --check
moon check --target all --deny-warn
moon build --target all
moon test --target wasm
moon test --target js
moon test --target wasm-gc
moon test --target native
moon test --target wasm --release
moon test --target js --release
moon run --target js examples/quickstart
python3 scripts/rs_reference.py --check
python3 -m pip install zxing-cpp==3.2.2 numpy
python3 scripts/verify_zxing.py --report docs/zxing_report.json
```

CI（`.github/workflows/ci.yml`）包含两个任务：
- 主任务 `test`（`ubuntu-latest`，`moonc >= 1.0.0-rc3` 最新工具链）：执行上述格式、全目标
  `check --deny-warn`、四目标构建、6 组单测（wasm / js / wasm-gc / native 的 debug 与
  wasm / js 的 release，每组 29 项）、quickstart 示例（js / wasm）、zxing-cpp 对拍（经
  `moon build --target js` 产物调用 CLI），以及 CLI 冒烟断言（格式、JSON、SVG、非法 ECI、
  非法 `info --format`、无子命令、代理对 `--ascii` 均检查非零退出码与受控错误文本）。
- 跨平台任务 `portable`：`ubuntu-latest` / `macos-latest` / `windows-latest` 三平台分别
  跑 `moon version --all`、`moon check --target all --deny-warn` 与 `moon test --target js`。
  注：Windows 本机若无 C 编译器，`moon build --target all` 中的 native 链接步骤需有 cc；
  本库四目标的类型检查、wasm/wasm-gc/js 测试与示例运行均不依赖 C 编译器。
