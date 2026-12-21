<script setup lang="ts">
import { computed } from 'vue'
import type { TaskState } from '@/composables/task'
import { formatBytes, progressPercent } from '@/utils/progress'
import Button from './Button.vue'
import Icon from '@/components/Icon.vue'
import ProgressBar from './ProgressBar.vue'

const props = defineProps<{
  task: TaskState
  label: string
  download?: boolean
  /** 纯骨架屏区域已有占位，第一秒无需再叠加一条动画。 */
  skeleton?: boolean
}>()

// 有旧值时明确提示更新时间。文件每次单独下载，不能把上次导出的时间当成这次的结果。
const stale = computed(() => !props.download && !!props.task.updatedAt)
const updated = computed(() => new Date(props.task.updatedAt).toLocaleTimeString('zh-CN', { hour12: false }))
const percent = computed(() => progressPercent(props.task.received, props.task.total))
const title = computed(() => {
  const { task, label, download } = props
  if (task.cancelled) return download ? '已停止接收文件' : '已停止等待'
  if (task.error) return download ? '导出失败' : label + (stale.value ? '刷新失败' : '加载失败')
  if (download) return task.received === undefined ? '正在生成导出文件' : '正在接收文件'
  return (stale.value ? '正在刷新' : '正在加载') + label
})
</script>

<template>
  <!-- 局部等待开始。只显示当前区域的状态，超过三秒才提供停止等待的操作。 -->
  <div v-if="task.visible" class="task-status">
    <div v-if="task.seconds || download" class="task-line">
      <div class="task-copy">
        <span role="status">{{ title }}…</span>
        <span v-if="task.received !== undefined" class="tnum">{{ formatBytes(task.received) }}<template v-if="task.total"> / {{ formatBytes(task.total) }} · {{ percent }}%</template></span>
        <span v-if="task.seconds >= 3" class="tnum">已等待 {{ task.seconds }} 秒</span>
        <span v-if="task.seconds >= 10">{{ download ? '请留在当前页面，离开会中断下载' : '响应较慢，可以停止等待后重试' }}</span>
      </div>
      <Button v-if="download || task.seconds >= 3" variant="text" size="sm" @click="task.cancel()">{{ download ? '停止接收' : '停止等待' }}</Button>
    </div>
    <ProgressBar v-if="!skeleton || task.seconds" :label="title" :done="task.received" :total="task.total" />
  </div>
  <!-- 局部等待结束 -->

  <!-- 异常与恢复开始。提示留在原区域，重试沿用原请求，停止接收不能声称服务端已经取消。 -->
  <div v-else-if="task.error" class="task-line task-error" :class="{ 'is-stopped': task.cancelled }">
    <Icon :name="task.cancelled ? 'clock' : 'alert'" :size="18" />
    <div class="task-copy" role="status">
      <strong>{{ title }}</strong>
      <span v-if="!task.cancelled">{{ task.error }}</span>
      <span v-if="stale">仍显示上次的结果（{{ updated }}）</span>
      <span v-if="download && task.cancelled">已接收 {{ formatBytes(task.received ?? 0) }}，未保存文件</span>
    </div>
    <Button variant="secondary" icon="refresh" size="sm" @click="task.retry()">重试</Button>
    <Button v-if="download" variant="text" size="sm" @click="task.reset()">关闭</Button>
  </div>
  <!-- 异常与恢复结束 -->
</template>
