# moonbit-aztec

MoonBit 从零实现的 **Aztec Code（ISO/IEC 24778:2024，第二版）二维条码编解码库**：纯 MoonBit、零第三方运行时依赖；四个后端（wasm / wasm-gc / js / native）同一套代码均通过类型检查，单元测试在 wasm 与 js 上运行。

```moonbit nocheck
let code = try! @aztec.encode_text("HELLO-123")
println(code.compact())               // true
println(code.layers())                // 1
println(code.matrix().to_ascii(2))    // 带 2 模块静区的 ASCII 矩阵

let decoded = try! @aztec.decode(code.matrix())
println(decoded.text())               // "HELLO-123"
println(decoded.corrected_errors())   // Reed-Solomon 修正了几个码字
println(decoded.mirrored())           // false；镜像图像会自动识别
println(decoded.inverted())           // false；反射率反转（反色）会自动识别

// 选项：ECC 百分比、强制层数、ECI、GS1/FNC1
let opts = @aztec.EncodeOptions::new().min_ecc_percent(50).layers(-2).eci(26)
let sym = try! @aztec.encode_with(b"hello", opts)
```

- 标准版本：**ISO/IEC 24778:2024**（第二版，替代 2008 第一版）。本库是模块矩阵层（sans-IO）的编码器 + 解码器。
- 编码：五模式 + BINARY 动态规划高层编码、位填充、compact 1–4 / full 1–32 自动选层、GF(16)/GF(64)/GF(256)/GF(1024)/GF(4096) Reed-Solomon、模式消息、螺旋数据层、bullseye 与参考网格。
- 解码：矩阵级 sans-IO；自动尝试 4 个 90° 旋转 × 水平镜像 × 正常/反色极性（4.2 a/b 固有行为，`mirrored()` / `inverted()` 报告），模式消息与数据 RS 纠错、去填充、高层解码（含 ECI 与 FNC1），返回字节/文本/纠错数/元数据与符号标识符（`symbology_identifier()`：`]z0` / `]z1` / `]z2`）。
- 边界：不做图像定位、透视校正与打印质量评定；标准 4.2 的可选特性中，FNC1 已实现，ECI 部分实现（编码器写在载荷前、解码器支持流中任意位置；字符集转码仅默认/ECI 1/3（ISO-8859-1）与 ECI 26（UTF-8），其余不转码、`text()` 逐字节 Latin-1 兜底，`bytes()` 保留原始字节），Structured Append、Reader Initialization Symbols、Aztec Runes（Annex A）未实现（不在本期交付）。
- 证据：26 项单元测试全绿；与 zxing-cpp 3.2.2 的 28 条语料双向对拍 28/28 互相可解，7/18 矩阵逐模块一致、15/18 尺寸一致（其余为等价的模式选择），镜像矩阵双方识别 2/2，符号标识符 28/28 一致。

完整说明（含 ISO/IEC 24778:2024 条款覆盖表）、验收命令与已知限制见仓库根目录的 [README.md](https://github.com/ouoankang/moonbit-aztec)。
