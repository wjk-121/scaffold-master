<script setup lang="ts">
import { computed, onBeforeUnmount, ref, watch } from 'vue'
import { Avatar, Button, Drawer, Field, IconButton, Segmented, Switch, Tag, TaskStatus, TextInput } from '@/components/ui'
import AvatarEditor from './AvatarEditor.vue'
import FactorSettings from './FactorSettings.vue'
import { authApi, type LoginDevice, type NoticePreferences, type PersonalProfile } from '@/api'
import { useResource, useTask } from '@/composables/task'
import { confirm, confirmChanges } from '@/composables/confirm'
import { pushToast, toastError } from '@/composables/toast'
import { copyText } from '@/utils/clipboard'
import { nameError } from '@/utils/credentials'

const props = defineProps<{
  source: typeof authApi.profile
  roles: string[]
  pages: Array<{ path: string; label: string; group: string }>
  favorites: string[]
}>()
const emit = defineEmits<{
  (e: 'favorite', path: string): void
  (e: 'rename', nickname: string): void
  (e: 'action', action: 'password' | 'appearance' | 'bark' | 'notices'): void
}>()
const profile = ref<PersonalProfile>()
const task = useTask()
function load() {
  return task.run(({ signal }) => props.source.get(signal), data => { profile.value = data }, () => { profile.value = undefined })
}
const { data: devices, task: deviceTask, load: fetchDevices } = useResource<LoginDevice[]>()
const opened = ref(false)
const editingAvatar = ref(false)
const factorOpen = ref(false)
const saving = ref('')
const tab = ref('info')
const tabs = [
  { label: '资料', value: 'info' }, { label: '设备', value: 'devices' },
  { label: '通知', value: 'notifications' }, { label: '收藏', value: 'favorites' },
]
const settings: Array<{ key: keyof NoticePreferences; label: string }> = [
  { key: 'popup', label: '进入后台时弹出未读公告' },
  { key: 'banners', label: '在页面上方显示公告横幅' },
  { key: 'moving', label: '允许横幅文字滚动' },
  { key: 'badge', label: '显示铃铛未读数量' },
]
const nickname = ref('')
const draft = ref<NoticePreferences>({ popup: true, banners: true, moving: true, badge: true })
const nameIssue = computed(() => nameError(nickname.value, true))
const nameDirty = computed(() => profile.value && nickname.value.trim() !== profile.value.nickname)
const changed = computed(() => settings.filter(item => draft.value[item.key] !== profile.value?.preferences[item.key]))
let active = true
onBeforeUnmount(() => { active = false })

// 资料只在当前账号的外壳里保留。首次读取供顶栏和公告使用，切换账号后重建。
function reset() {
  if (!profile.value) return
  nickname.value = profile.value.nickname
  draft.value = { ...profile.value.preferences }
}
watch(profile, reset)
load()
function open() {
  tab.value = 'info'
  reset()
  opened.value = true
  if (task.error) load()
}

// 切换分组保留未保存项。离开个人中心前询问，取消后继续编辑。
async function close(action?: 'appearance' | 'password' | 'bark' | 'notices') {
  if (saving.value) return
  if (profile.value && (nameDirty.value || changed.value.length) &&
    !await confirm({ title: '放弃未保存的修改', message: '显示名称或通知偏好尚未保存。离开后将恢复原值。', danger: true, confirmText: '放弃修改' })) return
  opened.value = false
  if (action) emit('action', action)
}

// 每项单独保存。只有服务端成功后才替换对应字段，其他分组未提交的输入继续保留。
async function write(key: string, action: (row: PersonalProfile) => Promise<void>, message: string) {
  if (!active || saving.value || !profile.value) return
  saving.value = key
  try {
    await action(profile.value)
    if (active) pushToast(message)
  } catch (error) {
    if (active) toastError(error, '操作失败，请稍后重试')
  } finally {
    saving.value = ''
  }
}

async function rename() {
  const value = nickname.value.trim()
  if (!profile.value || !nameDirty.value || nameIssue.value) return
  if (!await confirmChanges('个人资料', [['显示名称', profile.value.nickname, value]])) return
  await write('name', async row => {
    await props.source.rename(value)
    row.nickname = nickname.value = value
    if (active) emit('rename', value)
  }, '显示名称已更新')
}

async function avatar(data: string) {
  if (!data && !await confirm({ title: '移除头像', message: '将恢复原来的姓名头像。', danger: true, confirmText: '确认移除' })) return
  await write('avatar', async row => {
    row.avatar = await props.source.avatar(data)
    editingAvatar.value = false
  }, data ? '头像已更新' : '已恢复姓名头像')
}

async function savePreferences() {
  const value = { ...draft.value }
  if (!changed.value.length || !await confirmChanges('通知偏好', changed.value.map(item =>
    [item.label, value[item.key] ? '关闭' : '开启', value[item.key] ? '开启' : '关闭']))) return
  await write('preferences', async row => {
    await props.source.preferences(value)
    row.preferences = value
  }, '通知偏好已保存')
}

function refreshDevices() { fetchDevices(props.source.devices) }
watch(tab, value => { if (value === 'devices') refreshDevices() })
function loginTime(item: LoginDevice) {
  return item.signedInAt ? new Date(item.signedInAt).toLocaleString('zh-CN', { hour12: false }) : '升级前登录，时间未记录'
}
async function signOut(item: LoginDevice) {
  if (item.current || !item.id || !await confirm({
    title: '退出其他登录', message: `将退出 ${item.label}（${loginTime(item)}）的登录。对方下一次访问时需要重新登录。当前窗口不受影响。`,
    danger: true, confirmText: '确认退出',
  })) return
  await write(item.id, async () => {
    await props.source.signOut(item.id)
    if (active) refreshDevices()
  }, '已退出该登录')
}

async function copyNumber(number: string) {
  if (await copyText(number)) pushToast('用户编号已复制')
  else pushToast('浏览器未允许复制，请选中编号手动复制', 'warning')
}

// 保存成功后让顶栏和公告中心直接看到新值，无需整页刷新。
defineExpose({ open, profile, ready: computed(() => !task.loading) })
</script>

<template>
  <!-- 本人资料抽屉开始。共用后台焦点管理、关闭动作、等待和失败重试。 -->
  <Drawer :open="opened" title="个人中心" sub="账号资料与个人偏好" :width="540" @close="close()">
    <TaskStatus :task="task" label="个人资料" />
    <div v-if="profile" class="personal">
      <Segmented v-model="tab" :options="tabs" label="个人中心分组" />
      <!-- 个人资料开始。联系方式只读，修改显示名称不改变登录账号。 -->
      <section v-if="tab === 'info'">
        <div class="personal-row">
          <Avatar :src="profile.avatar" :name="profile.nickname" :size="64" />
          <Button size="sm" :disabled="!!saving" @click="editingAvatar = true">更换头像</Button>
          <Button v-if="profile.avatar" size="sm" variant="text" :disabled="!!saving" @click="avatar('')">移除头像</Button>
        </div>
        <Field label="显示名称" :error="nameIssue || ''" hint="最多 64 个字符，不改变登录账号">
          <TextInput v-model="nickname" :disabled="!!saving" :invalid="!!nameIssue" @enter="rename" />
        </Field>
        <Button variant="primary" :loading="saving === 'name'" :disabled="!!saving || !nameDirty || !!nameIssue" @click="rename">保存名称</Button>
        <dl>
          <dt>用户编号</dt><dd class="personal-number">{{ profile.number }} <IconButton small name="copy" label="复制用户编号" @click="copyNumber(profile.number)" /></dd>
          <dt>登录账号</dt><dd>{{ profile.username }}</dd>
          <dt>部门</dt><dd>{{ profile.department || '未分配' }}</dd>
          <dt>角色编码</dt><dd>{{ roles.join('、') || '暂无角色' }}</dd>
          <dt>手机号</dt><dd>{{ profile.contact?.phone || '未填写' }}</dd>
          <dt>邮箱</dt><dd>{{ profile.contact?.email || '未填写' }}</dd>
          <dt>加入日期</dt><dd>{{ profile.contact?.joined || '—' }}</dd>
          <dt>最近登录</dt><dd>{{ profile.contact?.lastLogin || '—' }}</dd>
        </dl>
        <div class="personal-row">
          <Button icon="key" @click="close('password')">修改密码</Button>
          <Button icon="contrast" @click="close('appearance')">外观设置</Button>
        </div>
      </section>
      <!-- 个人资料结束 -->
      <!-- 登录设备开始。只允许退出其他登录，Bark 设备继续使用原来的绑定流程。 -->
      <section v-else-if="tab === 'devices'">
        <div class="personal-row"><strong>登录设备</strong><IconButton name="refresh" label="刷新登录设备" :loading="deviceTask.loading" @click="refreshDevices" /></div>
        <p>每次登录单独列出。平台与浏览器名称供辨认，升级前的其他登录需重新登录后才会列出。</p>
        <TaskStatus :task="deviceTask" label="登录设备" />
        <div v-for="item in devices" :key="item.id" class="personal-setting">
          <div><strong>{{ item.label }}</strong><p>{{ loginTime(item) }}</p></div>
          <Tag v-if="item.current" tone="ok" dot>当前登录</Tag>
          <Button v-else size="sm" variant="ghost" danger :loading="saving === item.id" :disabled="!!saving" @click="signOut(item)">退出该登录</Button>
        </div>
        <!-- 账号保护开始。验证器和推送设备各用独立的核验流程。 -->
        <Button icon="shield" @click="factorOpen = true">验证器与恢复码</Button>
        <Button icon="bell" @click="close('bark')">管理 Bark 推送设备</Button>
        <!-- 账号保护结束 -->
      </section>
      <!-- 登录设备结束 -->
      <!-- 公告偏好开始。关闭提醒不等于已读，所有公告依然可以主动查看。 -->
      <section v-else-if="tab === 'notifications'">
        <p>只调整公告展示，不改变阅读状态、登录验证码或操作反馈。系统减少动态设置优先。</p>
        <div v-for="item in settings" :key="item.key" class="personal-setting">
          <Switch v-model="draft[item.key]" :label="item.label" :disabled="!!saving || (item.key === 'moving' && !draft.banners)" />
        </div>
        <div class="personal-row">
          <Button variant="primary" :loading="saving === 'preferences'" :disabled="!!saving || !changed.length" @click="savePreferences">保存偏好</Button>
          <Button @click="close('notices')">公告中心</Button>
        </div>
      </section>
      <!-- 公告偏好结束 -->
      <!-- 本机收藏开始。只列当前有权限的页面。 -->
      <section v-else>
        <p>勾选后立即保存在本机当前账号下。打开菜单搜索即可快速访问收藏。</p>
        <div v-for="page in pages" :key="page.path" class="personal-setting">
          <Switch :model-value="favorites.includes(page.path)" :label="[page.group, page.label].filter(Boolean).join(' · ')" @update:model-value="emit('favorite', page.path)" />
        </div>
        <p v-if="!pages.length">当前账号暂无可收藏页面。</p>
      </section>
      <!-- 本机收藏结束 -->
    </div>
  </Drawer>
  <!-- 本人资料抽屉结束 -->
  <AvatarEditor :open="editingAvatar" :saving="saving === 'avatar'" @close="editingAvatar = false" @save="avatar" />
  <FactorSettings :open="factorOpen" :source="authApi.factor" @close="factorOpen = false" />
</template>

<style scoped>
/* 使用主题的正文和分隔线。窄屏将长账号、邮箱折行，避免把操作按钮挤出抽屉。 */
.personal { display: grid; grid-template-columns: minmax(0, 1fr); justify-items: start; gap: 20px; }
.personal section { display: grid; width: 100%; grid-template-columns: minmax(0, 1fr); gap: 14px; }
.personal section > button { justify-self: start; }
.personal-row, .personal-setting { display: flex; align-items: center; flex-wrap: wrap; gap: 10px; }
.personal-setting { justify-content: space-between; padding-bottom: 12px; border-bottom: 1px solid var(--line); }
.personal p, .personal dt { color: var(--ink-muted); line-height: 1.7; }
.personal dl { display: grid; grid-template-columns: 76px minmax(0, 1fr); gap: 12px; margin: 4px 0; align-items: center; }
.personal dd { margin: 0; overflow-wrap: anywhere; }
.personal-number { user-select: text; }
@media (max-width: 360px) { .personal :deep(.segmented button) { padding-inline: 9px; } }
</style>
