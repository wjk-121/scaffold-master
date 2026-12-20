<script setup lang="ts">
import { onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { gsap, motionSkipped } from '@/composables/motion'

// 图表负责提供数据点的位置，这里统一排版和移动。没有第二条数据时不显示空行，0 必须保留。
const props = defineProps<{
  x: number
  y: number
  label: string
  primaryLabel: string
  value: number
  secondaryLabel?: string
  secondary?: number
  unit: string
}>()
const tip = ref<HTMLElement | null>(null)
let moveX: ((v: number) => void) | undefined
let moveY: ((v: number) => void) | undefined

// 正常放在数据点上方，接近图表顶部时放在下方。先读实际宽高，再限制在图表内部。
function align() {
  const el = tip.value
  const plot = el?.parentElement
  if (!el || !plot) return
  const x = Math.max(0, Math.min(props.x - el.offsetWidth / 2, plot.clientWidth - el.offsetWidth))
  const above = props.y - el.offsetHeight - 12
  const y = Math.max(0, Math.min(above >= 0 ? above : props.y + 12, plot.clientHeight - el.offsetHeight))
  if (motionSkipped()) {
    gsap.killTweensOf(el)
    moveX = moveY = undefined
    gsap.set(el, { x, y })
  } else if (!moveX || !moveY) {
    gsap.set(el, { x, y })
    moveX = gsap.quickTo(el, 'x', { duration: 0.32, ease: 'power3.out' })
    moveY = gsap.quickTo(el, 'y', { duration: 0.32, ease: 'power3.out' })
  } else {
    moveX(x)
    moveY(y)
  }
}
onMounted(align)
watch(props, align, { flush: 'post' })
onBeforeUnmount(() => { if (tip.value) gsap.killTweensOf(tip.value) })
</script>

<template>
  <!-- 图表读数开始，读屏软件从外层的当前值获取相同内容 -->
  <div ref="tip" class="trend-tip m-float" aria-hidden="true">
    <span class="eyebrow">{{ label }}</span>
    <span class="trend-tip-row"><i class="tip-key" />{{ primaryLabel }}<b class="tnum">{{ value }}{{ unit }}</b></span>
    <span v-if="secondary != null" class="trend-tip-row"><i class="tip-key is-secondary" />{{ secondaryLabel }}<b class="tnum">{{ secondary }}{{ unit }}</b></span>
  </div>
  <!-- 图表读数结束 -->
</template>
