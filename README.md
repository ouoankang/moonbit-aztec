# moonbit-aztec

MoonBit 从零实现的 **Aztec Code（ISO/IEC 24778:2024）二维条码编解码库**：纯 MoonBit、零第三方运行时依赖；四个后端（wasm / wasm-gc / js / native）同一套代码均通过类型检查，单元测试在 wasm 与 js 上运行。

- **编码**：五种文本模式（UPPER / LOWER / DIGIT / MIXED / PUNCT）加 BINARY 的动态规划高层编码、位填充、compact 1–4 层与 full 1–32 层自动选层、GF(16) / GF(64) / GF(256) / GF(1024) / GF(4096) 上的 Reed-Solomon 纠错、模式消息、螺旋数据层、bullseye 与参考网格。
- **解码**：矩阵级（sans-IO）解码——从模块矩阵读模式消息、自动尝试 4 个 90° 旋转 × 水平镜像 × 正常/反色极性（ISO/IEC 24778:2024 固有行为）、抽取层比特、RS 纠错、去填充、高层解码（含 ECI 与 FNC1），返回字节、文本、纠错数量、镜像/反色标志与符号元数据。
- **标准版本与可选特性**：目标标准为 **ISO/IEC 24778:2024（第二版）**；标准 4.2 列出的固有行为——反射率反转、镜像图像、方向无关、compact/full 自动区分——全部实现。可选特性中，ECI / FNC1 已实现；Structured Append、Reader Initialization Symbols、Aztec Runes（Annex A）不在本期交付。逐项覆盖见下文「目标标准与交付范围」。

> 状态：0.2.2（2026 十二月黑客松「新生态项目建设」申报项目）。
> 26 项单元测试全部通过。与 zxing-cpp 3.2.2 的 28 条语料双向对拍：**我方编码 → zxing-cpp 读回 28/28，zxing-cpp 编码 → 我方解码 28/28**；其中 7 条矩阵与 zxing-cpp 逐模块一致，15 条符号尺寸一致，其余为等价但不同（多为更短）的模式选择；镜像矩阵识别双方 2/2；符号标识符（16.4）与 zxing-cpp 28/28 一致。口径与复现命令见 [docs/CONFORMANCE.md](docs/CONFORMANCE.md)。

## 目标标准与交付范围

目标标准：**ISO/IEC 24778:2024**（第二版，2024-04-09 发布，替代 ISO/IEC 24778:2008 第一版）。本库是**矩阵模块层的编码器 + 解码器**（sans-IO）：调用方把图像采样成模块矩阵；标准中依赖图像采集、打印质量或人可读输出的内容不属于本库。

| ISO/IEC 24778:2024 条款 / 行为 | 状态 | 说明 |
| --- | --- | --- |
| 4.1 基本特性，5–7 符号结构与编解码 | ✅ | 全部 8 位值、FNC1、ECI、compact 1–4 / full 1–32、模式消息、数据层、参考网格、RS 纠错 |
| 4.1 e) 纠错可选 5–95%，最少 3 个校验码字 | ✅ | 选项接受 0..99（标准 5–95% 的超集，默认 33）；编码器强制校验码字数 ≥ 3，装不下时自动升层或拒绝 |
| 4.2 a) 反射率反转（固有，Inherent） | ✅ | `decode` 自动尝试正常与逐位反色两种极性，`inverted()` 报告是否反色 |
| 4.2 b) 镜像图像（固有，Inherent） | ✅ | `decode` 自动尝试原图与水平镜像 × 4 个 90° 旋转，`mirrored()` 报告是否镜像 |
| 4.2 c) ECI（可选） | ⚠️ 部分 | 编解码 ECI 0..999999 设计符（编码器写在载荷前，解码器支持流中任意位置）；文本转换只对默认 / 1 / 3 / 26 做字符集解释，其余保留原始字节（见「边界」） |
| 4.2 d) Structured Append（可选） | ❌ | 未实现，不在本期交付 |
| 4.2 e) Reader Initialization Symbols（可选） | ❌ | 未实现，不在本期交付 |
| 4.2 f) Aztec Runes（可选，Annex A） | ❌ | 未实现，不在本期交付 |
| 14.4.4–14.6 方向/镜像判定、模式消息、数据层与数据字解释（矩阵层） | ✅ | 4 旋转 × 2 镜像 × 2 极性、compact/full 双假设、RS 纠错、去填充、高层解码 |
| 14.2–14.3 候选发现、bullseye 图像处理、模块中心采样 | ❌ | 属于图像前端，非本库范围 |
| 13.1 人可读文本、15 符号质量评定 | ❌ | 非本库范围 |
| 16 传输数据 | ⚠️ 部分 | 返回原始字节（FNC1 保留为 0x1D）、文本、ECI 列表；`symbology_identifier()` 给出 `]z0` / `]z1` / `]z2`（16.4）；不按 AIM 协议剥离字节流中的 FNC1，未实现 Structured Append 的 +6 修饰符 |

## 快速开始

### 作为库使用

```moonbit
// moon.pkg: import { "ouoankang/moonbit-aztec/src/aztec" }
let code = try! @aztec.encode_text("HELLO-123")
println(code.compact())        // true
println(code.layers())         // 1
println(code.size())           // 15
println(code.matrix().to_ascii(2))   // 带 2 模块静区的 ASCII 矩阵

let decoded = try! @aztec.decode(code.matrix())
println(decoded.text())               // "HELLO-123"
println(decoded.corrected_errors())   // 0
println(decoded.symbology_identifier()) // "]z0"（GS1 为 "]z1"，AIM 为 "]z2"）
```

带选项编码（`@utf8` 来自 `moonbitlang/core/encoding/utf8`）：

```moonbit
let bytes = @utf8.encode("The quick brown fox")
let code = try! @aztec.encode_with(bytes, @aztec.EncodeOptions::new())
  .min_ecc_percent(50)   // 最小纠错比例，默认 33（ISO 建议至少 23% + 3 words）
  .layers(-2)            // -1..-4 强制 compact，1..32 强制 full，0 自动
  .eci(26)               // 在载荷前写 ECI 指示符（此处为 UTF-8；取值 0..999999）
// 或 .gs1() 以 FNC1 开头（GS1 应用标识符数据）

// 原始字节（不自动加 ECI）：
let raw = try! @aztec.encode(b"\x00\x01\x02\xff")
// 非 ASCII 文本自动带 ECI 26，纯 ASCII 不带：
let zh = try! @aztec.encode_text("你好，世界")
```

### 命令行

```text
$ moon run --target js cmd/main -- encode text:HELLO-123 --border 1
.................
...####........#.
..#....##..#.#.#.
...##....#...##..
.#.###########.#.
..#.#.......#....
.#..#.#####.#.##.
..#.#.#...#.####.
.#.##.#.#.#.##...
.#.##.#...#.##...
.####.#####.#.#..
..#.#.......##...
.#..###########..
......#.#..#...#.
...##..##.#...##.
......###..##..#.
.................

$ moon run --target js cmd/main -- info text:"Hello World! 123 #?"
compact=true layers=2 words=20 size=19 ecc=33

$ moon run --target js cmd/main -- decode --ascii "$(... encode ... --format text | paste -sd ';')"
ok=1 compact=true layers=2 words=20 corrected=0 rotated=0 mirrored=false inverted=false symbology=]z0 eci=default bytes_hex=48656c6c6f20576f726c64212031323320233f
text=Hello World! 123 #?
```

CLI 支持 `encode` / `decode` / `info`，载荷 `text:<字符串>`、`hex:<十六进制>` 或裸字符串；选项 `--ecc`、`--layers`、`--eci`、`--gs1`、`--border`、`--scale`。`--format` 对 `encode` 取 `text|svg|json`（默认 `text`），对 `decode` 取 `kv|text`（默认 `kv`）；非法选项与解码失败都会打印 `error:` / `ok=0` 并以退出码 1 结束。完整帮助：`moon run --target js cmd/main -- help`。

## 支持矩阵

| 能力 | 状态 | 说明 |
| --- | --- | --- |
| 高层模式 UPPER / LOWER / DIGIT / MIXED / PUNCT | ✅ | 与 ZXing 相同的锁存/切换代价表与成对 PUNCT 码（CR LF、`. `、`, `、`: `） |
| BINARY 运行段 | ✅ | 1–31 / 32–62 / >62 字节三种长度头；编码器与解码器均覆盖 |
| ECI 指示符（FLG(n)） | ⚠️ 部分 | 编码器在载荷前写 ECI（0..999999）；解码器识别流中任意位置任意合法 ECI；字符集转换仅默认/1/3/26，其余见「边界」 |
| FNC1 / GS1 | ✅ | `EncodeOptions::gs1()` 在载荷前写 FNC1；解码器识别任意位置的 FLG(0) 并记为字节 0x1D |
| 符号标识符（16.4） | ✅ | `symbology_identifier()`：`]z0` 默认、`]z1` 首字节 FNC1（GS1）、`]z2` 1 字母/2 数字 AIM 指示符后的 FNC1；与 zxing-cpp 28/28 一致 |
| 选层 | ✅ | 自动按 compact 1–4 → full 4–32 阶梯；也可强制 `--layers` |
| 数据码字宽度 | ✅ | 6 / 8 / 10 / 12 位（层数 1–2、3–8、9–22、23–32），GF(64)…GF(4096) |
| 模式消息 | ✅ | GF(16) RS：compact 28 位（7 字，5 校验）、full 40 位（10 字，6 校验） |
| 位填充 / 去填充 | ✅ | 全 0 / 全 1 码字的剪切与还原 |
| RS 纠错 | ✅ | Berlekamp-Massey + Chien + Forney，唯一译码半径内逐符号恢复；校验码字数恒 ≥ 3（4.1 e） |
| 旋转 / 镜像 / 反色容错（4.2 a,b） | ✅ | 4 个 90° 旋转 × 水平镜像 × 正常/反色共 16 种方向假设 × compact/full；`rotations()`、`mirrored()`、`inverted()` 报告实际命中的变换 |
| 矩阵输出 | ✅ | `to_ascii(border)`、`to_svg(scale, quiet_zone)` |
| 图像识别（定位/二值化/透视） | ❌ | sans-IO 边界：调用方负责采样成方阵；矩阵层内的旋转/镜像/反色已覆盖 |
| Structured Append、Reader Initialization（可选） | ❌ | 标准 4.2 d/e 的可选特性，未实现 |
| Aztec Runes（可选，Annex A） | ❌ | 标准 4.2 f 的可选特性，未实现（11×11 单字节符号，模式消息另做掩码） |

## 边界与诚实说明

- **解码输入是矩阵，不是图片。** 没有 bullseye 检测、旋转角估计、透视校正或光照二值化；这些属于图像管线，不在本库范围。矩阵层内自动处理整 90° 旋转、水平镜像与逐位反色（ISO/IEC 24778:2024 4.2 a/b 固有行为），不处理任意角度、透视或非均匀光照。
- **ECI 文本转换**：默认（无 ECI）、ECI 1 与 ECI 3 按 ISO-8859-1 解码，ECI 26 按 UTF-8（lossy）；**其余 ECI 值不做字符集转码**，`text()` 统一回退为逐字节 Latin-1（对于 ECI 27/170 的纯 ASCII 载荷，结果与 ASCII 相同），`bytes()` 始终是原始载荷字节，`eci_values()` / `eci_summary()` 给出实际看到的 ECI。编码器不做字符集转换，只编码调用者提供的字节；编码器的 ECI / FNC1 只写在载荷开头（`.eci()` / `.gs1()`），解码器支持流中任意位置的 FLG(n)。
- **`encode_text` 的约定**：UTF-8 编码；载荷含任意 ≥ 0x80 的字节时自动加 ECI 26，纯 ASCII 不加。若需要别的策略请直接用 `encode_with(bytes, opts)`。
- **原样输出、不做平台特殊化**：`Matrix::to_ascii` / `to_svg` 用 `#`/`.` 或黑色路径；渲染尺寸与静区由参数决定。
- **与 zxing-cpp 的矩阵一致性是部分性的**：默认参数下的 18 条文本语料中 7 条逐模块一致、15 条尺寸一致；其余差异来自 DP 在等价代价下选择不同（或更短）的模式序列，双方互相可解。不要把「逐位一致」当成普遍承诺。
- **标准文本未随仓库分发**；目标版本为 ISO/IEC 24778:2024（第二版），实现依据公开的格式描述与 ZXing / zxing-cpp（Apache-2.0）的算法参考，对 2024 版 4.2 固有/可选行为与参考解码算法条款的逐项覆盖见上表及 [docs/CONFORMANCE.md](docs/CONFORMANCE.md)，归属声明见 [NOTICE](NOTICE)。

## 测试与证据

```text
$ moon check --deny-warn          # 0 errors / 0 warnings
$ moon check --target all         # wasm, wasm-gc, js, native 四目标类型检查通过
$ moon test --target wasm         # Total tests: 26, passed: 26, failed: 0
$ moon test --target js           # 同样 26/26（CI 两个目标都跑）
$ python scripts/rs_reference.py --check   # 第二实现（Python）的 RS 校验向量与测试钉住值一致
$ python scripts/verify_zxing.py  # 与 zxing-cpp 的双向对拍（需 zxing-cpp、numpy）
```

`moon test` 覆盖：

1. **RS（白盒）**：五套字段的校验字节对照仓库内另一语言的参考实现 `scripts/rs_reference.py`（同作者编写的第二实现，用于防止实现与自己的测试互相拟合；它不是第三方独立实现，外部独立证据来自下文的 zxing-cpp 双向对拍与黄金矩阵逐模块一致。CI 用 `--check` 核对测试里钉住的数值与该脚本输出一致）；在 `floor(ec/2)` 以内逐级注入 0…t 个符号错误并精确还原；超出半径的破坏被拒绝。
2. **编码**：两条 15×15 / 19×19 黄金矩阵（与 zxing-cpp 逐模块一致）；full 9 层（53×53，10 位码字）与 full 23 层（113×113，12 位码字）指纹；14 组自动选层断言；强制 compact -1…-4、full 1 与 23；空载荷/超限/非法层数/非法 ECC/非法 ECI（含负值）的拒绝；校验码字至少 3 个（4.1 e，含 ecc 0 边界与强制层数）；2200 字节 full 32 层（151×151）编码/解码往返；全模式文本与特殊字符对（`\r\n`、`. `、`, `、`: `、控制字符、DEL）；0x00–0xFF 二进制往返；ECI 26 / ECI 3；GS1（FNC1 → 0x1D）；ECC 0%–70% 往返。
3. **解码（黑盒）**：黄金矩阵元数据与文本（含 `symbology_identifier() == "]z0"`）；四个旋转逐一可解且 `rotations()`、`mirrored()`、`inverted()` 正确；水平镜像 × 四个旋转（两种次序）；**全部 16 种方向组合**（2 极性 × 2 镜像 × 4 旋转）逐一断言文本与标志；翻转载荷模块后 `corrected_errors()` 计数正确（两角 1 次、四角 3 次）；全暗矩阵、偶数尺寸、破坏模式消息环、11×11（Rune 尺寸）与 13×13 过小奇数矩阵被拒绝（不 panic）；`Matrix` 的 ASCII 解析/边界/越界错误。
4. **渲染**：`to_svg` 的属性引号、静区偏移与几何（2×2 精确字符串断言 + 15×15 实际符号头部属性），`to_ascii` 的静区行数与前后缀。
5. **白盒（`decode_wbtest.mbt`）**：16.4 符号标识符修饰符规则（`]z0` / `]z1` / `]z2`、非指示符位置的 FNC1 不改修饰符、首字节 FNC1 优先）。

`scripts/verify_zxing.py` 的结果（zxing-cpp 3.2.2）：

| 检查 | 结果 |
| --- | --- |
| A. 我方编码 → 渲染图像 → zxing-cpp 解码，字节一致 | **28 / 28** |
| B. zxing-cpp 编码 → 矩阵 → 我方解码，字节一致 | **28 / 28** |
| 其中文本载荷 `text()` 完全一致 | **24 / 24** |
| C. 默认参数下矩阵逐模块一致 | 7 / 18 |
| 同符号尺寸 | 15 / 18 |
| D. 我方水平镜像矩阵 → 我方 `decode` 识别（`mirrored=true`）且 zxing-cpp 读回一致 | **2 / 2** |
| E. 我方 `symbology_identifier()` 与 zxing-cpp 读回值一致（16.4） | **28 / 28** |

语料包含 ASCII（含单字符、URL、JSON、标点、CRLF、控制字符、6–520 字节随机）、UTF-8（中文、emoji、混合）、原始二进制（含全 0x00–0xFF）、GS1 AI(01)、`--ecc 0/10/50`、`--layers -2/4/23`；D 组另取 2 条符号做水平镜像后双向确认；E 组对 28 条符号逐一比较符号标识符（`]z0` 27 条、`]z1` 1 条 GS1）。JSON 报告存于 [docs/zxing_report.json](docs/zxing_report.json)。

## 项目结构

```text
moon.mod / moon.pkg          模块元数据（name = ouoankang/moonbit-aztec）
src/aztec/
  gf.mbt                     五套 GF(2^w) 的域表与参数
  rs.mbt                     RS 系统编码；BM + Chien + Forney 解码
  highlevel.mbt              高层编码 DP（模式表、锁存/切换、BINARY、ECI/FNC1）
  encode.mbt                 填充、选层、模式消息、矩阵布局、公开 API
  decode.mbt                 模式消息、旋转/镜像/极性搜索、层抽取、去填充、高层解码
  matrix.mbt                 矩阵类型、ASCII 读写、相等比较
  render.mbt                 SVG 输出
  errors.mbt                 AztecError 与 error_message
  *_test.mbt / *_wbtest.mbt  单元测试与黄金向量
cmd/main/                     js 目标的 CLI（encode / decode / info）
scripts/rs_reference.py       第二实现（Python）的 RS 校验向量，--check 与测试核对
scripts/verify_zxing.py       zxing-cpp 双向差分脚本
docs/CONFORMANCE.md           一致性证据与口径
docs/DEVELOPMENT.md           开发、验证与发布步骤
```

## 许可证

Apache-2.0，见 [LICENSE](LICENSE) 与 [NOTICE](NOTICE)。程序不附带任何明示或暗示的担保；标准符合性以你自己场景下的验证为准。
