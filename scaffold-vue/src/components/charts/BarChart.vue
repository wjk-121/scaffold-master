<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, ref, watch, watchPostEffect } from 'vue'
import { gsap, motionSkipped, EASE } from '@/composables/motion'
import { useChartCursor } from '@/composables/chartCursor'
import ChartReadout from './ChartReadout.vue'

/* 柱状图：柱子从基线生长（结 Crystallize），highlight 柱用斜线填充表示「当前」。
   失败部分叠在柱顶，红色细段。悬停显示准星与读数。 */
const props = withDefaults(defineProps<{
  values: number[]
  labels: string[]
  failed?: number[]
  highlight?: number | null
  height?: number
  unit?: string
}>(), {
  failed: () => [],
  highlight: null,
  height: 168,
  unit: '',
})

const box = ref<HTMLElement | null>(null)
const bars = ref<HTMLElement | null>(null)
const pointLabel = (index: number) => props.labels[index] || `第 ${index + 1} 项`
const { hover, read, cursorAttrs } = useChartCursor(
  box, () => props.values.length, () => '柱状图',
  i => `${pointLabel(i)}，总计 ${props.values[i]}${props.unit}`
    + (props.failed[i] != null ? `，失败 ${props.failed[i]}${props.unit}` : ''),
)

// 直接按真实柱位对齐，不猜测网格间距。柱高用未缩放尺寸，入场动画不会把读数带偏。
const point = ref<{ x: number; y: number } | null>(null)
watchPostEffect(() => {
  // 数据刷新可能只改变柱高，不改变柱子的数量，等本次高度更新后再量一次。
  if (hover.value === null || props.values[hover.value] == null) {
    point.value = null
    return
  }
  const slot = bars.value?.children[hover.value] as HTMLElement | undefined
  const col = slot?.querySelector<HTMLElement>('.bar-col')
  point.value = slot && col ? { x: slot.offsetLeft + slot.offsetWidth / 2, y: slot.offsetTop + col.offsetTop } : null
})
const max = computed(() => Math.max(1, ...props.values))
const peakIndex = computed(() => props.values.indexOf(Math.max(...props.values)))

function grow() {
  const list = bars.value?.querySelectorAll<HTMLElement>('.bar-col')
  if (!list?.length || motionSkipped()) return
  gsap.fromTo(list, { scaleY: 0 }, { scaleY: 1, duration: 0.8, ease: EASE.settle, stagger: { each: 0.05, from: 'start' }, clearProps: 'transform' })
}

let grown = false
watch(() => props.values, (values) => {
  if (grown || !values.length) return
  grown = true
  nextTick(grow)
}, { immediate: true })
onBeforeUnmount(() => gsap.killTweensOf(bars.value?.querySelectorAll('.bar-col') ?? []))
</script>

<template>
  <div ref="box" class="bars" :style="{ height: `${height}px` }" v-bind="cursorAttrs">
    <span v-if="!values.length" class="chart-empty">暂无数据</span>
    <div ref="bars" class="bars-plot" v-show="values.length" aria-hidden="true">
      <div
        v-for="(v, i) in values"
        :key="i"
        :class="['bar-slot', { 'is-hover': hover === i }]"
        @pointermove="event => { if (event.pointerType === 'mouse') read(i) }"
        @click="read(i)"
      >
        <span v-if="hover === null && i === peakIndex && v > 0" class="bar-readout tnum">{{ v }}{{ unit }}</span>
        <div
          :class="['bar-col', { 'is-highlight': i === highlight }]"
          :style="{ height: `${Math.max(v ? 4 : 2, (v / max) * 100)}%` }"
        >
          <span v-if="failed[i]" class="bar-failed" :style="{ height: `${Math.min(100, (failed[i] / Math.max(v, 1)) * 100)}%` }" />
        </div>
      </div>
    </div>
    <div class="bars-labels" aria-hidden="true">
      <span v-for="(_, i) in values" :key="i" :class="{ 'is-highlight': i === highlight }" @click="read(i)"
        @pointermove="event => { if (event.pointerType === 'mouse') read(i) }">{{ pointLabel(i) }}</span>
    </div>
    <!-- 共用读数开始，只有接口给出失败数时才展示该行 -->
    <ChartReadout
      v-if="hover !== null && point"
      :x="point.x" :y="point.y" :label="pointLabel(hover)"
      primary-label="总计" :value="values[hover]" :unit="unit"
      secondary-label="失败" :secondary="failed[hover]"
    />
    <!-- 共用读数结束 -->
  </div>
</template>
