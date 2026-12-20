<script setup lang="ts">
import { computed } from 'vue'
import { vHint } from '@/directives/hint'

/* 环比胶囊：上升青柠、下降红、持平中性；上一周期为 0（fresh）时显示「新增」中性态，不给出误导的百分比 */
const props = withDefaults(defineProps<{
  value: number | null | undefined
  /** 显式方向；不传则按 value 正负判断 */
  up?: boolean | null
  fresh?: boolean
  suffix?: string
  label?: string
}>(), {
  up: null,
  fresh: false,
  suffix: '%',
})

const dir = computed(() => {
  if (props.fresh) return 'new'
  const v = Number(props.value ?? 0)
  if (!v) return 'flat'
  if (props.up === null) return v > 0 ? 'up' : 'down'
  return props.up ? 'up' : 'down'
})
const text = computed(() => {
  if (props.fresh) return '新增'
  if (props.value == null) return '—'
  const v = Math.abs(Number(props.value ?? 0))
  const sign = dir.value === 'up' ? '+' : dir.value === 'down' ? '−' : '±'
  return `${sign}${Number.isInteger(v) ? v : v.toFixed(1)}${props.suffix}`
})

// 百分比的比较区间由业务页面说明。没有上期基数时解释“新增”，未取到数据时不报持平。
const detail = computed(() => {
  const period = props.label || '较上一周期'
  if (props.fresh) return `${period}，上期为 0，本期有新增，无法计算增幅。`
  if (props.value == null) return '暂无可比较的数据'
  if (dir.value === 'flat') return `${period}，数值持平。`
  return `${period}，${dir.value === 'up' ? '上升' : '下降'} ${text.value.slice(1)}。`
})
</script>

<template>
  <button v-hint="detail" type="button" :class="['delta-pill', `is-${dir}`]">
    <svg width="8" height="8" viewBox="0 0 8 8" aria-hidden="true">
      <path v-if="dir === 'up'" d="M4 1.2 7 6H1z" fill="currentColor" />
      <path v-else-if="dir === 'down'" d="M4 6.8 1 2h6z" fill="currentColor" />
      <circle v-else-if="dir === 'new'" cx="4" cy="4" r="2.2" fill="currentColor" />
      <rect v-else x="1" y="3.3" width="6" height="1.4" rx=".7" fill="currentColor" />
    </svg>
    <span class="tnum">{{ text }}</span>
    <span v-if="label" class="sr-only">{{ label }}</span>
  </button>
</template>
