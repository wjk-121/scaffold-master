import test from 'node:test'
import assert from 'node:assert/strict'
import { chartIndex, placeHint } from '../inspection.ts'

// 统一用小屏幕检查四条边，数字对应 12px 外边距和 8px 指向间距。
const screen = { width: 320, height: 480 }
const anchor = { left: 16, right: 48, top: 16, bottom: 48 }
const card = { width: 120, height: 64 }

test('提示在左上角自动换到下方，右下角换到上方', () => {
  const first = placeHint(anchor, card, screen, 'top')
  assert.equal(first.left, 12)
  assert.equal(first.top, 56)
  const last = placeHint({ left: 272, right: 304, top: 432, bottom: 464 }, card, screen, 'bottom')
  assert.equal(last.left + card.width, 308)
  assert.equal(last.top + card.height, 424)
})

test('侧栏提示优先靠右，空间不足时自动改在按钮下方', () => {
  assert.equal(placeHint(anchor, card, screen, 'right').left, 56)
  const fallback = placeHint({ ...anchor, left: 210, right: 242 }, card, screen, 'right')
  assert.equal(fallback.top, 56)
  assert.equal(fallback.left, 166)
})

test('长内容选择较宽敞的一侧，超高部分在提示内部滚动', () => {
  const pos = placeHint({ ...anchor, top: 310, bottom: 342 }, { width: 500, height: 800 }, screen, 'bottom')
  assert.deepEqual(pos, { left: 12, top: 12, maxHeight: 290 })
})

test('图表支持上下左右逐项读取和首尾跳转，到达边界后停住', () => {
  assert.equal(chartIndex('ArrowRight', 1, 3), 2)
  assert.equal(chartIndex('ArrowUp', 2, 3), 2)
  assert.equal(chartIndex('ArrowDown', 2, 3), 1)
  assert.equal(chartIndex('ArrowLeft', 0, 3), 0)
  assert.equal(chartIndex('Home', 2, 3), 0)
  assert.equal(chartIndex('End', 0, 3), 2)
})

test('空图不产生读数，单点不越界，Tab 和 Escape 留给原有焦点逻辑', () => {
  for (const key of ['Home', 'End', 'ArrowLeft', 'ArrowRight']) {
    assert.equal(chartIndex(key, 0, 0), null)
    assert.equal(chartIndex(key, 0, 1), 0)
  }
  assert.equal(chartIndex('Tab', 1, 3), null)
  assert.equal(chartIndex('Escape', 1, 3), null)
})
