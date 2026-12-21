<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import type { Notice, NoticeSource, NoticePreferences } from '@/api'
import { Button, Drawer, EmptyState, IconButton, Modal, Segmented, Tag, TaskStatus } from '@/components/ui'
import { noticeModes, noticeRevision } from '@/composables/notice'
import { useTask } from '@/composables/task'
import { toastError } from '@/composables/toast'
import NoticeBanner from './NoticeBanner.vue'

const props = defineProps<{ source: NoticeSource; preferences?: NoticePreferences; preparing?: boolean }>()
const rows = ref<Notice[]>([])
const task = useTask()
const drawer = ref(false)
const detail = ref<Notice>()
const saving = ref(false)
const unread = computed(() => rows.value.filter(item => !item.read))
const statics = computed(() => unread.value.filter(item => item.mode === 'static'))
const scrolling = computed(() => unread.value.filter(item => item.mode === 'scroll'))
const filters = [
  { label: '全部', value: 'all' }, { label: '未读', value: 'unread' }, { label: '已读', value: 'read' },
]
const filter = ref('all')
const visible = computed(() => filter.value === 'all' ? rows.value : rows.value.filter(item => item.read === (filter.value === 'read')))
function modeLabel(item: Notice) {
  return noticeModes.find(mode => mode.value === item.mode)?.label
}

// 首次进入后台最多自动展示一条最新未读弹窗。切换菜单、刷新列表和稍后阅读都不连弹。
let active = true
// 资料与公告并行读取。自动提醒只在两者都就绪后判断一次，改偏好或重开列表不会补弹。
const initialPending = ref(false)
function showInitial() {
  if (!initialPending.value || props.preparing) return
  initialPending.value = false
  if (props.preferences?.popup === false || drawer.value || detail.value || document.querySelector('[aria-modal="true"]')) return
  detail.value = unread.value.find(item => item.mode === 'popup')
}
watch(() => props.preparing, showInitial)
function load(initial = false) {
  if (saving.value || !active) return
  return task.run(({ signal }) => props.source.list(signal), result => {
    rows.value = result
    if (initial) {
      initialPending.value = true
      showInitial()
    }
  }, () => {
    rows.value = []
    detail.value = undefined
  })
}

function open() {
  initialPending.value = false
  filter.value = 'all'
  drawer.value = true
  load()
}

// 详情固定为打开时的那一版。关闭、按 Esc、稍后阅读都不写已读，只有服务器成功确认后才减少角标。
async function acknowledge() {
  const item = detail.value
  if (!item || saving.value || item.read) return
  saving.value = true
  // 防止先前未结束的查询覆盖刚刚确认的结果。
  if (task.loading) task.reset()
  try {
    await props.source.acknowledge(item)
    if (!active) return
    const current = rows.value.find(row => row.id === item.id && row.version === item.version)
    if (current) current.read = true
    detail.value = undefined
  } catch (error) {
    if (!active) return
    toastError(error, '确认失败，请刷新公告后重试')
    detail.value = undefined
    drawer.value = true
    filter.value = 'all'
  } finally {
    saving.value = false
    if (active) load()
  }
}

// 切回浏览器和本机发布后刷新，不在后台反复轮询。用户正在阅读时保留原文，由服务端核对版本。
function onFocus() {
  if (!detail.value && !task.loading) load()
}
watch(noticeRevision, () => load())
onMounted(() => {
  load(true)
  window.addEventListener('focus', onFocus)
})
onBeforeUnmount(() => {
  active = false
  window.removeEventListener('focus', onFocus)
})
defineExpose({ open, unread: computed(() => unread.value.length) })
</script>

<template>
  <!-- 首页和业务页公用横幅开始。每种样式至多一行，没有未读时不占空间。 -->
  <section v-if="!preparing && preferences?.banners !== false && (statics.length || scrolling.length)" class="notice-banners" aria-label="未读公告">
    <NoticeBanner v-if="statics.length" :items="statics" :covered="drawer || !!detail" @show="detail = $event" />
    <NoticeBanner v-if="scrolling.length" :key="String(preferences?.moving)" :items="scrolling" :scrolling="preferences?.moving !== false" :covered="drawer || !!detail" @show="detail = $event" />
  </section>
  <!-- 公用横幅结束 -->

  <!-- 公告中心开始。即使公告加载失败，其他业务页面也仍可以使用。 -->
  <Drawer :open="drawer" title="公告中心" :sub="`共 ${rows.length} 条，${unread.length} 条未读`" @close="drawer = false">
    <div class="notice-tools">
      <Segmented v-model="filter" :options="filters" label="阅读状态" />
      <IconButton name="refresh" label="刷新公告" :loading="task.loading" @click="load()" />
    </div>
    <TaskStatus :task="task" label="公告" />
    <EmptyState v-if="!visible.length && !task.loading && !task.error" icon="bell" :title="filter === 'all' ? '暂无公告' : filter === 'read' ? '暂无已读公告' : '没有未读公告'" />
    <button v-for="item in visible" :key="item.id" type="button" class="notice-item" @click="detail = item">
      <span class="notice-meta">
        <Tag :tone="item.read ? 'neutral' : 'info'" dot>{{ item.read ? '已读' : '未读' }}</Tag>
        {{ modeLabel(item) }} · {{ item.updated }}
      </span>
      <strong>{{ item.title }}</strong>
      <span class="notice-excerpt">{{ item.body }}</span>
    </button>
  </Drawer>
  <!-- 公告中心结束 -->

  <!-- 详情开始。只用纯文本显示管理员填写的内容，保留换行并让长链接折行。 -->
  <Modal :open="!!detail" :title="detail?.title" :sub="detail ? modeLabel(detail) + ' · ' + detail.updated : ''" @close="!saving && (detail = undefined)">
    <div class="notice-body">{{ detail?.body }}</div>
    <template #footer>
      <Button :disabled="saving" @click="detail = undefined">{{ detail?.read ? '关闭' : '稍后阅读' }}</Button>
      <Button v-if="detail && !detail.read" variant="primary" :loading="saving" @click="acknowledge">我已阅读</Button>
    </template>
  </Modal>
  <!-- 详情结束 -->
</template>

<style scoped>
/* 和业务页的左右留白对齐。两种横幅之间只留 8 像素，减少对列表高度的占用。 */
.notice-banners { display: grid; gap: 8px; padding: 16px 28px 0; min-width: 0; grid-template-columns: minmax(0, 1fr); }
@media (max-width: 820px) { .notice-banners { padding: 12px 16px 0; } }
/* 抽屉使用现有主题色。列表只保留一行摘要，详情内完整展示正文。 */
.notice-tools, .notice-meta { display: flex; align-items: center; gap: 10px; flex-wrap: wrap; }
.notice-tools { justify-content: space-between; margin-bottom: 8px; }
.notice-meta { font-size: 12px; color: var(--ink-muted); }
.notice-item { width: 100%; display: grid; grid-template-columns: minmax(0, 1fr); gap: 8px; padding: 16px 8px; text-align: left; color: var(--ink); border-bottom: 1px solid var(--line); cursor: pointer; overflow-wrap: anywhere; }
.notice-item:hover, .notice-item:focus-visible { background: var(--blue-soft); }
.notice-excerpt { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--ink-muted); }
.notice-body { white-space: pre-wrap; overflow-wrap: anywhere; line-height: 1.85; color: var(--ink); }
/* 弹窗传送到页面根节点，只给含公告正文的窗口补长标题和窄屏换行。 */
:global(.modal:has(.notice-body)) { min-width: 0; overflow-wrap: anywhere; }
:global(.modal:has(.notice-body) .modal-foot) { flex-wrap: wrap; }
</style>
