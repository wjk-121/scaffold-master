<script setup lang="ts">
import { watch } from 'vue'
import { floatingLayerFor } from '@/composables/focus'
import { gsap, overlayEnter, overlayLeave } from '@/composables/motion'
import { hint, hintId, hintPanel, keepHint, leaveHint } from '@/directives/hint'
import { placeHint } from '@/utils/inspection'

// 全站只挂载一块玻璃浮层。等真实文字排完版再定位，避免靠近边缘时先闪到屏幕外。
watch(hint, (active, _, cleanup) => {
  const panel = hintPanel.value
  if (!active || !panel) return
  const anchor = active.anchor
  const align = () => {
    const root = document.documentElement
    const position = placeHint(anchor.getBoundingClientRect(), {
      width: panel.offsetWidth,
      height: panel.scrollHeight + 2,
    }, { width: root.clientWidth, height: root.clientHeight }, active.side)
    panel.style.left = position.left + 'px'
    panel.style.top = position.top + 'px'
    panel.style.maxHeight = position.maxHeight + 'px'
    panel.style.zIndex = String(floatingLayerFor(anchor))
  }
  panel.scrollTop = 0
  align()
  const observer = new ResizeObserver(align)
  observer.observe(anchor)
  observer.observe(panel)
  cleanup(() => observer.disconnect())
}, { flush: 'post' })

// 退场时立即让出鼠标和辅助阅读焦点，快速切换不会有两块可操作的提示叠在一起。
function leave(el: Element, done: () => void) {
  gsap.killTweensOf(el)
  el.setAttribute('aria-hidden', 'true')
  el.removeAttribute('id')
  overlayLeave(el, done, 'pop')
}
</script>

<template>
  <!-- 全局提示开始，Teleport 让提示不被横向滚动的表格或抽屉裁掉 -->
  <Teleport to="body">
    <Transition :css="false" @enter="(el, done) => overlayEnter(el, done, 'pop')" @leave="leave">
      <div
        v-if="hint"
        :id="hintId"
        ref="hintPanel"
        role="tooltip"
        class="hovercard m-float"
        :class="{ 'is-text': !hint.card }"
        :style="{ width: hint.card ? hint.card.width + 'px' : undefined }"
        @pointerenter="keepHint"
        @pointerleave="event => { if (event.pointerType === 'mouse') leaveHint() }"
      >
        <component :is="hint.card.render" v-if="hint.card" />
        <template v-else>{{ hint.text }}</template>
      </div>
    </Transition>
  </Teleport>
  <!-- 全局提示结束 -->
</template>
