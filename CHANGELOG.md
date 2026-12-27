# Changelog

## 0.2.4 — 2026-12-27

面向 12 月月度验收（验收要求 `moonc >= 1.0.0-rc3`，快照时间 2026-12-31 23:59）的工程与
CI 加固版本；编码/解码算法与公开 API 行为不变，`pkg.generated.mbti` 公开签名无变化。

- **适配 `moonc v1.0.0-rc3`**：本地与 CI 工具链升级到 `moon 0.1.20261218` /
  `moonc v1.0.0-rc3+59b6157b9`。对该版本新增的 `[0102] pub_struct_all_private` 告警，
  在 4 个全私有字段的公开句柄类型（`Matrix` / `EncodeOptions` / `AztecCode` /
  `DecodeResult`）上显式标注 `#warnings("-pub_struct_all_private")` 并附注释说明
  （保留封装、不采用会改变可见性的编译器建议写法），使 `moon check --target all
  --deny-warn` 恢复零告警通过；同步 `moon info` 生成头格式。
- **CI 加严并扩后端**：Ubuntu 主任务开启 `moon check --target all --deny-warn`；单测在
  原有 wasm / js debug 之外增加 `wasm-gc` 与 `native` 目标 debug 测试，以及 wasm / js 的
  `--release` 模式测试（29 项测试在每个目标均 29/29）。新增 `portable` 三平台矩阵任务
  （`ubuntu-latest` / `macos-latest` / `windows-latest`），使用钉住 SHA 的
  `moonbit-community/setup-moonbit` 跑 `check --target all --deny-warn` 与 js 单测。
- **文档**：README / README.mbt.md / DEVELOPMENT / CONFORMANCE 写明 `moonc >= 1.0.0-rc3`
  要求与实际验证版本，更新测试后端与平台矩阵说明，保持与 CI 实际步骤一致。

## 0.2.3 — 2026-12-24

- **修复 `Matrix::from_ascii` 边界与输入契约**：
  - 此前代理对字符（如 emoji）使 `String::length()`（UTF-16 码元数）大于 `to_array()`
    码点数，在行宽检查通过后在 `row[x]` 触发越界 panic（绕过 `AztecError` 与 CLI 的
    `try/catch`）。现统一按 `to_array()` 的码点数校验与索引，任何畸形输入只抛
    `InvalidSymbolFormat`；
  - 明确字符集：暗模块 `#`/`1`/`X`/`x`、亮模块 `.`/`0`（忽略空行与 CRLF 的 `\r`），
    不再 trim 非空行首尾空格，空格与任何未知字符显式报错，不再静默当成亮色。
- **渲染参数溢出保护**：`to_ascii` 的 `border` 与 `to_svg` 的 `quiet_zone` 夹取到
  `0..1024`，`to_svg` 的 `scale` 夹取到 `1..1000`，消除 `Int32` 尺寸溢出。
- **CLI 行为收紧**：无子命令退出码改为 1（`help` 仍为 0）；`info --format json` 输出与
  `encode --format json` 一致的 JSON，`info` 传 `svg` 等非法格式报错退出 1。新增 CI 冒烟
  断言（含代理对 `--ascii` 输入必须受控输出 `ok=0` 且退出码 1）。
- **证据与对拍增强**：`verify_zxing.py` 新增 **F 组**（反色矩阵我方识别 `inverted=true`
  且 zxing-cpp 以 `is_pure=False` 外部读回 **28/28**，修正此前把 `is_pure=True` 限制写成
  “zxing-cpp 不读反色图”的表述）与 **G 组**（151×151 满层容量边界 2200B `--ecc 0
  --layers 32` 与 1914B `--ecc 23` 双方读回 **2/2**，覆盖 4.1 d 参考容量），均纳入 CI
  和 `docs/zxing_report.json`。
- **独立示例与文档对齐**：新增 `examples/quickstart`（js 与 wasm 均可 `moon run`，CI 执行
  校验）；README 补上 `moon add ouoankang/moonbit-aztec` 安装步骤、修正原不可执行的
  decode 占位命令并附实测逐字输出、`README.mbt.md` 同步安装与导入说明。
- **口径与归属收紧**：FNC1 明确归入 4.1 基本特性（FLG(0) 转义）并与 16.2 传输协议（保留
  0x1D，`⚠️ 部分`）分开标注；4.1 e 写明支持标准 5–95 全区间（新增逐值测试）以及 ZXing
  兼容的 0..99 扩展区间与 `+11` 位目标公式细节；源码 `ported from` 注释改为“按 ZXing 算法
  规则用 MoonBit 实现”，`NOTICE` 补充 ZXing 版权声明行与具体参考范围（消除与“非源文件
  移植”的矛盾）。
- 单元测试 26 → **29**（wasm 与 js 均 29/29）。

## 0.2.2 — 2026-12-21

- **新增符号标识符**（ISO/IEC 24778:2024 16.4）：`DecodeResult::symbology_identifier()`
  返回 `]z0`（默认）、`]z1`（首字节 FNC1，GS1）、`]z2`（1 字母或 2 数字 AIM 应用
  指示符之后的 FNC1）；CLI kv 输出增加 `symbology=`；`verify_zxing.py` 新增 E 组，
  28 条语料与 zxing-cpp 读回值 28/28 一致。
- **修复边界崩溃**：11×11（Rune 尺寸）与 13×13 这类过小奇数矩阵在 full 模式消息环
  读取时会越界 panic；`decode_mode_message` 现在先检查最小尺寸（compact 15、full 19），
  以 `InvalidSymbolFormat` 拒绝；测试覆盖 11×11、13×13、14×14 与全暗矩阵。
- 测试 25 → 26：新增 `decode_wbtest.mbt`（16.4 修饰符白盒规则）；原有测试扩展为
  全部 16 种方向组合（2 极性 × 2 镜像 × 4 旋转）与 2200 字节 full 32 层（151×151）
  边界往返。

## 0.2.1 — 2026-12-21

- **编码器强制最少 3 个校验码字**（ISO/IEC 24778:2024 4.1 e）：`min_ecc_percent(0)`
  接近容量时不再产生只有 1–2 个校验码字的符号；强制层数装不下时报 `DataTooLarge`，
  自动选层则升到下一层。新增第 25 条单元测试覆盖 compact-1 边界与
  0/5/23/33/50/95/99 各比例。
- 文档收紧：ECI 标为「部分实现」（设计符编解码完整，字符集转码限默认/1/3/26）；
  注明编码器的 ECI/FNC1 只写在载荷开头，解码器支持流中任意位置；CI 增加 `moon fmt --check`。

## 0.2.0 — 2026-12-21

明确目标标准版本为 **ISO/IEC 24778:2024（第二版）** 并补齐其固有（Inherent）行为。

### 解码（矩阵级，sans-IO）

- **镜像图像识别**（2024 版 4.2 b 固有行为）：自动尝试原图与水平镜像 × 4 个 90°
  旋转（全部 8 种 dihedral 取向），`DecodeResult::mirrored()` 报告是否镜像；
- **反射率反转识别**（2024 版 4.2 a 固有行为）：自动尝试正常与逐位反色两种极性，
  `DecodeResult::inverted()` 报告是否反色；
- 解码搜索覆盖 4 旋转 × 2 镜像 × 2 极性 × compact/full 共 32 种假设；正常直立矩阵
  仍优先命中，既有输入的 `rotations()` 结果不变；CLI kv 输出增加 `mirrored=`、
  `inverted=` 字段。

### 文档与范围

- README 与 `docs/CONFORMANCE.md` 新增 **ISO/IEC 24778:2024 条款覆盖表**：4.2 固有
  行为（反射率反转、镜像、方向无关、compact/full 自动区分）全部实现；可选特性中
  ECI/FNC1 已实现，Structured Append、Reader Initialization Symbols、Aztec Runes
  （Annex A）明确不在本期交付；图像层（14.2–14.3）、符号质量（15）、人可读文本
  （13.1）非本库范围。
- 移除此前不准确的「不支持 FNC2–FNC6」表述（FNC2–FNC6 不属于 Aztec Code 标准）。

### 验证

- 单元测试 22 → 24（wasm 与 js 均 24/24）：镜像 × 四个旋转（先镜像后旋转、先旋转
  后镜像两种次序）、逐位反色及其旋转/镜像组合，均断言 `mirrored()` / `inverted()`。
- `scripts/verify_zxing.py` 新增 D 组：水平镜像矩阵我方识别且 zxing-cpp 读回一致，
  2/2；其余 A 28/28、B 28/28、文本 24/24、C 7/18 与 15/18 不变。

## 0.1.0 — 2026-12-18

首个公开版本：Aztec Code（ISO/IEC 24778）纯 MoonBit 编解码库。

### 编码

- 高层动态规划编码：UPPER / LOWER / DIGIT / MIXED / PUNCT + BINARY 运行段，含成对 PUNCT
  码（CR LF、`. `、`, `、`: `）、ECI 指示符、FNC1（GS1）。
- 位填充、自动选层（compact 1–4 → full 4–32）与强制层数。
- 模式消息（GF(16)）与数据 Reed-Solomon（GF(64)/GF(256)/GF(1024)/GF(4096)），
  生成多项式与系统编码。
- 矩阵布局：螺旋数据层、bullseye、模式消息环、方向标、full 符号参考网格。
- 输出：`Matrix::to_ascii(border)`、`Matrix::to_svg(scale, quiet_zone)`；CLI 支持
  `encode` / `info` / `decode`，`decode` 默认输出 kv（`--format text` 只输出文本），错误路径以退出码 1 结束。

### 解码（矩阵级，sans-IO）

- 自动尝试 4 个 90° 旋转；compact/full 模式消息双假设。
- 模式消息 RS 校验与参数一致性检查；层比特抽取；数据 RS 纠错（Berlekamp-Massey +
  Chien + Forney）；去填充；高层解码（五模式 + BINARY + FLG(n)）。
- 返回 `DecodeResult`：文本、原始字节、ECI 列表、纠正符号数、旋转步数、层数/码字数。

### 验证

- `moon test --target wasm` 与 `--target js`：各 22 项通过（RS 第二实现校验向量与纠错恢复、黄金矩阵/指纹、
  选层阶梯、全模式往返、二进制、ECI、GS1、旋转、翻位纠错、非法输入拒绝、SVG 输出）。
- `scripts/verify_zxing.py`（zxing-cpp 3.2.2，28 条语料）：双向各 28/28 可解，文本
  24/24 一致；7/18 矩阵逐模块一致，15/18 尺寸一致。
- `moon check --deny-warn` 与 `moon check --target all` 通过；`moon check --target js
  --deny-warn` 通过。

### 已知边界（0.1.0 时点）

- 不含图像定位/二值化/透视校正；镜像图像与反射率反转在 0.1.0 尚未实现（0.2.0
  已补齐）；Structured Append、Reader Initialization Symbols、Aztec Runes 未实现；
  除默认/ECI 1/3/26 外的 ECI 不按声明字符集转码，`text()` 逐字节 Latin-1 兜底，
  `bytes()` 保留原始字节；32 层容量上界未做穷尽搜索（已实测到 2200 字节 / full 32 层）。
- 编码选项校验：`eci` 必须在 0..999999（负值不再被当作 FNC1；GS1 请用 `.gs1()`）。
