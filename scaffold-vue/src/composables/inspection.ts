import { composingKey } from './focus'

// 同一时间只看一处提示或图表读数。只在有内容时监听外部事件，表格有多少行都一样。
let current: { anchor: HTMLElement; close: () => void } | undefined

export function inspect(anchor: HTMLElement, onClose: () => void, panel?: () => HTMLElement | null) {
  if (current?.anchor === anchor) return
  current?.close()
  const controller = new AbortController()
  const options = { signal: controller.signal, capture: true }
  const close = () => {
    controller.abort()
    current = undefined
    onClose()
  }
  current = { anchor, close }

  // 在弹窗自己的按键处理之前收起说明，第二次 Esc 才交给弹窗。
  window.addEventListener('keydown', event => {
    if (event.key !== 'Escape' || composingKey(event) || event.repeat) return
    event.preventDefault()
    event.stopPropagation()
    close()
  }, options)

  // 点别处、切走焦点或列表滚动后，原来的指向就不再可靠。允许在长提示内部滚动。
  const outside = (event: Event) => {
    const target = event.target as Node
    if (!anchor.contains(target) && !panel?.()?.contains(target)) close()
  }
  document.addEventListener('pointerdown', outside, options)
  document.addEventListener('focusin', outside, options)
  // Tab 跳到屏幕下方时，浏览器先滚到目标，再派发滚动通知。
  // 目标和刚打开时位置相同，说明它仍对齐，别把刚显示的键盘提示立即关掉。
  const origin = anchor.getBoundingClientRect()
  document.addEventListener('scroll', event => {
    if (panel?.()?.contains(event.target as Node)) return
    const now = anchor.getBoundingClientRect()
    if (origin.left !== now.left || origin.top !== now.top) close()
  }, options)
  window.addEventListener('resize', close, options)
  window.addEventListener('blur', close, options)
}

// 旧元素离开或卸载时，只关闭它自己的提示，不影响刚刚切换过去的新提示。
export function dismissInspection(anchor: HTMLElement | null) {
  if (current?.anchor === anchor) current.close()
}
