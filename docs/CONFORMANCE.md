# 一致性证据与口径

本文记录 moonbit-aztec 0.2.2 实际验证了什么、没验证什么，以及如何复现。数字与
`docs/zxing_report.json` 均为 2026-12-21 在本仓库上的运行结果（A–C 与 2026-12-18
相同；0.2.1 补上 4.1 e 最少 3 校验码字；0.2.2 新增 E 组符号标识符对拍，并修复
11×11 / 13×13 过小矩阵的越界 panic）。

## 0. 目标标准与行为覆盖（ISO/IEC 24778:2024）

**目标标准版本：ISO/IEC 24778:2024（第二版，2024-04-09 发布，替代 ISO/IEC 24778:2008
第一版）**。换代变化（前言）：固定模式损伤 FPD 改为连续分级；删除 print growth 独立
分级并引用 ISO/IEC 15415。本库是**模块矩阵层**（sans-IO）的编码器 + 解码器，下表按
2024 版条款 4.2 的「固有（Inherent）/ 可选（Optional）」分类逐项给出交付范围。

| 条款 / 行为 | 2024 版类别 | 本库状态 | 说明 |
| --- | --- | --- | --- |
| 4.1 基本特性、5–7 符号结构与编解码 | 基本 | ✅ | 全部 8 位值（默认 ECI 3）、FNC1、ECI；compact 1–4 / full 1–32；模式消息、数据层、参考网格、RS 纠错、最小 15×15 / 最大 151×151 |
| 4.1 e) 纠错可选 5–95%，最少 3 个校验码字 | 基本 | ✅ | 选项接受 0..99（标准 5–95% 超集，默认 33）；`encode_with` 在强制与自动选层时均保证校验码字数 ≥ 3，装不下返回 `DataTooLarge` 或自动升层；单测 `enforces ISO minimum of 3 error-correction codewords` |
| 4.2 a) 反射率反转（Reflectance Reversal） | 固有 | ✅ | `decode` 自动尝试正常与逐位反色两种极性；`inverted()` 报告是否反色；单测覆盖反色、反色+旋转、反色+镜像 |
| 4.2 b) 镜像图像（Mirror Image） | 固有 | ✅ | `decode` 自动尝试原图与水平镜像 × 4 个 90° 旋转；`mirrored()` 报告是否镜像；单测覆盖 8 种 dihedral 取向，D 组与 zxing-cpp 双向核对 |
| 4.1 g) 方向无关 | 固有 | ✅ | 4 个 90° 旋转自动判定 |
| compact / full 自动区分 | 基本 | ✅ | 解码对两种模式消息环都假设并校验尺寸一致性 |
| 4.2 c) Extended Channel Interpretation | 可选 | ⚠️ 部分 | 编解码 ECI 0..999999 设计符（编码器写在载荷前，解码器支持流中任意位置）；文本转换只对默认 / 1 / 3 / 26 做字符集解释，其余保留原始字节 |
| 4.2 d) Structured Append | 可选 | ❌ | 未实现，不在 0.2.x 交付范围 |
| 4.2 e) Reader Initialization Symbols | 可选 | ❌ | 未实现，不在 0.2.x 交付范围 |
| 4.2 f) Aztec Runes（Annex A，规范性附录） | 可选 | ❌ | 未实现，不在 0.2.x 交付范围 |
| 14.4.4 方向与镜像判定、14.4.5 模式消息、14.5 数据消息、14.6 数据字解释 | 参考解码算法（矩阵层） | ✅ | 在模块矩阵边界实现；见正文测试与对拍 |
| 14.2 候选符号发现、14.3 bullseye 图像处理、14.4.1–14.4.3 中心映射/采样/视频符号 | 参考解码算法（图像层） | ❌ | 依赖图像前端，调用方负责采样成方阵；非本库范围 |
| 13.1 人可读文本、15 符号质量（FPD/AN/未用纠错/print growth/grid non-uniformity） | 用户指南 / 质量评定 | ❌ | 非本库范围 |
| 16 传输数据 | 输出约定 | ⚠️ 部分 | 返回原始字节（FNC1 保留为 0x1D）、文本、ECI 列表；16.4 符号标识符完整实现（见下一行）；不按 AIM 协议剥离字节流中的 FNC1，Structured Append 的 +6 修饰符未实现 |
| 16.4 符号标识符 | 输出约定 | ✅ | `symbology_identifier()` 返回 `]z0` 默认、`]z1` 首字节 FNC1（GS1）、`]z2` 1 字母/2 数字 AIM 指示符后的 FNC1；E 组与 zxing-cpp 28/28 一致，`]z2` 由白盒单测覆盖（本库编码器不产生 AIM 情形） |

## 1. 口径

- **标准**：ISO/IEC 24778:2024（Aztec Code，第二版）。仓库不内含标准原文；实现依据
  公开的格式描述、2024 版公开目录与摘要（含 4.2 条款原文）以及 ZXing / zxing-cpp 的
  算法参考（见 NOTICE）。逐项覆盖见第 0 节。
- **外部基准**：zxing-cpp 3.2.2（pip `zxing-cpp`，随附的 Python 绑定）。
- **不存在官方的「Aztec 一致性测试套件」**，因此本仓库的一致性证据分四层：
  同仓库第二实现的 RS 校验、单元测试与黄金向量、与外部实现 zxing-cpp 的双向
  对拍，以及显式的「未覆盖」清单。

## 2. 第二实现校验：Reed-Solomon

`scripts/rs_reference.py` 是用 Python 另写的一条独立代码路径（同一作者、同一
仓库，不共享 MoonBit 代码），作用只是防止实现与自己的测试互相拟合；它**不是**
第三方独立实现，因此不作为外部权威证据。RS 的外部证据在第 4 节：zxing-cpp 能
读回我方符号，且黄金矩阵与 zxing-cpp 逐模块一致。

`src/aztec/rs_wbtest.mbt` 把编码后的校验字节钉在该脚本的输出上，覆盖全部五个域
（CI 运行 `python scripts/rs_reference.py --check`，逐条核对下列向量仍原样出现在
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

## 3. 单元测试（`moon test --target wasm` 与 `--target js`：均为 26/26）

| 文件 | 关注点 |
| --- | --- |
| `rs_wbtest.mbt` | RS 校验向量、纠错半径内恢复、超界拒绝 |
| `encode_test.mbt` | 黄金矩阵/指纹、选层阶梯、强制层数、参数与容量拒绝、全模式往返、二进制 0x00–0xFF、ECI、GS1（含 `]z1`）、ECC 比例、校验码字至少 3 个（4.1 e，含 ecc 0 边界）、2200 字节 full 32 层（151×151）往返、静区渲染、SVG 输出（属性引号与静区偏移） |
| `decode_test.mbt` | zxing-cpp 黄金矩阵（含 `]z0`）、四方向旋转、全部 16 种方向组合（2 极性 × 2 镜像 × 4 旋转）的文本与 `mirrored()` / `inverted()` / `rotations()` 断言、翻模块后的纠错计数、非法矩阵/模式环破坏/11×11 与 13×13 过小奇数矩阵拒绝（不 panic）、矩阵 ASCII 往返与越界 |
| `decode_wbtest.mbt` | 16.4 符号标识符修饰符规则（`]z0` / `]z1` / `]z2`、非指示符位置 FNC1 与首字节优先） |

其中四个黄金符号：

| 载荷 | 符号 | 元数据 | 锚点 |
| --- | --- | --- | --- |
| `HELLO-123` | 15×15 | compact, 1 层, 9 码字 | 与 zxing-cpp 逐模块一致（内嵌全文） |
| `Hello World! 123 #?` | 19×19 | compact, 2 层, 20 码字 | 与 zxing-cpp 逐模块一致（内嵌全文） |
| `A`×300 | 53×53 | full, 9 层, 150 码字, 10 位码字 | 指纹 47740，与 zxing-cpp 一致 |
| `A`×1600 | 113×113 | full, 23 层, 667 码字, 12 位码字 | 指纹 52816，与 zxing-cpp 一致 |

（指纹 = 对矩阵逐行把 `#`/`.` 视为 1/0 的 `h = (h*131 + bit) mod 65521`。）

## 4. 双向跨实现对拍（`scripts/verify_zxing.py`）

| 检查 | 结果 |
| --- | --- |
| A. 我方编码 → 渲染为图像（静区 3、4 像素/模块）→ zxing-cpp `read_barcodes(is_pure=True)`，字节一致 | **28 / 28** |
| B. zxing-cpp `create_barcode(..., Aztec)` → 从其 SVG 解析矩阵 → 我方解码，字节一致 | **28 / 28** |
| 文本载荷的 `text()` 与原文完全一致（含 CRLF、UTF-8、emoji） | **24 / 24** |
| C. 默认选项的 18 条文本语料中矩阵逐模块一致 | 7 / 18 |
| 其中符号尺寸一致 | 15 / 18 |
| D. 水平镜像矩阵：我方 `decode` 识别（`mirrored=true`）且 zxing-cpp 读回字节一致 | **2 / 2** |
| E. 符号标识符（16.4）：我方 `symbology_identifier()` 与 zxing-cpp 读回值逐条一致 | **28 / 28** |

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
- 大符号：2200 字节的确定性载荷（`0x00..0xFF` 循环 8 次再加前 152 字节）以
  `--ecc 0 --layers 32` 编码得到 151×151、full 32 层、1298 个数据码字；zxing-cpp
  读回的字节完全一致，本库 `decode` 也还原一致。另有 256 个单字节载荷与 200 条
  控制/标点/高位字节混合串做过双向抽查，均无失败（一次性脚本，不在 CI 语料内）。
- 镜像（D 组，标准 4.2 b 固有行为）：取 `HELLO-123` 与 `Hello World! 123 #?` 两个
  我方符号，按行水平翻转后交给我方 `decode` 与 zxing-cpp：我方解码文本一致且
  `mirrored=true rotated=0 inverted=false`（2/2），zxing-cpp 读回字节一致（2/2）。
  八种 dihedral 取向（原图/镜像 × 4 旋转）由 `decode_test.mbt` 逐项覆盖。
- 反射率反转（标准 4.2 a 固有行为）：由 `decode_test.mbt` 覆盖（反色、反色+旋转、
  反色+镜像均还原且 `inverted=true`）。zxing-cpp 3.2.2 的 `read_barcodes` 在本脚本的
  二值数组渲染下不读反色图，因此**没有**该项的外部对拍数字，不宣称外部验证。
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
  只把**无噪声、轴对齐的渲染图**交给 zxing-cpp（`is_pure=True`），不代表能处理实拍图。
- 标准 4.2 的可选特性中，Structured Append（d）、Reader Initialization Symbols（e）、
  Aztec Runes（f，Annex A；11×11 单字节符号，模式消息做了 XOR 掩码）未实现，
  不在 0.2.x 交付范围；ECI（c）只部分实现（设计符完整，字符集转码限默认/1/3/26）。
- ECI：解码器接受任意合法 ECI 设计符（`FLG(n)` 的 1–6 位十进制），但只有默认
  （无 ECI）、ECI 1/3（ISO-8859-1）与 ECI 26（UTF-8，lossy）有对应文本转换；
  其余 ECI（包括 27/170）的 `text()` 统一回退为逐字节 Latin-1，不按声明字符集
  转码，`bytes()` 与 `eci_values()` 保持精确。编码器不做字符集转码。
- 纠错能力只在单元测试里以确定性的单比特/符号翻转抽查（如 15×15 的角点翻转）；
  未做大规模随机噪声 / 擦除信道统计。
- 极端容量：正式语料覆盖到 `A`×1600（full 23 层）；另有上文 2200 字节 full 32 层
  的对拍实测（151×151），但 32 层容量上界未做穷尽搜索。
- 方向：矩阵层覆盖 8 种 dihedral 取向（4 个 90° 旋转 × 原图/镜像）与 2 种极性
  （正常/反色），共 16 种假设；不处理非 90° 任意角度、透视、局部畸变或非均匀光照。

## 6. 复现

```bash
moon check --deny-warn
moon check --target all
moon test --target wasm
moon test --target js
python scripts/rs_reference.py --check
python -m pip install zxing-cpp==3.2.2 numpy
python scripts/verify_zxing.py --report docs/zxing_report.json
```

CI（`.github/workflows/ci.yml`）在 Ubuntu + Node 上执行同一组命令（`verify_zxing.py`
通过 `moon build --target js` 产物调用 CLI）。
