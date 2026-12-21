<script setup lang="ts">
import { computed, nextTick, ref } from 'vue'
import { composingKey } from '@/composables/focus'
import { useAnchoredMenu } from '@/composables/anchoredMenu'
import { useRoute } from 'vue-router'
import Icon from '@/components/Icon.vue'
import IconButton from '@/components/ui/IconButton.vue'
import Avatar from '@/components/ui/Avatar.vue'
import { currentUser } from '@/composables/auth'
import { overlayEnter, overlayLeave } from '@/composables/motion'

defineProps<{ unread: number; hideBadge?: boolean; avatar?: string; nickname?: string }>()
const emit = defineEmits<{
  (e: 'profile'): void
  (e: 'notices'): void
  (e: 'toggle-rail'): void
  (e: 'command'): void
  (e: 'appearance'): void
  (e: 'password'): void
  (e: 'bark'): void
  (e: 'logout'): void
}>()

const route = useRoute()
const chip = ref<HTMLElement | null>(null)
const pop = ref<HTMLElement | null>(null)
const menuOpen = ref(false)
useAnchoredMenu(menuOpen, chip, pop, { minWidth: 220, align: 'end' })

const group = computed(() => route.meta.group as string | undefined)
const title = computed(() => route.meta.title as string | undefined)
const isMac = /Mac|iPhone|iPad/.test(navigator.platform)

// 顶栏与菜单相距较远，打开时主动把焦点交给菜单。向上键从最后一项开始。
function menuItems() {
  return Array.from(pop.value?.querySelectorAll<HTMLElement>('.menu-item:not(:disabled)') ?? [])
}
async function openMenu(last = false) {
  if (menuOpen.value) return
  menuOpen.value = true
  await nextTick()
  if (!menuOpen.value) return
  const items = menuItems()
  items[last ? items.length - 1 : 0]?.focus({ preventScroll: true })
}

function closeMenu() {
  menuOpen.value = false
  chip.value?.focus({ preventScroll: true })
}

// 只在菜单内部处理方向键。Tab 先回到头像再按页面原有顺序前进，避免跳到页面末尾。
function onKey(event: KeyboardEvent) {
  if (composingKey(event) || event.defaultPrevented) return
  if (event.key === 'Tab') return closeMenu()
  if (event.key === 'Escape') {
    event.preventDefault()
    event.stopPropagation()
    if (!event.repeat) closeMenu()
    return
  }
  if (!['ArrowDown', 'ArrowUp', 'Home', 'End'].includes(event.key)) return
  event.preventDefault()
  const items = menuItems()
  const index = items.indexOf(document.activeElement as HTMLElement)
  const next = event.key === 'Home' ? 0 : event.key === 'End' ? items.length - 1
    : (index + (event.key === 'ArrowDown' ? 1 : -1) + items.length) % items.length
  items[next]?.focus()
}

function pick(action: 'profile' | 'appearance' | 'password' | 'bark' | 'logout') {
  closeMenu()
  if (action === 'profile') emit('profile')
  else if (action === 'appearance') emit('appearance')
  else if (action === 'password') emit('password')
  else if (action === 'bark') emit('bark')
  else emit('logout')
}

</script>

<template>
  <header class="topbar">
    <IconButton name="sidebar" label="切换导航" @click="emit('toggle-rail')" />
    <div class="crumbs" aria-label="当前位置">
      <template v-if="group"><span>{{ group }}</span><Icon class="crumb-sep" name="chevronRight" :size="12" /></template>
      <span class="crumb-current">{{ title }}</span>
    </div>
    <div class="spacer" />
    <button type="button" class="cmd-trigger m-pill" aria-label="搜索菜单" @click="emit('command')">
      <Icon name="search" :size="15" />
      <span class="cmd-text">搜索菜单</span>
      <span class="kbd">{{ isMac ? '⌘' : 'Ctrl' }} K</span>
    </button>
    <!-- 公告入口开始。读完后保留铃铛，便于回看已读内容。 -->
    <div class="notice-trigger">
      <IconButton name="bell" :label="'公告中心，' + unread + ' 条未读'" @click="emit('notices')" />
      <span v-if="unread && !hideBadge" aria-hidden="true">{{ unread > 99 ? '99+' : unread }}</span>
    </div>
    <!-- 公告入口结束 -->
    <IconButton name="contrast" label="外观设置" @click="emit('appearance')" />
    <button
      ref="chip"
      type="button"
      class="user-chip"
      aria-haspopup="menu"
      :aria-expanded="menuOpen"
      aria-label="账号菜单"
      @keydown.down.prevent="openMenu()"
      @keydown.up.prevent="openMenu(true)"
      @click="menuOpen ? closeMenu() : openMenu()"
    >
      <Avatar :name="nickname || currentUser?.nickname" :src="avatar" :size="32" />
      <span class="user-meta">
        <span class="user-name" style="display: block">{{ nickname || currentUser?.nickname }}</span>
        <span class="user-role" style="display: block">{{ currentUser?.deptName || currentUser?.username }}</span>
      </span>
      <Icon name="chevronDown" :size="14" style="color: var(--ink-soft)" />
    </button>

    <Teleport to="body">
      <Transition :css="false" @enter="(el, done) => overlayEnter(el, done, 'pop')" @leave="(el, done) => overlayLeave(el, done, 'pop')">
        <div v-if="menuOpen" ref="pop" class="menu-pop m-float" role="menu" aria-label="账号菜单"
          @keydown="onKey">
          <div class="menu-head">
            <div style="font-weight: 680">{{ nickname || currentUser?.nickname }}</div>
            <div class="soft" style="font-size: 12px">@{{ currentUser?.username }}<template v-if="currentUser?.deptName"> · {{ currentUser.deptName }}</template></div>
          </div>
          <button type="button" class="menu-item" role="menuitem" @click="pick('profile')"><Icon name="user" :size="16" />个人中心</button>
          <button type="button" class="menu-item" role="menuitem" @click="pick('password')"><Icon name="key" :size="16" />修改密码</button>
          <!-- 个人设备设置开始 -->
          <button type="button" class="menu-item" role="menuitem" @click="pick('bark')"><Icon name="bell" :size="16" />Bark 推送</button>
          <!-- 个人设备设置结束 -->
          <button type="button" class="menu-item" role="menuitem" @click="pick('appearance')"><Icon name="contrast" :size="16" />外观设置</button>
          <button type="button" class="menu-item is-danger" role="menuitem" @click="pick('logout')"><Icon name="logout" :size="16" />退出登录</button>
        </div>
      </Transition>
    </Teleport>
  </header>
</template>
