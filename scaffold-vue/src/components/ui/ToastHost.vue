<script setup lang="ts">
import { computed, ref, onBeforeUnmount, watch } from 'vue'
import { dismissToast, pauseToasts, resumeToasts, toasts, undoToast } from '@/composables/toast'
import Button from './Button.vue'
import { gsap, EASE, prefersReducedMotion } from '@/composables/motion'

// 桌面右上最多三条，手机顶部最多两条，关闭后继续显示待处理的错误。
const query = window.matchMedia('(max-width: 640px)')
const narrow = ref(query.matches)
const hovering = ref(false)
const focused = ref(false)
const paused = computed(() => hovering.value || focused.value)
const visible = computed(() => toasts.slice(narrow.value ? -2 : -3).reverse())
// 关闭最后一条时 DOM 可能没有派发移出事件，让下一条仍能正常计时。
watch(() => toasts.length, count => {
  if (!count) {
    hovering.value = focused.value = false
    resumeToasts()
  }
})
function resize() { narrow.value = query.matches }
query.addEventListener('change', resize)
onBeforeUnmount(() => { query.removeEventListener('change', resize); resumeToasts() })

function enter(el: Element, done: () => void) {
  const card = el.querySelector('.toast')
  if (!card || prefersReducedMotion() || document.hidden) return done()
  // 落定：一次 back.out 的弹入（结 Crystallize）
  gsap.fromTo(card, { opacity: 0, y: -16, scale: 0.9 }, { opacity: 1, y: 0, scale: 1, duration: 0.5, ease: EASE.settle, clearProps: 'transform', onComplete: done })
}
function leave(el: Element, done: () => void) {
  const card = el.querySelector('.toast')
  if (!card || prefersReducedMotion() || document.hidden) return done()
  gsap.to(card, { opacity: 0, y: -8, scale: 0.96, duration: 0.2, ease: EASE.exit, onComplete: done })
}

// 鼠标移出时如果键盘焦点仍在提示内，不要提前消失。
function updatePause(event: PointerEvent | FocusEvent, inside: boolean) {
  if (event instanceof PointerEvent) {
    if (event.pointerType === 'touch') return
    hovering.value = inside
  } else focused.value = inside
  if (paused.value) pauseToasts()
  else resumeToasts()
}
</script>

<template>
  <div
    class="toast-host"
    aria-label="操作提示"
    @pointerenter="updatePause($event, true)"
    @pointerleave="updatePause($event, false)"
    @focusin="updatePause($event, true)"
    @focusout="updatePause($event, false)"
  >
    <!-- 操作提示开始 -->
    <TransitionGroup :css="false" @enter="enter" @leave="leave">
      <div
        v-for="t in visible"
        :key="t.id"
        class="toast-slot"
        :role="t.duration ? 'status' : 'alert'"
        @keydown.esc.stop="dismissToast(t.id)"
      >
        <div :class="['toast', 'm-float', `tone-${t.tone}`, { 'is-paused': paused }]">
          <span class="toast-dot" aria-hidden="true" />
          <span class="toast-msg">{{ t.msg }}</span>
          <!-- 撤销入口开始。沿用原有悬停和键盘聚焦暂停倒计时的规则 -->
          <Button v-if="t.undo" variant="text" size="sm" @click="undoToast(t.id)">撤销</Button>
          <!-- 撤销入口结束 -->
          <button type="button" class="toast-close" aria-label="关闭提示" @click="dismissToast(t.id)">
            <svg class="toast-ring" width="18" height="18" viewBox="0 0 18 18" aria-hidden="true">
              <circle class="ring-track" cx="9" cy="9" r="7" />
              <circle v-if="t.duration" class="ring-time" cx="9" cy="9" r="7" :style="{ animationDuration: `${t.duration}ms` }" />
              <path d="M6.6 6.6l4.8 4.8M11.4 6.6l-4.8 4.8" />
            </svg>
          </button>
        </div>
      </div>
    </TransitionGroup>
    <!-- 操作提示结束 -->
  </div>
</template>
