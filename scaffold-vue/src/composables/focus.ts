import { nextTick, watch, type Ref } from 'vue'

// 中文输入法正在选字时，回车和方向键留给输入法。兼容部分浏览器上报的 229。
export function composingKey(event: KeyboardEvent) {
  return event.isComposing || event.keyCode === 229
}

// 每次按 Tab 时重新取一次可用控件。动态隐藏的字段、禁用的按钮和仅供程序定位的选项不占一个停靠点。
function controls(container: HTMLElement) {
  return Array.from(container.querySelectorAll<HTMLElement>('button, [href], input, select, textarea, [tabindex], [contenteditable="true"]'))
    .filter(el => el.tabIndex >= 0 && !el.matches(':disabled') && !el.closest('[inert]')
      && el.getClientRects().length > 0 && getComputedStyle(el).visibility === 'visible')
}

// 优先听从页面的明确指定，例如危险操作默认落在“取消”。普通表单优先停在能输入的字段。
function focusInside(container: HTMLElement) {
  const items = controls(container)
  const first = items.find(el => el.hasAttribute('autofocus'))
    ?? items.find(el => el.matches('input:not([type=checkbox],[type=radio],[type=file],[readonly]), textarea:not([readonly])'))
    ?? items[0] ?? container
  first.focus({ preventScroll: true })
}

interface FocusScope { container: HTMLElement; restoreTo: HTMLElement | null }
const scopes: FocusScope[] = []

function updateLayers() {
  const base = Number.parseInt(getComputedStyle(document.documentElement).getPropertyValue('--layer-overlay')) || 200
  scopes.forEach((scope, index) => {
    const overlay = scope.container.closest<HTMLElement>('.overlay')
    if (overlay) overlay.style.zIndex = String(base + index * 20)
    scope.container.setAttribute('aria-modal', String(index === scopes.length - 1))
  })
}

/** 下拉框可以 Teleport 到 body，层级仍跟随其所在浮层。 */
export function floatingLayerFor(anchor: HTMLElement | null) {
  const overlay = anchor?.closest<HTMLElement>('.overlay')
  return overlay ? Number(overlay.style.zIndex || getComputedStyle(overlay).zIndex) + 10 : 120
}

export function createFocusTrap(onEscape?: () => void) {
  let scope: FocusScope | null = null

  const isTop = () => Boolean(scope && scopes[scopes.length - 1] === scope)

  function onKey(event: KeyboardEvent) {
    if (!scope || !isTop() || event.defaultPrevented || composingKey(event)) return
    // 下拉、提示已经处理的 Escape 不再关闭外层，长按也只关一层。
    if (event.key === 'Escape' && onEscape) {
      event.preventDefault()
      event.stopImmediatePropagation()
      if (!event.repeat) onEscape()
      return
    }
    if (event.key !== 'Tab') return
    const container = scope.container
    const items = controls(container)
    const index = items.indexOf(document.activeElement as HTMLElement)
    // 等待期间原按钮可能刚刚禁用，或者表单刚切换步骤。此时也不能跳到底下的页面。
    if (index < 0 || index === (event.shiftKey ? 0 : items.length - 1)) {
      event.preventDefault()
      const target = items[event.shiftKey ? items.length - 1 : 0] ?? container
      target.focus()
    }
  }

  return {
    isTop,
    activate(el: HTMLElement | null, opener?: HTMLElement | null) {
      if (!el || scope) return
      // 确认框可能已先把焦点移到“取消”。此时要记住打开前的按钮，不能把“取消”当作返回目标。
      const active = document.activeElement as HTMLElement | null
      const restoreTo = el.contains(active) ? opener ?? null : active
      scope = { container: el, restoreTo }
      scopes.push(scope)
      updateLayers()
      focusInside(el)
      document.addEventListener('keydown', onKey)
    },
    deactivate() {
      document.removeEventListener('keydown', onKey)
      if (!scope) return
      const top = isTop()
      const { restoreTo, container } = scope
      // 外层先退场时，内层接过它的返回目标，避免最后把焦点交给已经消失的按钮。
      for (const other of scopes) {
        if (other.restoreTo && container.contains(other.restoreTo)) other.restoreTo = restoreTo
      }
      scopes.splice(scopes.indexOf(scope), 1)
      scope = null
      updateLayers()
      if (!top) return
      const parent = scopes[scopes.length - 1]?.container
      if (restoreTo?.isConnected && (!parent || parent.contains(restoreTo))) restoreTo.focus({ preventScroll: true })
      if (parent && !parent.contains(document.activeElement)) focusInside(parent)
    },
  }
}

// 弹窗、抽屉和命令搜索共用同一套开关。DOM 挂载前快速关闭或换页就取消本次激活，卸载也走同一个清理入口。
export function useDialogFocus(open: () => boolean, panel: Ref<HTMLElement | null>, close: () => void) {
  const trap = createFocusTrap(close)
  watch(open, (visible, _, cleanup) => {
    if (!visible) return
    const opener = document.activeElement as HTMLElement | null
    let pending = true
    cleanup(() => {
      pending = false
      trap.deactivate()
    })
    nextTick(() => {
      if (pending && open()) trap.activate(panel.value, opener)
    })
  }, { immediate: true })
  return trap.isTop
}
