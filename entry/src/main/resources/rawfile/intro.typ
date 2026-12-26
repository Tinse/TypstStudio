// 点按「预览」，看看这两页笔记。
#set page(paper: "a6", margin: 12mm)
#set text(size: 11pt, lang: "zh")
#let ink = rgb("#17685f")
#show heading: set text(fill: ink)

#text(fill: ink, size: 9pt)[墨排  /  数学笔记     01]
#v(8pt)
= 单位圆上的一点

在半径为 $1$ 的圆上，点 $P$ 的坐标
可以写成 $(cos theta, sin theta)$。
由勾股定理可得

#block(fill: rgb("#edf5f2"), inset: 10pt,
  radius: 6pt, width: 100%)[
  $ sin^2 theta + cos^2 theta = 1 $
]

== 动手试试
+ 把公式里的 `theta` 改成 `alpha`。
+ 点按 *预览*，看看希腊字母的变化。
+ 翻到第二页，核对几个特殊角的值。

#v(1fr)
#line(length: 100%, stroke: 0.6pt + ink)
#text(size: 9pt, fill: ink)[双击页面缩放，长按正文定位源码。]

#pagebreak()
#text(fill: ink, size: 9pt)[墨排  /  数学笔记     02]
#v(8pt)
= 特殊角的三角函数值

从 $0 degree$ 转到 $90 degree$，
点 $P$ 的纵坐标逐渐增大。

#table(
  columns: 3 * (1fr,),
  align: center,
  stroke: 0.5pt + rgb("#aac9bf"),
  fill: (x, y) => if y == 0 { rgb("#edf5f2") },
  inset: 6pt,
  [$theta$], [$sin theta$], [$cos theta$],
  [$0 degree$], [$0$], [$1$],
  [$30 degree$], [$1/2$], [$sqrt(3)/2$],
  [$45 degree$], [$sqrt(2)/2$], [$sqrt(2)/2$],
  [$60 degree$], [$sqrt(3)/2$], [$1/2$],
  [$90 degree$], [$1$], [$0$],
)

试试将其中一行代回第一页的公式。
#v(1fr)
#line(length: 100%, stroke: 0.6pt + ink)
#text(size: 9pt, fill: ink)[点按右上角「导出」保存整份 PDF。]
