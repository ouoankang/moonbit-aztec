// Presentation helpers for a module matrix: SVG output here, ASCII on Matrix.
//
// These are not part of the ISO/IEC 24778:2024 pipeline. SVG is here so README and
// demo output can be produced without a raster library.

///|
/// Renders the matrix as an SVG document: white background, black unit
/// squares merged into one path, `scale` user units per module and a quiet
/// zone of `quiet_zone` modules on every side. `quiet_zone` is clamped to
/// `0..1024` and `scale` to `1..1000` so extreme values cannot overflow `Int32`
/// pixel dimensions.
pub fn Matrix::to_svg(
  self : Matrix,
  scale : Int32,
  quiet_zone : Int32,
) -> String {
  let quiet_zone = if quiet_zone < 0 {
    0
  } else if quiet_zone > 1024 {
    1024
  } else {
    quiet_zone
  }
  let scale = if scale < 1 { 1 } else if scale > 1000 { 1000 } else { scale }
  let total = self.size + 2 * quiet_zone
  let px = total * scale
  let buf = StringBuilder()
  buf.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \{total} \{total}\" width=\"\{px}\" height=\"\{px}\" shape-rendering=\"crispEdges\">\n",
  )
  buf.write_string(
    "<rect width=\"\{total}\" height=\"\{total}\" fill=\"#ffffff\"/>\n",
  )
  buf.write_string("<path fill=\"#000000\" d=\"")
  for y = 0; y < self.size; y = y + 1 {
    let mut x = 0
    while x < self.size {
      if self.get_unsafe(x, y) {
        let start = x
        while x < self.size && self.get_unsafe(x, y) {
          x = x + 1
        }
        let run = x - start
        buf.write_string(
          "M\{start + quiet_zone} \{y + quiet_zone}h\{run}v1h-\{run}z",
        )
      } else {
        x = x + 1
      }
    }
  }
  buf.write_string("\"/>\n</svg>")
  buf.to_string()
}
