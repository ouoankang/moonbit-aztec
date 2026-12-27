# moonbit-aztec

MoonBit 从零实现的 **Aztec Code（ISO/IEC 24778:2024，第二版）二维条码编解码库**：纯 MoonBit、零第三方运行时依赖；工具链要求 `moonc >= 1.0.0-rc3`。四个后端（wasm / wasm-gc / js / native）同一套代码均通过类型检查（`--deny-warn`）与构建，29 项单元测试在 CI 的 wasm / wasm-gc / js / native 四个目标 debug 模式及 wasm / js release 模式下全部通过（29/29），并在 Linux / macOS / Windows 三平台跑检查与测试。

安装（`moon add` 会把模块写入 `moon.mod` 的 `import`）：

```bash
moon add ouoankang/moonbit-aztec
```

在调用方包的 `moon.pkg` 中加入 `"ouoankang/moonbit-aztec/src/aztec"`（默认别名 `@aztec`），然后即可使用：

```moonbit nocheck
// moon.pkg: import { "ouoankang/moonbit-aztec/src/aztec" }
fn main {
  let code = try! @aztec.encode_text("HELLO-123")
  println(code.size())                  // 15
  let decoded = try! @aztec.decode(code.matrix())
  println(decoded.text())               // HELLO-123
  println(decoded.mirrored())           // false；镜像图像会自动识别
  println(decoded.inverted())           // false；反射率反转（反色）会自动识别
  println(decoded.symbology_identifier()) // ]z0（GS1 首字节 FNC1 为 ]z1）

  let opts = @aztec.EncodeOptions::new().min_ecc_percent(50).layers(-2)
  let sym = try! @aztec.encode_with(b"hello", opts)
  println(sym.matrix().to_svg(4, 2).length() > 0)
}
```

- 标准版本：**ISO/IEC 24778:2024**（第二版，替代 2008 第一版）。本库是模块矩阵层（sans-IO）的编码器 + 解码器。
- 编码：五模式 + BINARY 动态规划高层编码、位填充、compact 1–4 / full 1–32 自动选层、GF(16)/GF(64)/GF(256)/GF(1024)/GF(4096) Reed-Solomon（校验码字恒 ≥ 3）、模式消息、螺旋数据层、bullseye 与参考网格。`min_ecc_percent` 为 ZXing 兼容参数（支持标准 5–95 全区间，另接受 0..99 扩展值）。
- 解码：矩阵级 sans-IO；自动尝试 4 个 90° 旋转 × 水平镜像 × 正常/反色极性（4.2 a/b 固有行为，`mirrored()` / `inverted()` 报告），模式消息与数据 RS 纠错、去填充、高层解码，返回字节/文本/纠错数/元数据与符号标识符（`symbology_identifier()`：`]z0` / `]z1` / `]z2`）。
- 边界：不做图像定位、透视校正与打印质量评定；`from_ascii` 仅接受 `#1Xx` 与 `.0` 字符（空格和其它字符抛 `InvalidSymbolFormat`）。FNC1 属 4.1 基本特性（FLG(0) 转义已实现；16.2 传输协议部分实现：`bytes()`/`text()` 保留 0x1D 不剥离）。4.2 可选特性中 ECI 部分实现（字符集转码仅默认/1/3/26，其余 `text()` 逐字节 Latin-1 兜底，`bytes()` 保留原始字节），Structured Append、Reader Initialization Symbols、Aztec Runes 未实现（不在本期交付）。
- 证据：29 项单元测试全绿；与 zxing-cpp 3.2.2 的 28 条语料双向对拍 28/28 互相可解，7/18 矩阵逐模块一致、15/18 尺寸一致（其余为等价的模式选择），镜像矩阵双方识别 2/2、反色矩阵双方识别 28/28（zxing-cpp `is_pure=False`），符号标识符 28/28 一致，151×151 满层容量边界（2200B ecc0 / 1914B ecc23）双方读回 2/2。

完整说明（含安装步骤、独立示例 `examples/quickstart`、CLI 与 ISO/IEC 24778:2024 条款覆盖表）见仓库根目录 [README.md](https://github.com/ouoankang/moonbit-aztec#readme)、[NOTICE](https://github.com/ouoankang/moonbit-aztec/blob/main/NOTICE) 与 [docs/CONFORMANCE.md](https://github.com/ouoankang/moonbit-aztec/blob/main/docs/CONFORMANCE.md)。
