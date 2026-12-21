<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import type { Notice } from '@/api'
import Icon from '@/components/Icon.vue'
import { IconButton } from '@/components/ui'
import { createFrameLoop, prefersReducedMotion } from '@/composables/motion'

const props = defineProps<{ items: Notice[]; scrolling?: boolean; covered: boolean }>()
const emit = defineEmits<{ (e: 'show', item: Notice): void }>()
// 每种展示方式只占一行。按编号记住手动切换的位置，公告撤回后自动回到第一条。
const selected = ref('')
const item = computed(() => props.items.find(row => row.id === selected.value) ?? props.items[0])
function next() {
  const index = props.items.indexOf(item.value)
  selected.value = props.items[(index + 1) % props.items.length].id
}

// 主动暂停和临时暂停分开处理。鼠标离开或焦点移走，不能擅自取消用户手动暂停。
const track = ref<HTMLElement | null>(null)
const line = ref<HTMLElement | null>(null)
const paused = ref(false)
const hovering = ref(false)
const focused = ref(false)
const reduced = ref(prefersReducedMotion())
const motion = window.matchMedia('(prefers-reduced-motion: reduce)')
const syncMotion = () => { reduced.value = motion.matches }
const moving = computed(() => props.scrolling && !reduced.value)
let offset = 0
let distance = 0

// 让第二份文字接在第一份之后，整圈结束时无缝回到起点。短文至少隔开一行的宽度。
function measure() {
  if (!track.value || !line.value) return
  distance = Math.max(track.value.clientWidth, line.value.offsetWidth + 48)
  track.value.style.setProperty('--notice-distance', distance + 'px')
  offset = 0
  line.value.style.transform = ''
}
const loop = createFrameLoop(dt => {
  if (!line.value || !distance) return
  offset = (offset + dt * 36) % distance
  line.value.style.transform = `translate3d(${-offset}px,0,0)`
})
function syncLoop() {
  if (moving.value && !paused.value && !hovering.value && !focused.value && !props.covered) loop.start(track.value)
  else loop.stop()
}
watch([moving, paused, hovering, focused, () => props.covered], syncLoop, { flush: 'post' })
watch([() => item.value?.version, moving], measure, { flush: 'post' })

// 只给滚动条注册尺寸和系统动效监听。静态公告和减少动态模式都可以直接打开全文。
let resize: ResizeObserver | undefined
onMounted(() => {
  if (!props.scrolling) return
  motion.addEventListener('change', syncMotion)
  resize = new ResizeObserver(measure)
  if (track.value) resize.observe(track.value)
  if (line.value) resize.observe(line.value)
  measure()
  syncLoop()
})
onBeforeUnmount(() => {
  loop.stop()
  resize?.disconnect()
  motion.removeEventListener('change', syncMotion)
})
</script>

<template>
  <!-- 横幅开始。文字整行可点击，复本不让读屏软件重复朗读。 -->
  <div v-if="item" class="notice-strip">
    <Icon name="bell" :size="16" />
    <button ref="track" type="button" :class="['notice-track', { moving }]"
      @mouseenter="hovering = true" @mouseleave="hovering = false"
      @focus="focused = true" @blur="focused = false" @click="emit('show', item)">
      <span ref="line" class="notice-line">
        <strong>{{ item.title }}</strong> · {{ item.body }}
        <span v-if="moving" aria-hidden="true" class="notice-copy"><strong>{{ item.title }}</strong> · {{ item.body }}</span>
      </span>
    </button>
    <IconButton v-if="moving" small :name="paused ? 'play' : 'pause'" :label="paused ? '继续滚动' : '暂停滚动'" @click="paused = !paused" />
    <IconButton v-if="items.length > 1" small name="chevronRight" label="下一条公告" @click="next" />
  </div>
  <!-- 横幅结束 -->
</template>

<style scoped>
/* 沿用主题的浅蓝底与正文色。控制条单独占位，长公告不会把暂停按钮挤出手机屏幕。 */
.notice-strip { display: flex; gap: 10px; align-items: center; border-radius: var(--r-sm); padding: 6px 12px; background: var(--blue-soft); color: var(--blue); }
.notice-track { flex: 1; min-width: 0; padding: 6px 0; text-align: left; overflow: hidden; color: var(--ink-muted); cursor: pointer; }
.notice-line { display: block; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.notice-line strong { color: var(--ink); }
.moving .notice-line { position: relative; width: max-content; overflow: visible; text-overflow: clip; }
.notice-copy { position: absolute; top: 0; left: var(--notice-distance); }
</style>
