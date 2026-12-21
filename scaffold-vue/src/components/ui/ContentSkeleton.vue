<script setup lang="ts">
import type { TaskState } from '@/composables/task'

// 加载前保留布局高度。慢请求才点亮占位，失败时交给同区域的 TaskStatus 说明原因。
withDefaults(defineProps<{ task: TaskState; rows?: number; fallback?: string }>(), { rows: 3 })
</script>

<template>
  <!-- 内容占位开始，沿用表格的骨架配色及减少动态设置 -->
  <div v-if="task.loading" class="content-skeleton" aria-hidden="true" :style="{ visibility: task.visible ? 'visible' : 'hidden' }">
    <span v-for="index in rows" :key="index" class="skeleton" />
  </div>
  <p v-else-if="task.error && fallback" class="soft">{{ fallback }}</p>
  <!-- 内容占位结束 -->
</template>
