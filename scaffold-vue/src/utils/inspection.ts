// 浮层四周留出 12 像素，和按钮之间留 8 像素，给焦点框和阴影留位置。
export type HintSide = 'top' | 'bottom' | 'right'
type Anchor = Pick<DOMRect, 'left' | 'right' | 'top' | 'bottom'>
type Size = { width: number; height: number }

// 先尝试指定方向，放不下时选空间更大的一侧。超长内容在浮层内滚动。
export function placeHint(anchor: Anchor, card: Size, viewport: Size, side: HintSide) {
  const edge = 12
  const gap = 8
  const width = Math.min(card.width, Math.max(0, viewport.width - edge * 2))
  const below = viewport.height - edge - anchor.bottom - gap
  const above = anchor.top - edge - gap
  const right = side === 'right' && anchor.right + gap + width <= viewport.width - edge
  const bottom = side === 'top' ? above < card.height && below > above : below >= card.height || below >= above
  const maxHeight = Math.max(0, right ? viewport.height - edge * 2 : bottom ? below : above)
  const height = Math.min(card.height, maxHeight)
  const x = right ? anchor.right + gap : (anchor.left + anchor.right - width) / 2
  const y = right ? (anchor.top + anchor.bottom - height) / 2 : bottom ? anchor.bottom + gap : anchor.top - gap - height
  return {
    left: Math.max(edge, Math.min(x, viewport.width - edge - width)),
    top: Math.max(edge, Math.min(y, viewport.height - edge - height)),
    maxHeight,
  }
}

// 键盘每次只移动一个数据点。空图没有读数，走到两端后停住，避免跳回另一端。
export function chartIndex(key: string, index: number, count: number) {
  if (!count) return null
  switch (key) {
    case 'Home': return 0
    case 'End': return count - 1
    case 'ArrowLeft':
    case 'ArrowDown': return Math.max(0, index - 1)
    case 'ArrowRight':
    case 'ArrowUp': return Math.min(count - 1, index + 1)
    default: return null
  }
}
