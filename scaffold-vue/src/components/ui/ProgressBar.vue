<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { runProgressMotion } from '@/composables/motion'
import { progressPercent } from '@/utils/progress'

// 同一个条既能接收字节，也能接收已处理条数。没有总量时不向读屏软件报一个虚构的数值。
const props = defineProps<{ label: string; done?: number; total?: number }>()
const percent = computed(() => progressPercent(props.done, props.total))
const fill = ref<HTMLElement | null>(null)
watch([fill, percent], ([el, value], _, cleanup) => {
  if (el && value === undefined) cleanup(runProgressMotion(el))
}, { flush: 'post' })
</script>

<template>
  <!-- 进度槽开始，只有确定了总量才从左向右填满 -->
  <div class="task-track" role="progressbar" :aria-label="label" :aria-valuenow="percent" aria-valuemin="0" aria-valuemax="100">
    <span ref="fill" :class="{ 'is-indefinite': percent === undefined }" :style="percent === undefined ? {} : { width: percent + '%' }" />
  </div>
  <!-- 进度槽结束 -->
</template>
