# Changelog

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

### 已知边界

- 不含图像定位/二值化/透视校正；不支持 Aztec Rune、FNC2–FNC6、结构化追加；
  除默认/ECI 1/3/26 外的 ECI 不按声明字符集转码，`text()` 逐字节 Latin-1 兜底，
  `bytes()` 保留原始字节；32 层容量上界未做穷尽搜索（已实测到 2200 字节 / full 32 层）。
- 编码选项校验：`eci` 必须在 0..999999（负值不再被当作 FNC1；GS1 请用 `.gs1()`）。
