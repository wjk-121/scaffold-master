import { watch, type Ref } from 'vue'
import { autoUpdate, computePosition, flip, hide, offset, shift, size } from '@floating-ui/dom'
import { floatingLayerFor } from './focus'

// 菜单里的搜索框挂在 body 下。打开命令搜索前先收起菜单，让焦点记住原来的按钮。
let closeActive: (() => void) | undefined
export function dismissAnchoredMenu() {
  closeActive?.()
}

// 下拉框和头像菜单共用 Floating UI 计算可见空间。项目只规定宽度、间距和需要关闭的时机。
export function useAnchoredMenu(
  open: Ref<boolean>, anchor: Ref<HTMLElement | null>, panel: Ref<HTMLElement | null>,
  options: { minWidth: number; align?: 'end'; maxHeight?: number },
) {
  // 等 Vue 挂好两个元素再开始定位。快速关闭、换页或更换触发按钮时统一释放监听。
  watch([open, anchor, panel], ([visible, trigger, popup], _, cleanup) => {
    if (!visible || !trigger || !popup) return
    const controller = new AbortController()
    const { signal } = controller
    let version = 0
    const place = () => {
      // 同一次滚动可能触发多次重算。只用最后一次结果，退场期间不再改动元素。
      const current = ++version
      const valid = () => !signal.aborted && current === version && open.value
      void computePosition(trigger, popup, {
        strategy: 'fixed',
        placement: options.align === 'end' ? 'bottom-end' : 'bottom-start',
        middleware: [
          // 与按钮隔 6 像素，屏幕边缘留 8 像素。下方不足时尝试上方，宽度不足时允许缩窄。
          offset(6), flip({ padding: 8 }), shift({ padding: 8 }),
          size({ padding: 8, apply({ availableWidth, availableHeight, rects, elements }) {
            if (!valid()) return
            const width = Math.max(rects.reference.width, options.minWidth)
            elements.floating.style.width = Math.max(0, Math.min(availableWidth, width)) + 'px'
            elements.floating.style.maxHeight = Math.max(0, Math.min(availableHeight, options.maxHeight ?? Infinity)) + 'px'
          } }),
          hide(),
        ],
      }).then(({ x, y, middlewareData }) => {
        if (!valid()) return
        if (middlewareData.hide?.referenceHidden) {
          open.value = false
          return
        }
        // 只设置坐标，给原有 GSAP 进出动画保留 transform。
        Object.assign(popup.style, { left: x + 'px', top: y + 'px', zIndex: String(floatingLayerFor(trigger)) })
      })
    }

    // 点到别处或键盘切到其他控件时收起。点击内部搜索框、长列表和滚动条时保持展开。
    const outside = (event: Event) => {
      const target = event.target as Node
      if (!trigger.contains(target) && !popup.contains(target)) open.value = false
    }
    const close = () => {
      open.value = false
      trigger.focus({ preventScroll: true })
    }
    closeActive = close
    document.addEventListener('pointerdown', outside, { capture: true, signal })
    document.addEventListener('focusin', outside, { signal })
    const stop = autoUpdate(trigger, popup, place)
    cleanup(() => {
      if (closeActive === close) closeActive = undefined
      controller.abort()
      stop()
    })
  }, { flush: 'post' })
}
