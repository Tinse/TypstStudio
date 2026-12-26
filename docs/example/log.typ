#let samples = csv("../data/pages.csv").slice(1).filter(r => r.at(2) != "")
= 每十次翻页的读数

#table(
  columns: (1fr, 1fr, 1.3fr),
  align: (center, center, right),
  stroke: none, inset: (x: 6pt, y: 3.5pt),
  fill: (_, y) => if calc.even(y) { rgb("#edf5f2") },
  table.header([翻页次数], [所在页], [PSS / MiB]),
  ..samples.map(r => (
    r.at(0), r.at(1),
    str(calc.round(int(r.at(2)) / 1024, digits: 2)),
  )).flatten(),
)

#v(8pt)
#text(size: 9pt)[
  PSS 按比例计入共享内存。间隔采样可能错过瞬时峰值，实际手机还需单独测量。
]
