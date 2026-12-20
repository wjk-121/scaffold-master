import { shallowRef, type ObjectDirective, type VNodeChild } from 'vue'
import { dismissInspection, inspect } from '@/composables/inspection'
import type { HintSide } from '@/utils/inspection'

// 操作按钮传说明文字，头像传只读名片。省略文字只读取当前元素已展示的文本。
interface Card {
  action: boolean
  render: () => VNodeChild
  width: number
  placement: HintSide
  delay: number
}
type Source = string | Card | undefined
interface Hint {
  anchor: HTMLElement
  text?: string
  card?: Card
  side: HintSide
}
export const hint = shallowRef<Hint>()
export const hintPanel = shallowRef<HTMLElement | null>(null)
export const hintId = 'scaffold-hint'
let leaveTimer = 0

// 留一点时间跨过按钮和浮层中间的空隙，方便移进名片选中文字。
export function keepHint() {
  clearTimeout(leaveTimer)
}
export function leaveHint() {
  keepHint()
  const anchor = hint.value?.anchor
  if (anchor) leaveTimer = window.setTimeout(() => dismissInspection(anchor), 120)
}

// 用实际排版宽度判断，不能按字符数猜，中英文和数字占的宽度不同。
const clipped = (el: HTMLElement) => el.clientWidth > 0 && el.scrollWidth > el.clientWidth

// 绑定到原来的元素，不额外包一层，保留按钮权限、表格布局、侧栏选中条和原有点击事件。
function bindHint(el: HTMLElement, initial: Source, modifiers: Partial<Record<string, boolean>>) {
  const { overflow, right } = modifiers
  const controller = new AbortController()
  const { signal } = controller
  let source = initial
  const isAction = () => modifiers.action || (typeof source === 'object' && source.action)
  let timer = 0
  let touch: { x: number; y: number } | undefined
  let suppressClick = false
  const cancel = () => clearTimeout(timer)
  const close = () => {
    cancel()
    dismissInspection(el)
  }
  const refresh = (value: Source) => {
    if (overflow && hint.value?.anchor === el && el.textContent !== hint.value.text) close()
    if (source !== value || el.matches(':disabled')) close()
    source = value
  }

  // 内容按触发时的状态取得。用普通文本插值，不解析单元格里的 HTML。
  function show() {
    cancel()
    if (!el.isConnected || el.matches(':disabled') || (overflow && !clipped(el))) return
    const card = typeof source === 'object' ? source : undefined
    const text = overflow ? el.textContent ?? '' : typeof source === 'string' ? source : ''
    if (!card && !text.trim()) return
    keepHint()
    if (hint.value?.anchor === el) return
    const previous = el.getAttribute('aria-describedby')
    inspect(el, () => {
      keepHint()
      hint.value = undefined
      if (previous) el.setAttribute('aria-describedby', previous)
      else el.removeAttribute('aria-describedby')
    }, () => hintPanel.value)
    if (!overflow && el.getAttribute('aria-label') !== text) {
      el.setAttribute('aria-describedby', [previous, hintId].filter(Boolean).join(' '))
    }
    hint.value = { anchor: el, text, card, side: card?.placement ?? (right ? 'right' : 'top') }
  }

  // 鼠标经过不打扰，停稳再展开。键盘 Tab 聚焦直接展开，触摸产生的焦点交给点按逻辑。
  el.addEventListener('pointerenter', event => {
    if (event.pointerType !== 'mouse') return
    cancel()
    if (hint.value?.anchor === el) keepHint()
    else timer = window.setTimeout(show, typeof source === 'object' ? source.delay : 300)
  }, { signal })
  el.addEventListener('pointerleave', event => {
    if (event.pointerType !== 'mouse') return
    cancel()
    if (hint.value?.anchor === el) leaveHint()
  }, { signal })
  el.addEventListener('focus', () => {
    if (!touch && el.matches(':focus-visible')) show()
  }, { signal })
  el.addEventListener('blur', event => {
    if (!hintPanel.value || event.relatedTarget !== hintPanel.value) close()
  }, { signal })
  el.addEventListener('keydown', event => {
    suppressClick = false
    touch = undefined
    if (overflow && (event.key === 'Enter' || event.key === ' ')) {
      event.preventDefault()
      show()
    }
  }, { signal })

  // 触屏滚动或系统取消手势时停止计时。仅操作按钮需要长按，普通点按照常执行。
  el.addEventListener('pointerdown', event => {
    cancel()
    suppressClick = false
    touch = undefined
    if (event.pointerType === 'mouse' || !event.isPrimary || event.button !== 0) return
    touch = { x: event.clientX, y: event.clientY }
    if (isAction() && source) timer = window.setTimeout(() => {
      suppressClick = true
      show()
    }, 500)
  }, { signal })
  el.addEventListener('pointermove', event => {
    if (touch && event.pointerType !== 'mouse' && Math.hypot(event.clientX - touch.x, event.clientY - touch.y) > 8) {
      suppressClick = true
      close()
    }
  }, { signal })
  el.addEventListener('pointercancel', () => {
    touch = undefined
    close()
  }, { signal })
  el.addEventListener('pointerup', cancel, { signal })
  el.addEventListener('contextmenu', event => {
    if (touch && isAction() && source) event.preventDefault()
  }, { signal })
  // 捕获阶段先吃掉长按后浏览器补发的 click，尤其不能让删除、重置等操作误执行。
  el.addEventListener('click', event => {
    const tapped = Boolean(touch)
    touch = undefined
    if (suppressClick) {
      suppressClick = false
      event.preventDefault()
      event.stopImmediatePropagation()
      return
    }
    if (isAction()) return close()
    if (overflow && (!tapped || !clipped(el))) return
    event.stopPropagation()
    if (tapped && hint.value?.anchor === el) close()
    else show()
  }, { capture: true, signal })

  return {
    refresh,
    destroy() {
      close()
      controller.abort()
    },
  }
}

// 全表共用一个尺寸观察器，只为确实有省略号的单元格绑定交互和 Tab 焦点。
const bindings = new WeakMap<HTMLElement, ReturnType<typeof bindHint>>()
function unbind(el: HTMLElement) {
  bindings.get(el)?.destroy()
  bindings.delete(el)
}
function updateOverflow(el: HTMLElement) {
  const needed = clipped(el)
  el.classList.toggle('has-full-text', needed)
  if (!needed) {
    el.removeAttribute('tabindex')
    unbind(el)
    return
  }
  el.tabIndex = 0
  if (!bindings.has(el)) bindings.set(el, bindHint(el, undefined, { overflow: true }))
  else bindings.get(el)?.refresh(undefined)
}
const sizes = new ResizeObserver(entries => entries.forEach(entry => updateOverflow(entry.target as HTMLElement)))

// Vue 复用表格行时同步文案，离开页面时释放观察器、事件和计时器。
export const vHint: ObjectDirective<HTMLElement, Source> = {
  mounted(el, binding) {
    if (binding.modifiers.overflow) sizes.observe(el)
    else bindings.set(el, bindHint(el, binding.value, binding.modifiers))
  },
  updated(el, binding) {
    if (binding.modifiers.overflow) updateOverflow(el)
    else bindings.get(el)?.refresh(binding.value)
  },
  beforeUnmount(el) {
    sizes.unobserve(el)
    unbind(el)
  },
}
