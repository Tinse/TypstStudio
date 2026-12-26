#set page(paper: "a4", margin: 24mm, numbering: "1 / 1")
#set text(lang: "zh", size: 11pt)
#set heading(numbering: "1.1")
#set par(justify: true, leading: 0.75em)

#align(center)[
  #text(size: 20pt, weight: "bold")[实验报告]
  #v(8pt)
  姓名 · #datetime.today().display("[year]-[month]-[day]")
]
#v(12pt)

= 实验目的
简述本次要验证的问题。

= 实验过程
+ 准备实验材料
+ 记录测量结果
+ 分析误差

= 数据与分析
#figure(
  table(columns: (auto, 1fr, 1fr),
    [序号], [测量值], [误差],
    [01], [12.8], [0.2],
    [02], [13.1], [0.1],
  ),
  caption: [测量记录],
)

= 结论
概括主要发现与局限。
