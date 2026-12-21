<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import Icon from '@/components/Icon.vue'
import Avatar from '@/components/ui/Avatar.vue'
import { systemApi, type UserRow } from '@/api'
import { pathOf } from '@/composables/auth'
import { availablePages as pages, favorites, useRecentPages } from '@/composables/favorites'
import { appearance } from '@/composables/appearance'
import { overlayEnter, overlayLeave, revealCascade, slideThumb, typeOut } from '@/composables/motion'
import { composingKey, useDialogFocus } from '@/composables/focus'
import { ask, presetQuestions, type AnswerCard, type AnswerChip } from '@/composables/ask'
import { hasPermission } from '@/directives/permission'

/* ============================================================
   命令面板：最近访问 / 页面 / 用户 / 快捷动作 四组结果，
   一块玻璃滑块在结果间移动表示键盘焦点。
   ============================================================ */
const props = defineProps<{ open: boolean }>()
const emit = defineEmits<{
  (e: 'close'): void
  (e: 'action', name: 'profile' | 'appearance' | 'password' | 'logout'): void
}>()

const router = useRouter()
const route = useRoute()
const panel = ref<HTMLElement | null>(null)
const list = ref<HTMLElement | null>(null)
const thumb = ref<HTMLElement | null>(null)
const input = ref<HTMLInputElement | null>(null)
const keyword = ref('')
const active = ref(0)
const users = ref<UserRow[]>([])
const isTop = useDialogFocus(() => props.open, panel, () => emit('close'))

interface Entry { key: string; group: string; label: string; sub?: string; icon?: string; avatar?: string; run: () => void }

/* ── 最近访问：本机记录最近 5 个页面 ── */
const recent = useRecentPages(() => route.path)

const match = (text: string, key: string) => text.toLowerCase().includes(key)

const entries = computed<Entry[]>(() => {
  const key = keyword.value.trim().toLowerCase()
  const out: Entry[] = []
  if (!key) {
    // 收藏只引用当前可见的菜单，保留原来的最近访问、页面和快捷动作。
    pages.value.filter(p => favorites.value.includes(p.path)).forEach(p =>
      out.push({ key: 'f-' + p.key, group: '我的收藏', label: p.label, sub: p.group, icon: p.icon, run: () => go(p.path) }))
    recent.value
      .map(path => pages.value.find(p => p.path === path))
      .filter((p): p is NonNullable<typeof p> => Boolean(p) && p!.path !== route.path)
      .slice(0, 4)
      .forEach(p => out.push({ key: `r-${p.key}`, group: '最近访问', label: p.label, sub: p.group, icon: p.icon, run: () => go(p.path) }))
  }
  pages.value
    .filter(p => !key || match(p.label, key) || match(p.group, key) || p.path.includes(key))
    .forEach(p => out.push({ key: `p-${p.key}`, group: '页面', label: p.label, sub: p.group, icon: p.icon, run: () => go(p.path) }))
  const usersPath = pathOf('system/user/index')
  if (key && usersPath) {
    users.value.forEach(u => out.push({
      key: `u-${u.id}`, group: '用户', label: u.nickname, sub: `@${u.username} · ${u.deptName || '未分配部门'}`, avatar: u.nickname,
      run: () => go(usersPath, { keyword: u.username }),
    }))
  }
  const dark = document.documentElement.dataset.theme === 'dark'
  const actions: Entry[] = [
    { key: 'a-profile', group: '动作', label: '个人中心', sub: '头像、登录设备、通知偏好、收藏', icon: 'user', run: () => act('profile') },
    { key: 'a-theme', group: '动作', label: dark ? '切换到浅色外观' : '切换到深色外观', icon: dark ? 'sun' : 'moon', run: () => { appearance.theme = dark ? 'light' : 'dark'; emit('close') } },
    { key: 'a-appearance', group: '动作', label: '外观设置', sub: '主题、表格密度', icon: 'sliders', run: () => act('appearance') },
    { key: 'a-password', group: '动作', label: '修改密码', icon: 'key', run: () => act('password') },
    { key: 'a-logout', group: '动作', label: '退出登录', icon: 'logout', run: () => act('logout') },
  ]
  actions.filter(a => !key || match(a.label, key) || match(a.sub ?? '', key)).forEach(a => out.push(a))
  return out
})

const grouped = computed(() => {
  const groups: Array<{ name: string; items: Array<Entry & { index: number }> }> = []
  entries.value.forEach((entry, index) => {
    let g = groups.find(x => x.name === entry.group)
    if (!g) groups.push(g = { name: entry.group, items: [] })
    g.items.push({ ...entry, index })
  })
  return groups
})

/* ── 问系统：输入 ? 进入问答模式，预设芯片打字机输入，答案卡级联，芯片可跳转 ── */
const askMode = computed(() => keyword.value.startsWith('?') || keyword.value.startsWith('？'))
const askQuestion = computed(() => keyword.value.replace(/^[?？]/, '').trim())
const askPresets = computed(() => presetQuestions())
const askCards = ref<AnswerCard[] | null>(null)
const askLoading = ref(false)
const askedText = ref('')
const askResults = ref<HTMLElement | null>(null)
let cancelTyping: () => void = () => {}

// 输入变化、退出和重新打开都会使上一次答案失效，避免慢请求把另一道题的答案挤掉。
let questionVersion = 0
function resetAnswer() {
  questionVersion++
  askLoading.value = false
  askCards.value = null
  askedText.value = ''
}
watch(keyword, resetAnswer, { flush: 'sync' })

async function runAsk(text: string) {
  const q = text.trim()
  if (!q || askLoading.value || !props.open) return
  const version = ++questionVersion
  askLoading.value = true
  askedText.value = q
  try {
    const cards = await ask(q)
    if (version !== questionVersion || !props.open) return
    askCards.value = cards
    await nextTick()
    if (version === questionVersion) revealCascade(askResults.value, '.ask-card', 0.09)
  } catch {
    // 只让当前问题提示失败。保留原输入，回车即可重试。
    if (version === questionVersion && props.open) {
      askCards.value = [{ tone: 'warn', title: '暂时无法读取结果', text: '请检查连接后，在输入框按回车重试。' }]
    }
  } finally {
    if (version === questionVersion) askLoading.value = false
  }
}

function typeAsk(question: string) {
  cancelTyping()
  input.value?.focus()
  cancelTyping = typeOut(`?${question}`, (v) => { keyword.value = v }, () => runAsk(question))
}

function openAnswerChip(chip: AnswerChip) {
  if (!chip.to) return
  emit('close')
  router.push(chip.to)
}

/* ── 用户搜索：有用户列表权限时防抖查询 ── */
// 关键词一变就丢弃旧结果，不等新请求发出。问答、空输入和已关闭的面板都不查询用户。
watch([keyword, () => props.open], ([value, open], _, cleanup) => {
  active.value = 0
  users.value = []
  const key = value.trim()
  if (!open || !key || askMode.value || !hasPermission('system:user:list') || !pathOf('system/user/index')) return
  let current = true
  const timer = window.setTimeout(async () => {
    try {
      const page = await systemApi.users.list({ keyword: key, pageNum: 1, pageSize: 5 })
      if (current && props.open && keyword.value === value && hasPermission('system:user:list')) users.value = page.rows
    } catch {
      if (current) users.value = []
    }
  }, 220)
  cleanup(() => { current = false; window.clearTimeout(timer) })
})

function go(path: string, query?: Record<string, string>) {
  emit('close')
  router.push({ path, query })
}
function act(name: 'profile' | 'appearance' | 'password' | 'logout') {
  emit('close')
  emit('action', name)
}

function syncThumb(instant = false) {
  nextTick(() => {
    const el = list.value?.querySelector<HTMLElement>(`[data-index="${active.value}"]`)
    if (!el || !thumb.value) return
    slideThumb(thumb.value, el, 'y', instant)
    el.scrollIntoView({ block: 'nearest' })
  })
}
watch(active, () => syncThumb())
// 新关键词从首项开始。异步插入用户结果时保留键盘正在选的动作，避免回车突然打开同一位置的新结果。
let previousKeyword = ''
watch(entries, (list, previous) => {
  const key = previousKeyword === keyword.value ? previous[active.value]?.key : undefined
  previousKeyword = keyword.value
  const index = list.findIndex(item => item.key === key)
  active.value = Math.max(index, 0)
  syncThumb(true)
})

watch(() => props.open, open => {
  cancelTyping()
  resetAnswer()
  if (!open) return
  keyword.value = ''
  active.value = 0
  users.value = []
  syncThumb(true)
}, { immediate: true })
onBeforeUnmount(() => { cancelTyping(); resetAnswer() })

function onKey(event: KeyboardEvent) {
  // 预设问题、答案按钮自行处理回车，搜索输入框只在选字结束后响应快捷操作。
  if (!isTop() || event.target !== input.value || composingKey(event) || event.defaultPrevented) return
  if (askMode.value) {
    if (event.key === 'Enter') { event.preventDefault(); runAsk(askQuestion.value) }
    return
  }
  const n = entries.value.length
  if (!n) return
  if (event.key === 'ArrowDown') { event.preventDefault(); active.value = (active.value + 1) % n }
  else if (event.key === 'ArrowUp') { event.preventDefault(); active.value = (active.value - 1 + n) % n }
  else if (event.key === 'Enter') { event.preventDefault(); entries.value[active.value]?.run() }
}
</script>

<template>
  <Teleport to="body">
    <Transition :css="false" @enter="(el, done) => overlayEnter(el, done, 'modal')" @leave="(el, done) => overlayLeave(el, done, 'modal')">
      <div v-if="open" class="overlay cmd-overlay" @mousedown.self="emit('close')">
        <div ref="panel" class="modal cmd-panel m-float" role="dialog" aria-modal="true" aria-label="命令面板" tabindex="-1" @keydown="onKey">
          <div class="cmd-input">
            <Icon name="search" :size="18" />
            <input
              ref="input"
              aria-label="搜索页面、用户或动作，输入问号进入问答"
              @input="cancelTyping()"
              v-model="keyword"
              placeholder="搜索页面、用户或动作"
              role="combobox"
              aria-expanded="true"
              aria-controls="cmd-results"
              :aria-activedescendant="!askMode && entries.length ? `cmd-${active}` : undefined"
            />
            <span class="kbd">Esc</span>
          </div>
          <div id="cmd-results" ref="list" class="cmd-results" :role="askMode ? 'region' : 'listbox'">
            <div v-if="askMode" class="cmd-ask">
              <div v-if="!askCards" class="ask-presets">
                <button v-for="p in askPresets" :key="p" type="button" @click="typeAsk(p)">{{ p }}</button>
              </div>
              <p v-if="!askCards" class="cmd-ask-hint faint">输入问题后回车，例如「谁能删除用户」</p>
              <div v-else ref="askResults" class="cmd-ask-results" aria-live="polite">
                <div class="ask-results-head">
                  <span><Icon name="activity" :size="13" />{{ askedText }}</span>
                  <small>本地规则分析</small>
                </div>
                <article v-for="c in askCards" :key="c.title" :class="['ask-card', `tone-${c.tone}`]">
                  <h4>{{ c.title }}</h4>
                  <p>{{ c.text }}</p>
                  <div v-if="c.chips?.length" class="insight-chips">
                    <button v-for="chip in c.chips" :key="chip.key" type="button" :class="['insight-chip', chip.tone ? `tone-${chip.tone}` : '']" @click="openAnswerChip(chip)">
                      {{ chip.label }}<small v-if="chip.sub">{{ chip.sub }}</small>
                    </button>
                  </div>
                </article>
              </div>
              <p v-if="askLoading" class="cmd-ask-hint faint">正在分析…</p>
            </div>
            <template v-else>
            <span v-show="entries.length" ref="thumb" class="cmd-thumb m-pill" aria-hidden="true" />
            <template v-for="g in grouped" :key="g.name">
              <div class="cmd-group eyebrow" role="presentation">{{ g.name }}</div>
              <button
                v-for="item in g.items"
                :id="`cmd-${item.index}`"
                :key="item.key"
                :data-index="item.index"
                type="button"
                role="option"
                :aria-selected="item.index === active"
                :class="['cmd-item', item.index === active && 'is-active']"
                tabindex="-1"
                @pointerenter="active = item.index"
                @click="item.run()"
              >
                <Avatar v-if="item.avatar" :name="item.avatar" :size="30" />
                <span v-else class="cmd-ico m-groove"><Icon :name="item.icon ?? 'file'" :size="16" /></span>
                <span class="cmd-label">{{ item.label }}</span>
                <span v-if="item.sub" class="cmd-sub">{{ item.sub }}</span>
                <Icon name="arrowRight" :size="14" class="cmd-go" />
              </button>
            </template>
            <div v-if="!entries.length" class="select-empty" style="padding: 28px">没有找到匹配的结果</div>
            </template>
          </div>
          <div class="cmd-foot">
            <template v-if="askMode">
              <span><span class="kbd">↵</span> 提问</span>
              <span class="faint">删去 ? 返回搜索</span>
            </template>
            <template v-else>
              <span><span class="kbd">↑</span><span class="kbd">↓</span> 选择</span>
              <span><span class="kbd">↵</span> 打开</span>
              <span><span class="kbd">?</span> 问系统</span>
            </template>
            <span class="spacer" />
            <span class="eyebrow">命令</span>
          </div>
        </div>
      </div>
    </Transition>
  </Teleport>
</template>
