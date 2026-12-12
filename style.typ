#import "@preview/tablem:0.3.0": tablem

#let manual-font = ("Tex Gyre Termes", "Noto Serif CJK SC")

#let setup(body) = {
  set document(
    title: "Tile NPU 指令集手册",
    author: "Yanqihu-AICore 设计组",
    keywords: ("Tile NPU", "Yanqihu-AICore", "Tile ISA"),
  )
  set page(
    paper: "a4",
    margin: (top: 24mm, bottom: 22mm, left: 24mm, right: 20mm),
    numbering: "1",
  )
  set text(
    font: manual-font,
    size: 10.5pt,
    lang: "zh",
  )
  set par(justify: true, leading: 0.72em)
  set heading(numbering: "1.1")
  show heading.where(level: 1): it => {
    pagebreak()
    block(above: 1.2em, below: 0.9em)[#it]
  }
  show heading.where(level: 2): it => block(above: 0.9em, below: 0.7em)[#it]
  body
}

#let callout(fill, accent, body) = block(
  width: 100%,
  fill: fill,
  stroke: (left: 3pt + accent),
  inset: 9pt,
  radius: 2pt,
  body,
)

#let important = callout.with(rgb("f3f6fa"), rgb("446e9b"))
#let warning = callout.with(rgb("fff8e8"), rgb("b27a18"))
#let note = callout.with(rgb("f0f7f2"), rgb("3d8a4f"))
#let example = callout.with(rgb("f7f7f7"), luma(160))

#let table-counter = counter("tile-npu-table")
#let captioned-table(body, caption: none) = if caption == none {
  body
} else {
  table-counter.step()
  block(width: 100%, above: 0.9em, below: 0.4em, sticky: true)[
    #context align(center)[#text(
      size: 9pt,
    )[表 #table-counter.display()　#caption]]
  ]
  body
}

// Markdown-style rows, with Typst content inside each cell:
// #manual-table(columns: (1fr, 2fr), caption: [示例])[
//   | 名称 | 容量 |
//   | --- | --- |
//   | `v0` | $32 times 32$ bit |
// ]
// Keep each row on one source line; use #linebreak() inside a cell.
#let manual-table(
  columns: auto,
  caption: none,
  inset: 5pt,
  stroke: 0.4pt + luma(190),
  body,
) = {
  set par(justify: false)

  let render = table.with(
    inset: inset,
    stroke: stroke,
    fill: (_, y) => if y == 0 { rgb("e9f0f7") },
    align: (_, y) => if y == 0 { center } else { left },
  )

  captioned-table(
    tablem(render: render, columns: columns, body),
    caption: caption,
  )
}

// Markdown columns: 指令 | 格式 | 操作 | 说明.
#let instruction-table = manual-table.with(
  columns: (2.1fr, 0.5fr, 2.5fr, 2.1fr),
  inset: 4pt,
  stroke: 0.35pt + luma(195),
)

// Markdown columns: 指令 | 格式 | 编码（31..0） | 章节.
#let instruction-index = manual-table.with(
  columns: (1.05fr, 0.45fr, 2.25fr, 0.75fr),
  inset: 3.5pt,
  stroke: 0.35pt + luma(195),
)

// Label each run of operand bits, including partial fields such as 000??.
#let operand-bits(pattern, ..operands) = {
  let labels = operands.pos()
  let parts = pattern.matches(regex("\\?+|[^?]+"))
  let index = 0
  let line = for part in parts {
    let bits = part.text
    if bits.starts-with("?") {
      let label = labels.at(index)
      $limits(#raw(bits))_(#label)$
      index += 1
    } else {
      raw(bits)
    }
  }
  assert.eq(index, labels.len())
  box(inset: (bottom: 6pt), line)
}

// Label explicit bit groups in format templates, e.g. ("0111", "major4").
#let format-bits(..fields) = {
  let items = fields.pos()
  assert.eq(
    items.map(((bits, _)) => bits.replace(" ", "").len()).sum(),
    32,
  )
  box(
    inset: (bottom: 6pt),
    items.map(((bits, label)) => $limits(#raw(bits))_(#label)$).join([ ]),
  )
}
