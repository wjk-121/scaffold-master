<script setup lang="ts">
import { ref, watch } from 'vue'
import IconButton from './IconButton.vue'
import { originAtPointer, overlayEnter, overlayLeave } from '@/composables/motion'
import { useDialogFocus } from '@/composables/focus'

const props = withDefaults(defineProps<{
  open: boolean
  title?: string
  sub?: string
  width?: number
  /** 共享元素来处：传入选择器（如 'tr'），打开时从最近一次被点的该元素生长成抽屉 */
  originFrom?: string
}>(), {
  width: 520,
})
const emit = defineEmits<{ (e: 'close'): void }>()

const panel = ref<HTMLElement | null>(null)
const isTop = useDialogFocus(() => props.open, panel, () => emit('close'))
const titleId = `dt-${Math.random().toString(36).slice(2, 8)}`
// 打开瞬间记录来处；关闭时若该元素仍在页面中就收回原处
let origin: Element | null = null

// 动画沿用原先的触发位置。键盘与焦点交给公共浮层处理。
watch(() => props.open, open => {
  if (open) origin = props.originFrom ? originAtPointer(props.originFrom) : null
}, { immediate: true })

function onOverlay(event: MouseEvent) {
  if (isTop() && event.target === event.currentTarget) emit('close')
}
</script>

<template>
  <Teleport to="body">
    <Transition :css="false" @enter="(el, done) => overlayEnter(el, done, 'drawer', origin)" @leave="(el, done) => overlayLeave(el, done, 'drawer', origin)">
      <div v-if="open" class="overlay drawer-overlay" @mousedown="onOverlay">
        <aside
          ref="panel"
          class="drawer"
          role="dialog"
          tabindex="-1"
          aria-modal="true"
          :aria-labelledby="title ? titleId : undefined"
          :style="{ width: `${width}px` }"
        >
          <header class="drawer-head">
            <div style="min-width: 0">
              <h2 :id="titleId" class="modal-title">{{ title }}</h2>
              <p v-if="sub" class="modal-sub">{{ sub }}</p>
            </div>
            <IconButton name="x" label="关闭" @click="emit('close')" />
          </header>
          <div class="drawer-body"><slot /></div>
          <footer v-if="$slots.footer" class="drawer-foot"><slot name="footer" /></footer>
        </aside>
      </div>
    </Transition>
  </Teleport>
</template>
