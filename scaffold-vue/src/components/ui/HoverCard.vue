<script setup lang="ts">
import { computed, useSlots } from 'vue'
import { vHint } from '@/directives/hint'

// 名片保留原来的插槽用法，统一交给全站提示层定位。触发器里只放头像等展示内容。
const props = withDefaults(defineProps<{
  label?: string
  action?: boolean
  delay?: number
  placement?: 'bottom' | 'top'
  width?: number
}>(), {
  label: '查看详情',
  delay: 300,
  placement: 'bottom',
  width: 260,
})
const slots = useSlots()
const card = computed(() => ({
  render: () => slots.card?.(),
  width: props.width,
  placement: props.placement,
  delay: props.delay,
  action: props.action,
}))
</script>

<template>
  <!-- 名片入口开始，用按钮让键盘和触屏都能打开，且不触发看板拖动 -->
  <button v-hint="card" type="button" :class="{ 'hovercard-trigger': !action }" :aria-label="label"><slot /></button>
  <!-- 名片入口结束 -->
</template>
