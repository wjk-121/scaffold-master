<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import Sidebar from './Sidebar.vue'
import Topbar from './Topbar.vue'
import CommandPalette from './CommandPalette.vue'
import AppearanceDialog from './AppearanceDialog.vue'
import BarkDialog from './BarkDialog.vue'
import PasswordDialog from './PasswordDialog.vue'
import { currentUser, logout, sessionVersion } from '@/composables/auth'
import { portalApi } from '@/api'
import NoticeCenter from '@/components/business/NoticeCenter.vue'
import { appearance } from '@/composables/appearance'
import { pageEnter, pageLeave, playShellEntrance } from '@/composables/motion'
import { confirm } from '@/composables/confirm'

const route = useRoute()
const router = useRouter()
const frame = ref<HTMLElement | null>(null)
const content = ref<HTMLElement | null>(null)
const mobile = ref(false)
const mobileOpen = ref(false)
const commandOpen = ref(false)
const appearanceOpen = ref(false)
const barkOpen = ref(false)
const passwordOpen = ref(false)
const scrolled = ref(false)
const notices = ref<InstanceType<typeof NoticeCenter> | null>(null)

// 内容滚动后顶栏凝结：只切换一层静态玻璃的 opacity，不补间 backdrop-filter
function onContentScroll() {
  const next = (content.value?.scrollTop ?? 0) > 8
  if (next !== scrolled.value) scrolled.value = next
}

const mq = window.matchMedia('(max-width: 820px)')
const syncMobile = () => { mobile.value = mq.matches; if (!mq.matches) mobileOpen.value = false }

const frameClass = computed(() => ({
  'is-collapsed': appearance.railCollapsed && !mobile.value,
  'is-mobile-open': mobile.value && mobileOpen.value,
}))

function toggleRail() {
  if (mobile.value) mobileOpen.value = !mobileOpen.value
  else appearance.railCollapsed = !appearance.railCollapsed
}

async function onLogout() {
  const ok = await confirm({ title: '退出登录', message: '确认退出当前账号吗？', confirmText: '退出' })
  if (!ok) return
  const task = logout()
  await router.replace({ name: 'login' })
  await task
}

function onCommandAction(name: 'appearance' | 'password' | 'logout') {
  if (name === 'appearance') appearanceOpen.value = true
  else if (name === 'password') passwordOpen.value = true
  else onLogout()
}

function onGlobalKey(event: KeyboardEvent) {
  if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 'k') {
    event.preventDefault()
    commandOpen.value = !commandOpen.value
  }
}

watch(() => route.fullPath, () => { mobileOpen.value = false })

onMounted(() => {
  syncMobile()
  mq.addEventListener('change', syncMobile)
  document.addEventListener('keydown', onGlobalKey)
  if (frame.value) playShellEntrance(frame.value)
})
onBeforeUnmount(() => {
  mq.removeEventListener('change', syncMobile)
  document.removeEventListener('keydown', onGlobalKey)
})
</script>

<template>
  <div class="stage">
    <div ref="frame" :class="['app-frame', frameClass]">
      <Sidebar :collapsed="frameClass['is-collapsed']" @navigate="mobileOpen = false" />
      <div v-if="mobile && mobileOpen" class="rail-scrim" aria-hidden="true" @click="mobileOpen = false" />
      <div :class="['workspace', { 'is-scrolled': scrolled }]">
        <Topbar
          :unread="notices?.unread ?? 0"
          @notices="notices?.open()"
          @toggle-rail="toggleRail"
          @command="commandOpen = true"
          @appearance="appearanceOpen = true"
          @bark="barkOpen = true"
          @password="passwordOpen = true"
          @logout="onLogout"
        />
        <main ref="content" class="content" tabindex="-1" @scroll.passive="onContentScroll">
          <!-- 公告区开始。随账号重建，切换业务页面时保留同一份公告和暂停状态。 -->
          <NoticeCenter v-if="currentUser" :key="sessionVersion + ':' + currentUser.id" ref="notices" :source="portalApi.notices" />
          <!-- 公告区结束 -->
          <router-view v-slot="{ Component }">
            <Transition mode="out-in" :css="false" appear @leave="pageLeave" @after-leave="content?.scrollTo({ top: 0 }); scrolled = false" @enter="pageEnter">
              <component :is="Component" :key="route.path" />
            </Transition>
          </router-view>
        </main>
      </div>
    </div>
    <CommandPalette :open="commandOpen" @close="commandOpen = false" @action="onCommandAction" />
    <AppearanceDialog :open="appearanceOpen" @close="appearanceOpen = false" />
    <!-- 个人设备设置开始 -->
    <BarkDialog :open="barkOpen" @close="barkOpen = false" />
    <!-- 个人设备设置结束 -->
    <PasswordDialog :open="passwordOpen" @close="passwordOpen = false" />
  </div>
</template>
