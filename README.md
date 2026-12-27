# moonbit-aztec

MoonBit 从零实现的 **Aztec Code（ISO/IEC 24778:2024）二维条码编解码库**：纯 MoonBit、零第三方运行时依赖；工具链要求 `moonc >= 1.0.0-rc3`。四个后端（wasm / wasm-gc / js / native）同一套代码均通过类型检查（`--deny-warn`）和构建，29 项单元测试在 CI 的四个后端 debug 模式与 wasm / js 的 `--release` 模式下均全通过，并在 Linux / macOS / Windows 三平台 CI 跑检查与测试。

- **编码**：五种文本模式（UPPER / LOWER / DIGIT / MIXED / PUNCT）加 BINARY 的动态规划高层编码、位填充、compact 1–4 层与 full 1–32 层自动选层、GF(16) / GF(64) / GF(256) / GF(1024) / GF(4096) 上的 Reed-Solomon 纠错、模式消息、螺旋数据层、bullseye 与参考网格。
- **解码**：矩阵级（sans-IO）解码——从模块矩阵读模式消息、自动尝试 4 个 90° 旋转 × 水平镜像 × 正常/反色极性（ISO/IEC 24778:2024 固有行为）、抽取层比特、RS 纠错、去填充、高层解码（含 ECI 与 FNC1），返回字节、文本、纠错数量、镜像/反色标志与符号元数据。
- **标准版本与可选特性**：目标标准为 **ISO/IEC 24778:2024（第二版）**；4.2 的两项固有行为——反射率反转（a）与镜像图像（b）——以及 4.1 g) 方向无关、compact/full 自动区分均已实现。4.2 可选特性中 ECI 部分实现；FNC1 属于 4.1 a) 基本特性，其 FLG(0) 转义编解码已实现、第 16.2 传输协议部分实现（解码输出保留 0x1D）。Structured Append、Reader Initialization Symbols、Aztec Runes（4.2 d/e/f）不在本期交付。逐项覆盖见下文「目标标准与交付范围」。

> 状态：0.2.4（2026 十二月黑客松「新生态项目建设」申报项目；已发布至 [mooncakes.io](https://mooncakes.io/docs/ouoankang/moonbit-aztec)）。
> 29 项单元测试全部通过。与 zxing-cpp 3.2.2 的 28 条语料双向对拍：**我方编码 → zxing-cpp 读回 28/28，zxing-cpp 编码 → 我方解码 28/28**；其中 7 条矩阵与 zxing-cpp 逐模块一致，15 条符号尺寸一致，其余为等价但不同（多为更短）的模式选择；镜像矩阵识别双方 2/2、反色矩阵识别双方 28/28（zxing-cpp 通用读取模式 `is_pure=False`）、符号标识符（16.4）与 zxing-cpp 28/28 一致；两组 151×151 满层容量边界双方读回 2/2。口径与复现命令见 [docs/CONFORMANCE.md](docs/CONFORMANCE.md)。

## 目标标准与交付范围

目标标准：**ISO/IEC 24778:2024**（第二版，2024-04-09 发布，替代 ISO/IEC 24778:2008 第一版）。本库是**模块矩阵层的编码器 + 解码器**（sans-IO）：调用方把图像采样成模块矩阵；标准中依赖图像采集、打印质量或人可读输出的内容不属于本库。

| ISO/IEC 24778:2024 条款 / 行为 | 状态 | 说明 |
| --- | --- | --- |
| 4.1 基本特性，5–7 符号结构与编解码 | ✅ | 全部 8 位值（默认 ECI 3）、FNC1/ECI 的 FLG 转义、compact 1–4 / full 1–32、模式消息、数据层、参考网格、RS 纠错；FLG(0)/ECI 的传输后处理见第 16 行 |
| 4.1 d) 推荐纠错级下的容量基准 | ✅ | 推荐级参数下实测最小 15×15 容纳 13 数字 / 12 字母 / 6 字节，最大 151×151（full 32 层，`min_ecc_percent(23)`）容纳 1914 随机字节并被 zxing-cpp 读回一致（对拍 G 组） |
| 4.1 e) 纠错可选 5–95%，最少 3 个校验码字 | ✅ | 标准区间 5–95% 内每个整数比例均可选、且校验码字数恒 ≥ 3（单测逐值覆盖）。API 兼容 ZXing 习惯另接受 0..99（其中 0–4、96–99 为超标准扩展输入）；`min_ecc_percent` 采用 ZXing 兼容目标公式 `高层比特数 × pct/100 + 11`（默认 33），并非 ISO 推荐式“符号容量的 23% + 3 码字”的逐字公式，见「边界」 |
| 4.2 a) 反射率反转（固有，Inherent） | ✅ | `decode` 自动尝试正常与逐位反色两种极性，`inverted()` 报告是否反色；单测覆盖全部方向组合，外部对拍 F 组 28/28（zxing-cpp 以 `is_pure=False` 读回反色图一致） |
| 4.2 b) 镜像图像（固有，Inherent） | ✅ | `decode` 自动尝试原图与水平镜像 × 4 个 90° 旋转，`mirrored()` 报告是否镜像；单测覆盖 8 种 dihedral 取向，外部对拍 D 组 2/2 |
| 4.2 c) ECI（可选） | ⚠️ 部分 | 编解码 ECI 0..999999 设计符（编码器写在载荷前，解码器支持流中任意位置）；文本转换只对默认 / 1 / 3 / 26 做字符集解释，其余保留原始字节（见「边界」） |
| 4.2 d) Structured Append（可选） | ❌ | 未实现，不在本期交付 |
| 4.2 e) Reader Initialization Symbols（可选） | ❌ | 未实现，不在本期交付 |
| 4.2 f) Aztec Runes（可选，Annex A） | ❌ | 未实现，不在本期交付 |
| 14.4.4–14.6 方向/镜像判定、模式消息、数据层与数据字解释（矩阵层） | ✅ | 4 旋转 × 2 镜像 × 2 极性、compact/full 双假设、RS 纠错、去填充、高层解码 |
| 14.2–14.3 候选发现、bullseye 图像处理、模块中心采样 | ❌ | 属于图像前端，非本库范围 |
| 13.1 人可读文本、15 符号质量评定 | ❌ | 非本库范围 |
| 16 传输数据 | ⚠️ 部分 | 返回原始字节（FNC1 保留为 0x1D）、文本、ECI 列表；`symbology_identifier()` 给出 `]z0` / `]z1` / `]z2`（16.4）；不按 AIM 协议剥离字节流中的 FNC1，未实现 Structured Append 的 +6 修饰符 |

## 安装与快速开始

### 作为库使用（通过 mooncakes 安装）

工具链要求：**`moonc >= 1.0.0-rc3`**（本仓库在 `moon 0.1.20261218` / `moonc v1.0.0-rc3+59b6157b9` 与 CI 最新工具链上实测通过）。

在命令行执行（在当前目录初始化一个模块后运行，如 `moon new demo && cd demo`）：

```bash
moon add ouoankang/moonbit-aztec
# 或锁定版本：moon add ouoankang/moonbit-aztec@0.2.4
```

`moon add` 会把 `"ouoankang/moonbit-aztec@0.2.4"`（带解析到的版本号）写入模块根目录 `moon.mod` 的 `import { ... }`。随后在**使用它的那个包目录**的 `moon.pkg` 中导入库包（默认别名即路径末段 `aztec`）。注意 `moon new` 模板 `cmd/main/moon.pkg` 里预置的 `import {` 是注释掉的，需要写成未注释的块并保留原有的 `pkgtype`：

```moonbit
// cmd/main/moon.pkg（保留原有的 pkgtype(kind: "executable")）：
import {
  "ouoankang/moonbit-aztec/src/aztec",
}

pkgtype(kind: "executable")
```

对应的完整 `main.mbt` 示例（可直接粘贴运行）：

```moonbit
fn main {
  let code = try! @aztec.encode_text("HELLO-123")
  println(code.compact())              // true
  println(code.layers())               // 1
  println(code.size())                 // 15
  println(code.matrix().to_ascii(2))   // 带 2 模块静区的 ASCII 矩阵

  let decoded = try! @aztec.decode(code.matrix())
  println(decoded.text())              // "HELLO-123"
  println(decoded.corrected_errors())  // 0
  println(decoded.symbology_identifier()) // "]z0"（GS1 为 "]z1"，AIM 为 "]z2"）
}
```

带选项编码（`@utf8` 来自 `moonbitlang/core/encoding/utf8`，需在包的 `moon.pkg` 中导入）：

需在 `moon.pkg` 的 `import` 中加入 `"moonbitlang/core/encoding/utf8"`。选项方法挂在 `EncodeOptions` 上，配好后传给 `encode_with`：

```moonbit
let bytes = @utf8.encode("The quick brown fox")
let opts = @aztec.EncodeOptions::new()
  .min_ecc_percent(50)   // 最小纠错百分比（标准 5..95 可选；API 兼容 0..99），默认 33
  .layers(-2)            // -1..-4 强制 compact，1..32 强制 full，0 自动
  .eci(26)               // 在载荷前写 ECI 指示符（此处为 UTF-8；取值 0..999999）
// 如需 GS1 应用标识符数据，改为链式 .gs1()（以 FNC1 开头）
let code = try! @aztec.encode_with(bytes, opts)

// 原始字节（不自动加 ECI）：
let raw = try! @aztec.encode(b"\x00\x01\x02\xff")
// 非 ASCII 文本自动带 ECI 26，纯 ASCII 不加：
let zh = try! @aztec.encode_text("你好，世界")
```

### 独立可运行示例

克隆仓库后直接运行内置示例（无需安装到外部项目）：

```bash
moon run --target js examples/quickstart
# 也可：moon run --target wasm examples/quickstart
```

输出（两个后端完全一致）：

```text
encode: compact=true layers=1 size=15
decode: text=HELLO-123 symbology=]z0
mirrored: text=HELLO-123 mirrored=true
gs1: symbology=]z1 first_byte=29
```

### 命令行（仓库内，js 目标）

以下三条命令在 bash 中可直接复制执行（输出为本仓库实测原文）：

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

$ moon run --target js cmd/main -- info "text:Hello World! 123 #?"
compact=true layers=2 words=20 size=19 ecc=33

$ moon run --target js cmd/main -- decode --ascii "$(moon run --target js cmd/main -- encode 'text:Hello World! 123 #?' --format text | tr '\n' ';')"
ok=1 compact=true layers=2 words=20 corrected=0 rotated=0 mirrored=false inverted=false symbology=]z0 eci=default bytes_hex=48656c6c6f20576f726c64212031323320233f
text=Hello World! 123 #?
```

PowerShell 或不方便用命令替换的环境可先 `moon build --target js`，再用 `node _build/js/debug/build/cmd/main/main.js ...` 执行同样的子命令（先 `encode --format text` 拿到行文本，把换行替换为 `;` 后传给 `decode --ascii`）。

CLI 支持 `encode` / `decode` / `info` / `help`，载荷 `text:<字符串>`、`hex:<十六进制>` 或裸字符串；选项 `--ecc`、`--layers`、`--eci`、`--gs1`、`--border`、`--scale`、`--format`。`--format` 对 `encode` 取 `text|svg|json`（默认 `text`），对 `decode` 取 `kv|text`（默认 `kv`），对 `info` 取 `text|json`（默认 `text`）。非法选项、畸形 `--ascii`（只接受 `#`/`1`/`X`/`x` 暗模块和 `.`/`0` 亮模块，空格与其它字符一律报错）与解码失败都会打印 `error:` / `ok=0` 并以退出码 1 结束；无子命令退出码为 1，`help` 退出码为 0。

## 支持矩阵

| 能力 | 状态 | 说明 |
| --- | --- | --- |
| 高层模式 UPPER / LOWER / DIGIT / MIXED / PUNCT | ✅ | 与 ZXing 相同的锁存/切换代价表与成对 PUNCT 码（CR LF、`. `、`, `、`: `） |
| BINARY 运行段 | ✅ | 1–31 / 32–62 / >62 字节三种长度头；编码器与解码器均覆盖 |
| ECI 指示符（FLG(n)） | ⚠️ 部分 | 编码器在载荷前写 ECI（0..999999）；解码器识别流中任意位置任意合法 ECI；字符集转换仅默认/1/3/26，其余见「边界」 |
| FNC1 转义（FLG(0)） | ✅ | `EncodeOptions::gs1()` 在载荷前写 FLG(0)；解码器识别流中任意位置的 FLG(0) |
| FNC1 / GS1 传输协议（16.2） | ⚠️ 部分 | 首字节 FNC1 触发 `symbology_identifier()` 返回 `]z1`；但 `bytes()`/`text()` 保留 FNC1 为 0x1D 不按 AIM 协议剥离，见上表第 16 行与「边界」 |
| 符号标识符（16.4） | ✅ | `symbology_identifier()`：`]z0` 默认、`]z1` 首字节 FNC1（GS1）、`]z2` 1 字母/2 数字 AIM 指示符后的 FNC1；与 zxing-cpp 对拍 28/28 一致（`]z2` 由白盒单测覆盖） |
| 选层 | ✅ | 自动按 compact 1–4 → full 4–32 阶梯；也可强制 `layers(...)` / `--layers` |
| 数据码字宽度 | ✅ | 6 / 8 / 10 / 12 位（层数 1–2、3–8、9–22、23–32），GF(64)…GF(4096) |
| 模式消息 | ✅ | GF(16) RS：compact 28 位（7 字，5 校验）、full 40 位（10 字，6 校验） |
| 位填充 / 去填充 | ✅ | 全 0 / 全 1 码字的剪切与还原 |
| RS 纠错 | ✅ | Berlekamp-Massey + Chien + Forney，唯一译码半径内逐符号恢复；校验码字数恒 ≥ 3（4.1 e） |
| 旋转 / 镜像 / 反色容错（4.2 a,b） | ✅ | 4 个 90° 旋转 × 水平镜像 × 正常/反色共 16 种方向形态 × compact/full；`rotations()`、`mirrored()`、`inverted()` 报告命中的变换 |
| 矩阵输入与输出 | ✅ | `Matrix::from_ascii(text)`（严格字符校验）、`to_ascii(border)`、`to_svg(scale, quiet_zone)` |
| 图像识别（定位/二值化/透视） | ❌ | sans-IO 边界：调用方负责采样成方阵；矩阵层内的旋转/镜像/反色已覆盖 |
| Structured Append、Reader Initialization（可选） | ❌ | 标准 4.2 d/e 的可选特性，未实现 |
| Aztec Runes（可选，Annex A） | ❌ | 标准 4.2 f 的可选特性，未实现（11×11 单字节符号，模式消息另做掩码） |

## 边界与诚实说明

- **解码输入是矩阵，不是图片。** 没有 bullseye 检测、旋转角估计、透视校正或光照二值化；这些属于图像管线，不在本库范围。矩阵层内自动处理整 90° 旋转、水平镜像与逐位反色（ISO/IEC 24778:2024 4.2 a/b 固有行为），不处理任意角度、透视或非均匀光照。
- **`Matrix::from_ascii` 的字符集**：只接受 `#`/`1`/`X`/`x`（暗）与 `.`/`0`（亮），忽略空行与 CRLF 的 `\r`，不剥离非空行首尾空格（剥离空格会平移模块位置）。空格、汉字、emoji 等任何其它字符都会抛 `InvalidSymbolFormat`，不会 panic 或静默当成亮色。
- **ECI 文本转换**：默认（无 ECI）、ECI 1 与 ECI 3 按 ISO-8859-1 解码，ECI 26 按 UTF-8（lossy）；**其余 ECI 值不做字符集转码**，`text()` 统一回退为逐字节 Latin-1（对于 ECI 27/170 的纯 ASCII 载荷，结果与 ASCII 相同），`bytes()` 始终是原始载荷字节，`eci_values()` / `eci_summary()` 给出实际看到的 ECI。编码器不做字符集转换，只编码调用者提供的字节；编码器的 ECI / FNC1 只写在载荷开头（`.eci()` / `.gs1()`），解码器支持流中任意位置的 FLG(n)。
- **FNC1 输出约定（16.2 部分实现）**：解码输出把 FNC1 表示为字节 `0x1D` 保留在 `bytes()`/`text()` 中，由调用方按 GS1/AIM 规则自行解释；`symbology_identifier()` 按 16.4 给出 `]z1`/`]z2`。
- **`encode_text` 的约定**：UTF-8 编码；载荷含任意 ≥ 0x80 的字节时自动加 ECI 26，纯 ASCII 不加。若需要别的策略请直接用 `encode_with(bytes, opts)`。
- **纠错百分比公式口径**：`min_ecc_percent` 沿用 ZXing 的最小目标公式 `高层比特位数 * pct / 100 + 11`（编码器随后把所在层的剩余码字全部用作校验字，因此实际校验码字比例只会 ≥ 目标）。ISO 4.1 e) 的推荐等级表述是“符号容量的 23% 加 3 个码字”；本库支持 5..95 全部可选值并强制 ≥3 校验码字，同时接受 0..4 与 96..99 扩展值。`min_ecc_percent(23)` 下 1914 字节满层容量经 zxing-cpp 外部读回验证（G 组）。
- **渲染参数夹取**：`to_ascii(border)` 的 `border` 与 `to_svg` 的 `quiet_zone` 夹取到 `0..1024`；`to_svg` 的 `scale` 夹取到 `1..1000`，避免极大参数引发 `Int32` 尺寸溢出或不可控分配。
- **与 zxing-cpp 的矩阵一致性是部分性的**：默认参数下的 18 条文本语料中 7 条逐模块一致、15 条尺寸一致；其余差异来自 DP 在等价代价下选择不同（或更短）的模式序列，双方互相可解。不要把「逐位一致」当成普遍承诺。
- **标准文本未随仓库分发**；目标版本为 ISO/IEC 24778:2024（第二版），实现依据公开的格式描述与 ZXing / zxing-cpp（Apache-2.0）的算法参考（算法规则与表结构参考、代码用 MoonBit 重写，详见 [NOTICE](NOTICE) 中的范围与版权归属声明），逐项覆盖见上表及 [docs/CONFORMANCE.md](docs/CONFORMANCE.md)。

## 测试与证据

```text
$ moon fmt --check               # 格式检查
$ moon check --target all --deny-warn   # 四目标 0 errors / 0 warnings（moonc v1.0.0-rc3 实测）
$ moon build --target all        # 四目标构建通过
$ moon test --target wasm        # Total tests: 29, passed: 29, failed: 0
$ moon test --target js          # 同样 29/29（CI 还跑 wasm-gc、native 的 debug 与 wasm/js 的 --release）
$ moon run --target js examples/quickstart   # 独立可运行示例（CI 同时跑 wasm）
$ python scripts/rs_reference.py --check   # 第二实现（Python）的 RS 校验向量与测试钉住值一致
$ python scripts/verify_zxing.py  # 与 zxing-cpp 的双向对拍（需 zxing-cpp 3.2.2、numpy）
```

CI（`.github/workflows/ci.yml`）跑两个任务：Ubuntu 主任务（`fmt --check`、`check --target all --deny-warn`、`build --target all`、wasm / js / wasm-gc / native 的 debug 单测与 wasm / js 的 `--release` 单测、quickstart 示例、CLI 冒烟、RS 核对与 zxing-cpp 对拍），以及 `ubuntu-latest` / `macos-latest` / `windows-latest` 三平台 `portable` 任务（各跑 `check --target all --deny-warn` 与 js 单测）。

`moon test` 覆盖（29 项）：

1. **RS（白盒）**：五套字段的校验字节对照仓库内另一语言的参考实现 `scripts/rs_reference.py`（同作者编写的第二实现，用于防止实现与自己的测试互相拟合；它不是第三方独立实现，外部独立证据来自下文的 zxing-cpp 双向对拍与黄金矩阵逐模块一致。CI 用 `--check` 核对测试里钉住的数值与该脚本输出一致）；在 `floor(ec/2)` 以内逐级注入 0…t 个符号错误并精确还原；超出半径的破坏被拒绝。
2. **编码**：两条 15×15 / 19×19 黄金矩阵（与 zxing-cpp 逐模块一致）；full 9 层（53×53）与 full 23 层（113×113）指纹；14 组自动选层断言；强制 compact -1…-4、full 1 与 23；空载荷/超限/非法层数/非法 ECC/非法 ECI（含负值）的拒绝；校验码字至少 3 个（4.1 e，含 ecc 0 边界与强制层数）；**5–95 全区间逐值可选**与 `min_ecc_percent(23)` 下 1914 字节满 32 层往返；2200 字节 full 32 层（151×151）往返；全模式文本与特殊字符对；0x00–0xFF 二进制往返；ECI 26 / ECI 3；GS1（FNC1 → 0x1D、`]z1`）；ECC 0%–70% 往返；SVG 属性引号与几何精确断言。
3. **解码（黑盒）**：黄金矩阵元数据与文本；四个旋转与水平镜像 × 旋转（两种次序）；**全部 16 种方向组合**（2 极性 × 2 镜像 × 4 旋转）逐一断言文本与标志；翻转载荷模块后纠错计数；全暗、偶数、破坏模式环、11×11 与 13×13 过小矩阵拒绝（不 panic）；`Matrix` 的 ASCII 往返/越界/尺寸错误，以及 `from_ascii` 对代理对 emoji、行首尾空格、未知字符（`?`、汉字）、空输入的 `InvalidSymbolFormat` 拒绝（不 panic）和 CRLF/`x`/`1`/`0` 合法解析；极端 `border`/`scale` 夹取。
4. **白盒（`decode_wbtest.mbt`）**：16.4 符号标识符修饰符规则（`]z0` / `]z1` / `]z2`、非指示符位置 FNC1 与首字节优先、字面 0x1D 不触发 FNC1 修饰符）。

`scripts/verify_zxing.py` 的结果（zxing-cpp 3.2.2，`failures: []`）：

| 检查 | 结果 |
| --- | --- |
| A. 我方编码 → 渲染图像 → zxing-cpp 解码，字节一致 | **28 / 28** |
| B. zxing-cpp 编码 → 矩阵 → 我方解码，字节一致 | **28 / 28** |
| 其中文本载荷 `text()` 完全一致 | **24 / 24** |
| C. 默认参数下矩阵逐模块一致 / 同符号尺寸 | 7 / 18、15 / 18 |
| D. 水平镜像矩阵：我方 `decode` 识别（`mirrored=true`）且 zxing-cpp 读回一致 | **2 / 2** |
| E. 我方 `symbology_identifier()` 与 zxing-cpp 读回值一致（16.4） | **28 / 28** |
| F. 反色矩阵：我方 `decode` 识别（`inverted=true`）且 zxing-cpp `is_pure=False` 读回一致（4.2 a） | **28 / 28** |
| G. 满层 32（151×151）容量边界双方读回一致：2200 B（`--ecc 0 --layers 32`）+ 1914 B（`--ecc 23` 自动选层） | **2 / 2** |

A/B/D 中 zxing-cpp 用 `read_barcodes(img, is_pure=True)`（纯符号模式）；F 与 G 用 `is_pure=False`（通用读取模式）。纯符号模式不做反色极性自动判别，因此反色外部读回必须在 `is_pure=False` 下进行；白底静区（3–4 模块）加灰度二值图即可稳定读回。JSON 报告存于 [docs/zxing_report.json](docs/zxing_report.json)。

## 项目结构

```text
moon.mod                       模块元数据（name = ouoankang/moonbit-aztec，version = 0.2.4）
src/aztec/                     库包（目录内有 moon.pkg，library）
  gf.mbt                       五套 GF(2^w) 的域表与参数
  rs.mbt                       RS 系统编码；BM + Chien + Forney 解码
  highlevel.mbt                高层编码 DP（模式表、锁存/切换、BINARY、ECI/FNC1）
  encode.mbt                   填充、选层、模式消息、矩阵布局、公开编码 API
  decode.mbt                   模式消息、旋转/镜像/极性搜索、层抽取、去填充、高层解码
  matrix.mbt                   矩阵类型、严格 ASCII 解析/输出、相等比较
  render.mbt                   SVG 输出
  errors.mbt                   AztecError 与 error_message
  *_test.mbt / *_wbtest.mbt     单元测试与黄金向量（29 项）
cmd/main/                      js 目标的 CLI（encode / decode / info / help）
examples/quickstart/           独立可运行示例（js / wasm 均可 moon run）
scripts/rs_reference.py        第二实现（Python）的 RS 校验向量，--check 与测试核对
scripts/verify_zxing.py        zxing-cpp 双向差分脚本（A–G 组）
docs/CONFORMANCE.md            一致性证据与口径
docs/DEVELOPMENT.md            开发、验证与发布步骤
```

## 许可证

Apache-2.0，见 [LICENSE](LICENSE) 与 [NOTICE](NOTICE)（含 ZXing 算法规则与表结构的参考范围及 zxing-cpp 验证用途声明）。程序不附带任何明示或暗示的担保；标准符合性以你自己场景下的验证为准。
