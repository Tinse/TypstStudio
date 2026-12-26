import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { test } from 'node:test'

// sRGB only. System materials, disabled controls and translucent colors must
// also be inspected on device, where the background is known.
// https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum
function luminance(hex) {
  assert.match(hex, /^#[0-9a-f]{6}$/i, 'an opaque sRGB resource is required')
  const [r, g, b] = hex.slice(1).match(/../g).map(byte => {
    const x = parseInt(byte, 16) / 255
    return x <= 0.04045 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4
  })
  return 0.2126 * r + 0.7152 * g + 0.0722 * b
}

const pairs = [
  ...['ink', 'secondary', 'control', 'string_literal', 'math', 'accent'].map(fg => [fg, 'paper']),
  ['on_action', 'action'], ['accent', 'selection'], ['cool', 'cool_fill'], ['lilac', 'lilac_fill'],
  ['error', 'danger_fill'], ['secondary', 'canvas'], ['ink', 'chrome']
]

for (const theme of ['base', 'dark']) {
  test(theme + ' editor and controls meet the 4.5:1 text contrast threshold', async () => {
    const file = new URL('../entry/src/main/resources/' + theme + '/element/color.json', import.meta.url)
    const { color } = JSON.parse(await readFile(file, 'utf8'))
    const palette = new Map(color.map(item => [item.name, item.value]))
    for (const [fg, bg] of pairs) {
      const a = luminance(palette.get(fg))
      const b = luminance(palette.get(bg))
      const ratio = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05)
      assert.ok(ratio > 4.5, theme + ' ' + fg + ' on ' + bg + ' has contrast ' + ratio)
    }
  })
}
