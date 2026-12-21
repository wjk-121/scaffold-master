<script setup lang="ts">
import { computed } from 'vue'
import { AVATAR_TINTS } from '@/data'

const props = withDefaults(defineProps<{
  name?: string
  src?: string
  size?: number
}>(), {
  name: '',
  size: 32,
})

// 中文名取后两字，英文名取首字母
const text = computed(() => {
  const name = (props.name || '?').trim()
  return /^[\x00-\x7f]+$/.test(name) ? name.charAt(0).toUpperCase() : name.slice(-2)
})
const tint = computed(() => {
  let hash = 0
  for (const ch of props.name) hash = (hash * 31 + ch.charCodeAt(0)) >>> 0
  return AVATAR_TINTS[hash % AVATAR_TINTS.length]
})
</script>

<template>
  <span
    class="avatar"
    :style="{ width: `${size}px`, height: `${size}px`, fontSize: `${Math.round(size * 0.36)}px`, background: tint }"
    aria-hidden="true"
  >
    <!-- 只显示已处理的本人头像。其他页面未传图片时继续显示原来的姓名与配色。 -->
    <img v-if="src" :src="src" alt="" class="avatar-picture" />
    <template v-else>{{ text }}</template>
  </span>
</template>

<style scoped>
/* 和原文字头像共用圆形边界，替换图片时保持行高不变。 */
.avatar-picture { width: 100%; height: 100%; border-radius: inherit; object-fit: cover; }
</style>
