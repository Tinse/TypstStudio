// 试着修改标题，然后导出完整工程。
#set page(paper: "a6", margin: 12mm)
#set text(lang: "zh", size: 10pt)
#let ink = rgb("#145e54")
#show heading: set text(fill: ink)
#let data = csv("data/pages.csv")
#let rows = data.slice(1).filter(r => r.at(2) != "")
#let pss(r) = int(r.at(2)) / 1024
#let delta = pss(rows.last()) - pss(rows.at(1))

#grid(
  columns: (24pt, 1fr), column-gutter: 8pt,
  align: horizon,
  image("art/mark.svg", width: 24pt),
  text(fill: ink)[墨排  /  实验笔记  01],
)
#v(16pt)
= 连续翻页的内存变化

在鸿蒙手机模拟器上打开一份八页文稿，在第一页和末页之间往返。每翻十次，记录一次进程的总 PSS。

#v(6pt)
#block(width: 100%, fill: rgb("#edf5f2"), inset: 12pt, radius: 6pt)[
  #text(size: 24pt, fill: ink)[+#calc.round(delta, digits: 2) MiB] \
  第 10 次到第 100 次的内存增量
]
#v(6pt)
前十次包含新页面首次渲染。分开观察这段预热期，可以看清后续翻页的内存变化。

#v(1fr)
#line(length: 100%, stroke: 0.6pt + ink)
#text(fill: ink, size: 8pt)[x86\_64 模拟器   /   单轮采样   /   2026.12.19]

#pagebreak()
#include "chapters/log.typ"
